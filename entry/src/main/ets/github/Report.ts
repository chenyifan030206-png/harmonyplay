import { COMMIT, DIGEST, Hash, check, settings, VEHICLE, VERSION } from '../config/Config'
import { stages, Step, outcomes, errors } from '../connection/BMW'
import { RecordData, EventRow, tags, failed, lastPass } from '../diagnostics/Session'

export interface Issue {title:string; body:string}
export interface Frozen {id:string; digest:string; issue:Issue}
function numberField(n:number):number {
  check(Number.isSafeInteger(n) && n>=0)
  return n
}
function dateField(s:string):string {
  check(typeof s==='string' && (s==='' || new Date(s).toISOString()===s))
  return s
}
function pick(s:string, list:string[]):string {
  check(list.includes(s))
  return s
}
function cleanStep(s:Step):Step {
  return {stage:pick(s.stage,stages),result:pick(s.result,outcomes),error_code:pick(s.error_code,errors),
    start:dateField(s.start),end:dateField(s.end),duration_ms:numberField(s.duration_ms),attempt:numberField(s.attempt)}
}
function cleanEvent(e:EventRow,id:string):EventRow {
  const seq=numberField(e.sequence)
  const parts=['Bluetooth','Network','Lab']
  check(e.session_id===id && e.schema_version===1)
  return {schema_version:1, session_id:id, event_id:id+'-'+seq,sequence:seq,
    timestamp_utc:dateField(e.timestamp_utc),elapsed_ms:numberField(e.elapsed_ms),
    component:pick(e.component,parts),stage:pick(e.stage,stages),severity:pick(e.severity,['INFO','ERROR']),
    event_type:pick(e.event_type,['ENTER','LEAVE','RECOVER','OBSERVE']),result:pick(e.result,outcomes),
    duration_ms:numberField(e.duration_ms),error_domain:pick(e.error_domain,parts.concat(['NONE'])),
    error_code:pick(e.error_code,errors),sanitized_details:pick(e.sanitized_details,errors)}
}
export function scan(s:string):void {
  check(!/(github_pat_|gh[pousr]_|authorization|bearer\s|password|passwd|secret|SSID|-----BEGIN|(?:[0-9a-f]{2}[:-]){5}[0-9a-f]{2}|\b[A-HJ-NPR-Z0-9]{17}\b|\b1[3-9]\d{9}\b|[\w.]+@[\w.]+\.)/i.test(s))
}
export function report(d:RecordData,hash:Hash,limit:number=512):string {
  check(typeof d.id==='string' && /^[a-f0-9]{8}-[a-f0-9]{4}-4[a-f0-9]{3}-[89ab][a-f0-9]{3}-[a-f0-9]{12}$/.test(d.id))
  check(typeof d.commit==='string' && COMMIT.test(d.commit) && d.ended.length>0)
  const config=settings(d.config)
  check(DIGEST.test(d.configHash) && hash(JSON.stringify(config))===d.configHash)
  check(d.timeline.length===stages.length && d.timeline.every((s:Step,i:number)=>s.stage===stages[i]))
  const timeline=d.timeline.map(cleanStep)
  const all=d.events.map((e:EventRow)=>cleanEvent(e,d.id))
  const priority=all.filter((e:EventRow)=>e.severity==='ERROR')
    .concat(all.filter((e:EventRow)=>e.severity!=='ERROR' && e.event_type!=='OBSERVE'))
    .concat(all.filter((e:EventRow)=>e.event_type==='OBSERVE' && e.severity!=='ERROR').reverse())
  const events=priority.slice(0,limit).sort((a:EventRow,b:EventRow)=>a.sequence-b.sequence)
  const missing=numberField(d.dropped)+all.length-events.length
  const obj={
    manifest:{schema_version:1,app_version:VERSION,build_id:VERSION+'-'+d.commit,git_commit:d.commit,
      upstream_protocol:'NONE',config_version:1,config_sha256:d.configHash,session_id:d.id,
      profile:VEHICLE,test_type:'PARKED_PROBE',integrity:d.interrupted?'INTERRUPTED':(missing?'TRUNCATED':'COMPLETE')},
    summary:{first_failure:failed(d),last_pass:lastPass(d),reason:pick(d.reason,errors),
      started:dateField(d.started),ended:dateField(d.ended),omitted_events:missing},
    environment:{device:pick(d.env.device,['phone','unknown']),system:'HarmonyOS',api:numberField(d.env.api),
      major:numberField(d.env.major)},
    capabilities:{bluetooth:timeline[2].result,rfcomm:timeline[3].result,auth:'UNAVAILABLE',
      local_route:'NO_HANDOFF',dns:'NO_HANDOFF',mdns:'NO_HANDOFF',media:'NO_SESSION'},
    effective_config:config,connection_timeline:timeline,events:events,
    metrics:{elapsed_ms:numberField(d.elapsed),event_count:numberField(d.sequence),frames:'NO_SESSION'},
    crash_summary:{exit:d.interrupted?d.reason:'NORMAL_CLOSE',stack:'EXCLUDED_PRIVATE'},
    user_feedback:{tags:d.feedback.map((i:number)=>{check(Number.isInteger(i) && i>=0 && i<tags.length);return tags[i]}),
      notes:'LOCAL_ONLY'}
  }
  const raw=JSON.stringify(obj)
  scan(raw)
  return raw
}
export function freeze(d:RecordData,hash:Hash,bytes:(s:string)=>number):Frozen {
  const title='[FIELD TEST] BMW ID8.5 | '+VERSION+' | '+failed(d)+' | '+d.id
  let n=d.events.length
  while(n>=0) {
    const raw=report(d,hash,n)
    const digest=hash(raw)
    const body='Session '+d.id+' • SHA-256 '+digest+'\n\n|Stage|Result|ms|Code|\n|---|---|---:|---|\n'+
      d.timeline.map((s:Step)=>'|'+s.stage+'|'+s.result+'|'+s.duration_ms+'|'+s.error_code+'|').join('\n')+
      '\n\n```json\n'+raw+'\n```'
    scan(title+'\n'+body)
    if(bytes(body)<=40960) return {id:d.id,digest:digest,issue:{title:title,body:body}}
    if(n===0) break
    n=Math.floor(n*0.75)
  }
  throw new Error('SIZE')
}
