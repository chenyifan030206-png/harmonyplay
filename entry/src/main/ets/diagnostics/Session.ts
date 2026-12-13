import { Hash, Settings, settings, VERSION, VEHICLE } from '../config/Config'
import { Step, stages, Stop, Port, errors, resultFor, exitCode } from '../connection/BMW'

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
}
export class RecordData {
  id:string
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
    this.commit=commit
    this.config=settings(s)
    this.configHash=hash(JSON.stringify(this.config))
    this.env=env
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
  event(code:string, type:string='OBSERVE', result:string='RUNNING', ms:number=0):void {
    const d=this.data
    if(d.ended) return
    const safe=errors.includes(code)?code:'PLATFORM'
    const seq=++d.sequence
    const important=['FAIL','TIMEOUT','UNAVAILABLE','CANCELLED'].includes(result)
    const part=this.current.startsWith('BT') || this.current==='RFCOMM' ? 'Bluetooth' :
      (['WIFI_ON','WIFI_OFF','WLAN','CELL','NET_UNKNOWN','VALIDATED','NET_CHANGED'].includes(safe)?'Network':'Lab')
    d.elapsed=Math.max(d.elapsed,this.clock()-this.base)
    const e:EventRow={schema_version:1,session_id:d.id,event_id:d.id+'-'+seq,sequence:seq,
      timestamp_utc:new Date().toISOString(),elapsed_ms:d.elapsed,component:part,stage:this.current,
      severity:important?'ERROR':'INFO',event_type:type,result:result,duration_ms:ms,
      error_domain:important?part:'NONE',error_code:safe,sanitized_details:safe}
    d.events.push(e)
    if(d.events.length>d.config.log_limit) {
      const i=d.events.findIndex((v:EventRow)=>v.event_type==='OBSERVE')
      d.events.splice(i<0?0:i,1)
      d.dropped++
    }
    if(type!=='OBSERVE') this.save(d)
  }
  recover(reason:number):void {
    const d=this.data
    if(d.ended) return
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
      this.save(d)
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
          if(!['DEADLINE','BT_FAILED'].includes(s.error_code)) break
        }
        d.reason=s.error_code
        if(s.result!=='PASS') break
      }
    } finally {
      this.current='DISCONNECT'
      const end=d.timeline[d.timeline.length-1]
      end.start=new Date().toISOString()
      const t=this.clock()
      end.result='PASS'
      end.attempt=1
      end.error_code='CLOSED'
      try { p.close() } catch { end.result='FAIL'; end.error_code='PLATFORM'; if(d.reason==='OK') d.reason='PLATFORM' }
      end.end=new Date().toISOString()
      end.duration_ms=Math.max(0,this.clock()-t)
      this.event(end.error_code,'LEAVE',end.result,end.duration_ms)
      d.ended=end.end
      this.save(d)
    }
  }
}
export const appVersion=VERSION
export const vehicle=VEHICLE
