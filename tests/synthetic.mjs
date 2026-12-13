// Offline only. No network calls. This output is synthetic even if pasted into GitHub.
import {createHash} from 'node:crypto'
import {RecordData,Session} from '../entry/src/main/ets/diagnostics/Session.ts'
import {profiles} from '../entry/src/main/ets/config/Config.ts'
import {report,scan} from '../entry/src/main/ets/github/Report.ts'
const hash=s=>createHash('sha256').update(s).digest('hex')
const id='00000000-0000-4000-8000-000000000001'
const d=new RecordData(id,'3a7b48b0d28ef8b9cbd468d673b5fab30b24a40d',profiles[0],{device:'unknown',api:0,major:0},hash)
const s=new Session(d,()=>0,()=>{})
await s.run({execute:async stage=>stage==='CAPABILITY'?'UNSUPPORTED':'OK',close(){}})
const obj=JSON.parse(report(d,hash))
obj.manifest.test_type='SYNTHETIC_HOST_ONLY'
const raw=JSON.stringify(obj)
const title='[SYNTHETIC TEST] HarmonyPlay Lab 0.1.0 | GitHub report round trip'
const body='**合成测试，仅验证公开 Issue 写入与回读。未运行 HAP，未连接手机或车辆，不计入实车结果。**\n\n'+
  'Session '+id+' • SHA-256 '+hash(raw)+'\n\n|Stage|Result|Code|\n|---|---|---|\n'+
  d.timeline.map(t=>'|'+t.stage+'|'+t.result+'|'+t.error_code+'|').join('\n')+'\n\n```json\n'+raw+'\n```'
scan(body)
console.log(JSON.stringify({title,body}))
