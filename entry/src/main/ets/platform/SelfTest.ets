import bt from '@ohos.bluetooth.connection'
import access from '@ohos.bluetooth.access'
import asset from '@ohos.security.asset'
import fs from '@ohos.file.fs'
import util from '@ohos.util'
import { check, COMMIT, VERSION, REPO } from '../config/Config'
import { Port, Stop } from '../connection/BMW'
import { RecordData } from '../diagnostics/Session'
import { freeze } from '../github/Report'
import { Probe } from './Probe'
import { router } from './Router'
import { bytes,hash,github } from './GitHub'

export const labels:string[]=['系统、API 和构建','蓝牙权限与开关','读取已配对列表','本地 RFCOMM 注册与释放',
  '网络与公网可达性','沙箱写入与恢复','临时安全资产','GitHub HTTPS 与凭据','脱敏与完整性','确认公开写入与回读']

async function assetCheck():Promise<void> {
  const key=bytes('hp.tmp.'+util.generateRandomUUID())
  const value=bytes(util.generateRandomUUID())
  const item:asset.AssetMap=new Map()
  item.set(asset.Tag.ALIAS,key)
  item.set(asset.Tag.SECRET,value)
  item.set(asset.Tag.ACCESSIBILITY,asset.Accessibility.DEVICE_UNLOCKED)
  const query:asset.AssetMap=new Map()
  query.set(asset.Tag.ALIAS,key)
  await asset.add(item)
  try {
    const read:asset.AssetMap=new Map()
    read.set(asset.Tag.ALIAS,key)
    read.set(asset.Tag.RETURN_TYPE,asset.ReturnType.ALL)
    const row=await asset.query(read)
    const result=row[0].get(asset.Tag.SECRET) as Uint8Array
    check(result.length===value.length && result.every((b:number,n:number)=>value[n]===b))
    result.fill(0)
  } finally {
    value.fill(0)
    await asset.remove(query)
  }
}
function sandbox(dir:string):void {
  const path=dir+'/test-'+util.generateRandomUUID()
  const content=util.generateRandomUUID()
  try {
    const f=fs.openSync(path+'.new',fs.OpenMode.CREATE|fs.OpenMode.WRITE_ONLY)
    try {check(fs.writeSync(f.fd,content)===content.length);fs.fsyncSync(f.fd)}
    finally {fs.closeSync(f.fd)}
    fs.renameSync(path+'.new',path)
    check(fs.readTextSync(path)===content)
  } finally {
    if(fs.accessSync(path)) fs.unlinkSync(path)
    if(fs.accessSync(path+'.new')) fs.unlinkSync(path+'.new')
  }
}
export class SelfTest implements Port {
  private probe:Probe
  private data:RecordData
  private authorized:boolean
  private selected:string
  private dir:string
  constructor(probe:Probe,data:RecordData,authorized:boolean,selected:string,dir:string) {
    this.probe=probe
    this.data=data
    this.authorized=authorized
    this.selected=selected
    this.dir=dir
  }
  async execute(stage:string,signal:Stop):Promise<string> {
    if(stage!==this.selected && this.selected!=='ALL') return 'NOT_SELECTED'
    if(['T02','T03','T04'].includes(stage) && !this.authorized) return 'NO_PERMISSION'
    try {
      switch(stage) {
        case 'T01':
          check(this.data.env.api>0 && this.data.env.major>0 && COMMIT.test(this.data.commit) && this.data.version===VERSION)
          break
        case 'T02':return access.getState()===access.BluetoothState.STATE_ON?'OK':'BT_OFF'
        case 'T03':check(Array.isArray(bt.getPairedDevices()));break
        case 'T04':return await this.probe.listen(signal,true)
        case 'T05': {
          const found=await router.refresh()
          if(signal.stopped) return 'CANCEL'
          if(!found.includes('VALIDATED')) return 'NET_OFFLINE'
          const headers:Record<string,string>={'User-Agent':'HarmonyPlay-Lab'}
          const response=await router.fetch('https://api.github.com/repos/'+REPO,headers)
          return response.status===200?'OK':'NET_OFFLINE'
        }
        case 'T06':sandbox(this.dir);break
        case 'T07':await assetCheck();break
        case 'T08': {
          const response=await github('/issues?state=all&per_page=100&page=1')
          if(response.status===401) return 'NO_CREDENTIAL'
          check(response.status===200)
          break
        }
        case 'T09': {
          const sample=JSON.parse(JSON.stringify(this.data)) as RecordData
          sample.ended=new Date().toISOString()
          const f=freeze(sample,hash,(s:string)=>bytes(s).length)
          const raw=f.issue.body.split('```json\n')[1].split('\n```')[0]
          check(hash(raw)===f.digest && raw.includes(sample.id))
          sample.configHash='invalid'
          let rejected=false
          try {freeze(sample,hash,(s:string)=>bytes(s).length)} catch {rejected=true}
          check(rejected)
          break
        }
        case 'T10':return 'AWAIT_CONFIRM'
        default:return 'UNSUPPORTED'
      }
      return 'OK'
    } catch(e) {return (e as Error).message==='NO_CREDENTIAL'?'NO_CREDENTIAL':'CHECK_ERROR'}
  }
  close():void {this.probe.close()}
}
