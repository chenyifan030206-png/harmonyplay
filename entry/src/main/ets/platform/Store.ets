import fs from '@ohos.file.fs'
import picker from '@ohos.file.picker'
import util from '@ohos.util'
import clock from '@ohos.systemDateTime'
import info from '@ohos.deviceInfo'
import { common } from '@kit.AbilityKit'
import { check, Presets, settings } from '../config/Config'
import { RecordData, Session } from '../diagnostics/Session'
import { Job, Queue } from '../github/Queue'
import { freeze, report } from '../github/Report'
import { bytes, github, hash } from './GitHub'
import { devices, permission, Probe } from './Probe'
import { COMMIT_SHA } from '../Build'

const cap=32*1024*1024
const week=7*86400000
function mono():number {return clock.getUptime(clock.TimeType.STARTUP)}
function write(path:string,text:string):void {
  const f=fs.openSync(path,fs.OpenMode.CREATE|fs.OpenMode.WRITE_ONLY|fs.OpenMode.TRUNC)
  try {
    check(fs.writeSync(f.fd,text)===bytes(text).length)
    fs.fsyncSync(f.fd)
  } finally {fs.closeSync(f)}
}
export class Item {
  data:RecordData
  job:Job|undefined=undefined
  constructor(d:RecordData) {this.data=d}
}
class Lab {
  private dir:string=''
  private queue:Queue=new Queue()
  private exit:number=0
  history:Item[]=[]
  presets:Presets=new Presets()
  active:Session|undefined=undefined
  starting:boolean=false
  uploading:boolean=false
  foreground:boolean=true
  recovered:boolean=false
  consent:boolean=false
  warning:string=''
  private path(i:Item):string {
    check(/^[0-9a-f-]{36}$/.test(i.data.id))
    return this.dir+'/'+i.data.id+'.json'
  }
  private put(path:string,text:string):void {
    write(path+'.new',text)
    fs.renameSync(path+'.new',path)
  }
  persist(i:Item):void {this.put(this.path(i),JSON.stringify(i))}
  private savePrefs():void {
    this.put(this.dir+'/prefs',JSON.stringify({presets:this.presets,consent:this.consent}))
  }
  authorize():void {this.consent=true;this.savePrefs()}
  saveConfig(apply:boolean):void {
    if(apply) this.presets.apply(this.presets.draft)
    else this.presets.draft=settings(this.presets.draft)
    this.savePrefs()
  }
  init(path:string,exit:number):void {
    if(this.dir) return
    this.dir=path+'/lab'
    this.exit=exit
    if(!fs.accessSync(this.dir)) fs.mkdirSync(this.dir)
    if(fs.accessSync(this.dir+'/prefs')) {
      try {
        const prefs=JSON.parse(fs.readTextSync(this.dir+'/prefs')) as Preferences
        this.presets.current=settings(prefs.presets.current)
        this.presets.previous=settings(prefs.presets.previous)
        this.presets.draft=settings(prefs.presets.draft)
        this.consent=prefs.consent===true
      } catch {this.warning='配置损坏，请检查参数'}
    }
    for(const file of fs.listFileSync(this.dir)) {
      if(!/^[0-9a-f-]{36}\.json$/.test(file)) continue
      try {
        const i=JSON.parse(fs.readTextSync(this.dir+'/'+file)) as Item
        check(file===i.data.id+'.json')
        if(!i.data.ended) {
          new Session(i.data,mono,()=>this.persist(i)).recover(this.exit)
          this.recovered=true
        }
        this.history.push(i)
      } catch {this.warning='部分记录无法读取，原文件已保留'}
    }
    this.history.sort((a:Item,b:Item)=>b.data.started.localeCompare(a.data.started))
    this.prune(false)
  }
  prune(all:boolean):void {
    let total=0
    const keep:Item[]=[]
    for(const i of this.history) {
      const protectedItem=(i.job!==undefined && !i.job.url) || !i.data.ended
      const size=fs.statSync(this.path(i)).size
      if(!protectedItem && (all || Date.now()-Date.parse(i.data.started)>week || total+size>cap)) {
        fs.unlinkSync(this.path(i))
      } else {keep.push(i);total+=size}
    }
    this.history=keep
    if(total>cap) this.warning='待上传队列已超过保留容量，未删除待发送报告'
  }
  stop(why:string):void {devices.stop();this.active?.cancel(why)}
  async start(ctx:common.UIAbilityContext,target:string):Promise<void> {
    if(this.active || this.starting) return
    this.starting=true
    try {
      this.prune(false)
      let ok=false
      try {ok=await permission(ctx)} catch {}
      if(!this.foreground) return
      const d=new RecordData(util.generateRandomUUID(),COMMIT_SHA,this.presets.current,
        {device:info.deviceType==='phone'?'phone':'unknown',api:info.sdkApiVersion,major:info.majorVersion},hash)
      const i=new Item(d)
      this.persist(i)
      this.history.unshift(i)
      const session=new Session(d,mono,()=>this.persist(i))
      this.active=session
      await session.run(new Probe(target,ok,(s:string)=>session.event(s)))
    } finally {this.active=undefined;this.starting=false}
  }
  prepare(i:Item):void {
    check(i.data.ended!=='')
    const f=freeze(i.data,hash,(s:string)=>bytes(s).length)
    if(!i.job) {
      i.job=new Job(f)
      this.persist(i)
    } else check(JSON.stringify(f)===JSON.stringify(i.job.snapshot))
  }
  async upload(i:Item):Promise<string> {
    check(this.consent && !this.uploading)
    this.prepare(i)
    const j=i.job as Job
    this.uploading=true
    try {return await this.queue.send(j,github,()=>this.persist(i),Date.now())}
    finally {this.uploading=false}
  }
  async exportFile(ctx:common.UIAbilityContext,i:Item):Promise<void> {
    const text=report(i.data,hash)
    const paths=await new picker.DocumentViewPicker(ctx).save({newFileNames:['HarmonyPlay-'+i.data.id+'.json']})
    if(paths.length) write(paths[0],text)
  }
}
interface Preferences {presets:Presets;consent:boolean}
export const lab=new Lab()
