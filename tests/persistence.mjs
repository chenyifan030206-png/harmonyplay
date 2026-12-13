// Synthetic Windows filesystem benchmark only. Not ArkTS, UI or phone measurements.
import {openSync,writeFileSync,closeSync,fsyncSync,readFileSync,mkdirSync,renameSync,unlinkSync} from 'node:fs'
import {createHash,randomUUID} from 'node:crypto'
import assert from 'node:assert/strict'
import {profiles} from '../entry/src/main/ets/config/Config.ts'
import {RecordData,Session} from '../entry/src/main/ets/diagnostics/Session.ts'
const hash=s=>createHash('sha256').update(s).digest('hex')
const d=new RecordData(randomUUID(),'0'.repeat(40),profiles[0],{api:0,major:0,device:'unknown'},hash)
const path='dist/'+d.id+'.bench'
mkdirSync('dist',{recursive:true})
const times=[]
let attempted=0
function save(d) {
  attempted++
  const start=performance.now()
  const file=openSync(path+'.tmp','w')
  try {writeFileSync(file,JSON.stringify(d));fsyncSync(file)} finally {closeSync(file)}
  renameSync(path+'.tmp',path)
  times.push(performance.now()-start)
}
const clock=()=>Math.floor(performance.now())
const session=new Session(d,clock,save)
session.event('BEGIN','ENTER')
for(let i=0;i<1600;i++)session.event('CELL')
const restored=JSON.parse(readFileSync(path,'utf8'))
assert.equal(restored.sequence,1601)
assert.equal(restored.events[0].event_type,'ENTER')
new Session(restored,clock,save).recover(0)
assert.equal(JSON.parse(readFileSync(path,'utf8')).reason,'INTERRUPTED')
unlinkSync(path)
times.sort((a,b)=>a-b)
const quantile=p=>Number(times[Math.ceil(p*times.length)-1].toFixed(3))
console.log(JSON.stringify({environment:'HOST',events:1601,attempted,success:times.length,p50_ms:quantile(.5),
  p95_ms:quantile(.95),max_ms:quantile(1),recovery:'simulated interrupted session'},null,2))
