import { Hash, Settings, settings, VERSION,check } from '../config/Config'
import { Step, stages, checks, Observation, Stop, Port, errors, resultFor, exitCode } from '../connection/BMW'

export const tags:string[] = ['搜索不到车辆','蓝牙无法配对','蓝牙连接后断开','Wi-Fi 无法连接','车机未出现 CarPlay',
  '车机黑屏','画面卡顿','无声音','音频断续','触控无响应','自动回连失败','手机异常退出','其他']
export interface Environment { api:number; major:number; device:string }
export interface EventRow {
  schema_version:number
  session_id:string
  event_id:string
  sequence:number
  timestamp_utc:string
  elapsed_ms:number
  component:string
  stage:string
  severity:string
  event_type:string
  result:string
  duration_ms:number
  error_domain:string
  error_code:string
  sanitized_details:string
  observation?:Observation
}
export class RecordData {
  id:string
  version:string=VERSION
  test_type:string='BMW_FIELD'
  environment:string='HOST'
  parent_session_id:string=''
  experiment_id:string=''
  changed_parameters:string[]=[]
  writes:number[]=[]
  writeFailures:number=0
  commit:string
  config:Settings
  configHash:string
  env:Environment
  started:string = new Date().toISOString()
  ended:string = ''
  reason:string = 'BEGIN'
  timeline:Step[]=stages.map((s:string)=>new Step(s))
  events:EventRow[]=[]
  sequence:number=0
  dropped:number=0
  elapsed:number=0
  feedback:number[]=[]
  interrupted:boolean=false
  constructor(id:string, commit:string, s:Settings, env:Environment, hash:Hash) {
    this.id=id
    this.experiment_id=id
    this.commit=commit
    this.config=settings(s)
    this.configHash=hash(JSON.stringify(this.config))
    this.env=env
  }
}
export function plan(d:RecordData,type:string,environment:string,parent?:RecordData,key:string=''):void {
  check(['MOCK','HOST','EMULATOR','PHONE','VEHICLE'].includes(environment))
  check(['BMW_FIELD','SELF_TEST','BUILD_CAPABILITY'].includes(type))
  d.environment=environment
  d.test_type=type
  if(type!=='BMW_FIELD') d.timeline=checks.concat(['DISCONNECT']).map((id:string)=>new Step(id))
  if(parent) {
    check(type==='BMW_FIELD' && parent.test_type===type && !!parent.ended)
    d.parent_session_id=parent.id
    d.experiment_id=parent.experiment_id
    d.changed_parameters=key?[key]:[]
  }
}
export function failed(d:RecordData):string {
  const f=d.timeline.find((s:Step)=>['FAIL','TIMEOUT','UNAVAILABLE','CANCELLED'].includes(s.result))
  return f ? f.stage : 'NONE'
}
export function lastPass(d:RecordData):string {
  const list=d.timeline.filter((s:Step)=>s.result==='PASS' && s.stage!=='DISCONNECT')
  return list.length ? list[list.length-1].stage : 'NONE'
}
export type Save=(d:RecordData)=>void
export class Session {
  data:RecordData
  private clock:()=>number
  private save:Save
  private base:number
  private abort:(why:string)=>void=()=>{}
  private cancelled:string=''
  private started:boolean=false
  private batchTimer:number=-1
  private pending:number=0
  private flush(critical:boolean):void {
    clearTimeout(this.batchTimer)
    this.batchTimer=-1
    this.pending=0
    const t=this.clock()
    try {
      this.save(this.data)
      this.data.writes.push(Math.max(0,this.clock()-t))
      if(this.data.writes.length>128) this.data.writes.shift()
    } catch {
      this.data.writeFailures++
      if(critical) throw new Error('PERSIST')
    }
  }
  private current:string='INIT'
  constructor(data:RecordData, clock:()=>number, save:Save) {
    this.data=data
    this.clock=clock
    this.base=clock()-data.elapsed
    this.save=save
  }
  cancel(why:string='CANCEL'):void {
    this.cancelled=why
    this.abort(why)
  }
  event(code:string, type:string='OBSERVE', result:string='RUNNING', ms:number=0, observation?:Observation):void {
    const d=this.data
    if(d.ended) return
    const safe=errors.includes(code)?code:'PLATFORM'
    const seq=++d.sequence
    const important=['FAIL','TIMEOUT','UNAVAILABLE','CANCELLED'].includes(result)
    const network=['WIFI_ON','WIFI_OFF','WLAN','CELL','NET_UNKNOWN','VALIDATED','NET_CHANGED'].includes(safe)
    const part=network?'Network':(observation || this.current.startsWith('BT') || this.current==='RFCOMM'?'Bluetooth':'Lab')
    d.elapsed=Math.max(d.elapsed,this.clock()-this.base)
    const e:EventRow={schema_version:1,session_id:d.id,event_id:d.id+'-'+seq,sequence:seq,
      timestamp_utc:new Date().toISOString(),elapsed_ms:d.elapsed,component:part,stage:this.current,
      severity:important?'ERROR':'INFO',event_type:type,result:result,duration_ms:ms,
      error_domain:important?part:'NONE',error_code:safe,sanitized_details:safe}
    if(observation) {
      const step=d.timeline.find((s:Step)=>s.stage===this.current)
      observation.retry=Math.max(0,(step?.attempt || 1)-1)
      e.observation=observation
    }
    d.events.push(e)
    if(d.events.length>d.config.log_limit) {
      let i=d.events.findIndex((v:EventRow)=>v.event_type==='OBSERVE')
      if(i<0) i=d.events.findIndex((v:EventRow)=>v.event_type==='API' && v.error_code==='OK')
      d.events.splice(i<0?0:i,1)
      d.dropped++
    }
    if(type==='API' && safe!=='OK') this.flush(false)
    else if((type!=='OBSERVE' && type!=='API') || important) this.flush(true)
    else if(++this.pending>=16) this.flush(false)
    else if(this.batchTimer===-1) this.batchTimer=setTimeout(()=>this.flush(false),750)
  }
  recover(reason:number):void {
    const d=this.data
    if(d.ended) return
    this.current=d.timeline[0].stage
    d.interrupted=true
    d.reason=exitCode(reason)
    const s=d.timeline.find((t:Step)=>t.result==='RUNNING')
    if(s) {
      this.current=s.stage
      s.result='FAIL'
      s.error_code=d.reason
      s.end=new Date().toISOString()
    }
    this.event(d.reason,'RECOVER','FAIL')
    d.ended=new Date().toISOString()
    this.save(d)
  }
  private async timed(p:Port, stage:string, ms:number):Promise<string> {
    const signal=new Stop()
    let timer:number=-1
    try {
      return await new Promise<string>((resolve)=>{
        this.abort=resolve
        timer=setTimeout(()=>resolve('DEADLINE'),ms)
        p.execute(stage,signal).then((c:string)=>resolve(errors.includes(c)?c:'PLATFORM')).catch(()=>resolve('PLATFORM'))
      })
    } finally {
      clearTimeout(timer)
      signal.close()
      this.abort=()=>{}
    }
  }
  async run(p:Port):Promise<void> {
    if(this.started || this.data.ended) throw new Error('BUSY')
    this.started=true
    const d=this.data
    try {
      this.flush(true)
      for(const s of d.timeline) {
        if(s.stage==='DISCONNECT') break
        this.current=s.stage
        const retry=s.stage==='RFCOMM'?d.config.retries:0
        for(let i=0;i<=retry;i++) {
          const start=this.clock()
          s.start=new Date().toISOString()
          s.end=''
          s.attempt=i+1
          s.result='RUNNING'
          s.error_code='BEGIN'
          this.event(i===0?'BEGIN':'RETRY','ENTER')
          const ms=s.stage==='RFCOMM'?d.config.invite_ms:d.config.step_ms
          const code=this.cancelled || await this.timed(p,s.stage,ms)
          s.error_code=this.cancelled || code
          s.result=resultFor(s.error_code)
          s.duration_ms=Math.max(0,this.clock()-start)
          s.end=new Date().toISOString()
          this.event(s.error_code,'LEAVE',s.result,s.duration_ms)
          if(!['DEADLINE','BT_FAILED','BT_LISTEN','BT_ACCEPT'].includes(s.error_code)) break
        }
        if(d.test_type==='BMW_FIELD' || s.result==='CANCELLED') {
          d.reason=s.error_code
          if(s.result!=='PASS') break
        } else {
          if(s.error_code==='AWAIT_CONFIRM' && !d.timeline.some((v:Step)=>v.result==='PASS') && d.reason==='BEGIN') d.reason='AWAIT_CONFIRM'
          if(d.reason==='BEGIN' && s.result!=='SKIPPED') d.reason='OK'
          if(d.reason==='OK' && !['PASS','SKIPPED'].includes(s.result)) d.reason=s.error_code
        }
      }
    } finally {
      clearTimeout(this.batchTimer)
      this.current='DISCONNECT'
      const end=d.timeline[d.timeline.length-1]
      end.start=new Date().toISOString()
      const t=this.clock()
      end.result='PASS'
      end.attempt=1
      end.error_code='CLOSED'
      try { p.close() } catch { end.result='FAIL'; end.error_code='BT_CLOSE'; if(d.reason==='OK') d.reason='BT_CLOSE' }
      end.end=new Date().toISOString()
      end.duration_ms=Math.max(0,this.clock()-t)
      this.event(end.error_code,'LEAVE',end.result,end.duration_ms)
      d.ended=end.end
      this.save(d)
    }
  }
}
