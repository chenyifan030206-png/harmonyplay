import fs from '@ohos.file.fs'
import picker from '@ohos.file.picker'
import util from '@ohos.util'
import clock from '@ohos.systemDateTime'
import info from '@ohos.deviceInfo'
import { common } from '@kit.AbilityKit'
import { check, Presets, settings } from '../config/Config'
import { compare } from '../config/Experiments'
import { Observation, checks } from '../connection/BMW'
import { SelfTest } from './SelfTest'
import { RecordData, Session,plan } from '../diagnostics/Session'
import { Job, Queue } from '../github/Queue'
import { freeze, report, Frozen } from '../github/Report'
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
  authorize(allow:boolean=true):void {
    this.consent=allow
    try {this.savePrefs()} catch {
      this.consent=false
      throw new Error('PERSIST')
    }
  }
  saveConfig(apply:boolean):void {
    const old=this.presets
    const next=new Presets()
    next.current=settings(old.current)
    next.previous=settings(old.previous)
    next.draft=settings(old.draft)
    if(apply) next.apply(next.draft)
    this.presets=next
    try {this.savePrefs()} catch {this.presets=old;throw new Error('PERSIST')}
  }
  init(path:string,exit:number):void {
    if(this.dir) return
    this.dir=path+'/lab'
    this.exit=exit
    try {this.loadHistory()} catch {
      this.consent=false
      this.warning='本地存储读取失败，请检查可用空间并重启应用'
    }
  }
  private loadHistory():void {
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
        if(!i.data.version) {
          i.data.version='0.1.0'
          i.data.test_type='BMW_FIELD'
          i.data.environment='PHONE'
          i.data.experiment_id=i.data.id
          i.data.parent_session_id=''
          i.data.changed_parameters=[]
          i.data.writes=[]
          i.data.writeFailures=0
        }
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
  private interrupted:boolean=false
  stop(why:string):void {this.interrupted=true;devices.stop();this.active?.cancel(why)}
  async start(ctx:common.UIAbilityContext,target:string,type:string='BMW_FIELD',selected:string='ALL',
    parent?:RecordData,key:string='',value:number=0,simulated:boolean=false):Promise<void> {
    if(this.active || this.starting) return
    this.starting=true
    this.interrupted=false
    try {
      check(selected==='ALL' || checks.includes(selected))
      if(parent) check(hash(JSON.stringify(settings(parent.config)))===parent.configHash)
      const effective=parent?(key?compare(parent.config,key,value):settings(parent.config)):settings(this.presets.current)
      this.prune(false)
      devices.stop()
      let ok=false
      if(type==='BMW_FIELD' || ['ALL','T02','T03','T04'].includes(selected)){
        try {ok=await permission(ctx)} catch {}
      }
      if(!this.foreground || this.interrupted) return
      const d=new RecordData(util.generateRandomUUID(),COMMIT_SHA,effective,
        {device:info.deviceType==='phone'?'phone':'unknown',api:info.sdkApiVersion,major:info.majorVersion},hash)
      const env=simulated?'EMULATOR':(type==='BMW_FIELD' && target?'VEHICLE':'PHONE')
      plan(d,type,env,parent,key)
      const i=new Item(d)
      this.persist(i)
      this.history.unshift(i)
      const session=new Session(d,mono,()=>this.persist(i))
      this.active=session
      const probe=new Probe(target,ok,(s:string,a?:Observation)=>{
        session.event(s,a?'API':'OBSERVE',a && s!=='OK' && s!=='CANCEL'?'FAIL':'RUNNING',a?.duration_ms || 0,a)
      },mono)
      if(type==='BMW_FIELD') await session.run(probe)
      else await session.run(new SelfTest(probe,d,ok,selected,this.dir))
    } finally {this.active=undefined;this.starting=false}
  }
  preview(i:Item):Frozen {
    return freeze(i.data,hash,(s:string)=>bytes(s).length)
  }
  prepare(i:Item):void {
    check(i.data.ended!=='')
    const f=this.preview(i)
    if(!i.job) {
      i.job=new Job(f)
      this.persist(i)
    } else check(JSON.stringify(f)===JSON.stringify(i.job.snapshot))
  }
  async upload(i:Item,confirmed:boolean=false):Promise<string> {
    check((i.data.test_type==='SELF_TEST'?confirmed:this.consent) && !this.uploading)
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
