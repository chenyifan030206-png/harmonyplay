import test from 'node:test'
import assert from 'node:assert/strict'
import { createHash, randomUUID } from 'node:crypto'
import { readFileSync } from 'node:fs'
import { profiles, settings, Presets, source, remote, REPO } from '../entry/src/main/ets/config/Config.ts'
import { Session, RecordData, failed } from '../entry/src/main/ets/diagnostics/Session.ts'
import { stages } from '../entry/src/main/ets/connection/BMW.ts'
import { report, freeze, scan } from '../entry/src/main/ets/github/Report.ts'
import { Queue, Job } from '../entry/src/main/ets/github/Queue.ts'
const hash=s=>createHash('sha256').update(s).digest('hex')
const sha='a'.repeat(40)
const data=()=>new RecordData(randomUUID(),sha,profiles[0],{api:24,major:6,device:'phone'},hash)
const make=(d=data(),save=()=>{})=>new Session(d,()=>Math.floor(performance.now()),save)
const pass={execute:async()=> 'OK',close(){}}
const fixture=async()=>{
  const s=make()
  await s.run({...pass,execute:async n=>n==='AUTH'?'AUTH_UNAVAILABLE':'OK'})
  return s.data
}
const frozen=async()=>freeze(await fixture(),hash,Buffer.byteLength)
const response=(status,body=[])=>({status,text:JSON.stringify(body),retry:0})
const receipt=j=>({...j.snapshot.issue,id:100042,number:42,html_url:'https://github.com/'+REPO+'/issues/42'})

test('MOCK only: full flow, repeated run guard, session isolation',async()=>{
  const s=make()
  await s.run(pass)
  assert.ok(s.data.timeline.every(t=>t.result==='PASS'))
  await assert.rejects(s.run(pass))
  assert.notEqual(s.data.id,data().id)
})
for(const stage of stages.slice(0,-1)) {
  for(const code of ['BT_FAILED','DEADLINE']) test('MOCK '+stage+' '+code,async()=>{
    const s=make()
    let closed=0,freed=0
    await s.run({execute:async(n,signal)=>{signal.onStop(()=>freed++);return n===stage?code:'OK'},close(){closed++}})
    assert.equal(failed(s.data),stage)
    assert.equal(s.data.timeline[stages.indexOf(stage)].result,code==='DEADLINE'?'TIMEOUT':'FAIL')
    assert.equal(freed,stages.indexOf(stage)+1)
    assert.equal(closed,1)
    assert.ok(s.data.timeline.slice(stages.indexOf(stage)+1,-1).every(t=>t.result==='NOT_RUN'))
  })
}
test('MOCK real timer deadline and late completion cleanup',async t=>{
  t.mock.timers.enable({apis:['setTimeout']})
  const s=make()
  let closed=0
  const p=s.run({...pass,execute:(n,signal)=>new Promise(resolve=>signal.onStop(()=>{closed++;resolve('OK')}))})
  t.mock.timers.tick(10001)
  await p
  assert.equal(s.data.reason,'DEADLINE')
  assert.equal(closed,1)
})
test('MOCK cancel and bounded retry',async()=>{
  const s=make()
  const p=s.run({...pass,execute:()=>new Promise(()=>{})})
  s.cancel()
  await p
  assert.equal(s.data.reason,'CANCEL')
  const r=make()
  r.data.config.retries=1
  let attempts=0
  await r.run({...pass,execute:async n=>n==='RFCOMM' && attempts++===0?'BT_FAILED':'OK'})
  assert.equal(attempts,2)
  assert.equal(r.data.reason,'OK')
})
test('MOCK recovery distinguishes system, crash, forced, unknown',()=>{
  for(const [n,reason] of [[3,'CRASH'],[7,'SYSTEM_RECLAIM'],[9,'USER_STOP'],[0,'INTERRUPTED']]) {
    const s=make(JSON.parse(JSON.stringify(data())))
    s.data.timeline[0].result='RUNNING'
    s.recover(n)
    assert.equal(s.data.reason,reason)
    assert.ok(s.data.ended)
    assert.equal(s.data.events[0].event_type,'RECOVER')
    s.recover(3)
    assert.equal(s.data.reason,reason)
  }
})
test('MOCK event loop fan-in, bounded retention, structure and truncation',async()=>{
  const s=make()
  await Promise.all(Array.from({length:800},async()=>s.event('WLAN')))
  await s.run({...pass,execute:async()=> 'BT_FAILED'})
  const d=s.data
  assert.equal(d.events.length,128)
  assert.equal(new Set(d.events.map(e=>e.sequence)).size,128)
  assert.ok(d.events.every(e=>Object.keys(e).length===15 && e.session_id===d.id))
  const f=freeze(d,hash,Buffer.byteLength)
  assert.ok(Buffer.byteLength(f.issue.body)<=40960)
  assert.match(f.issue.body,/BT_FAILED/)
  assert.match(f.issue.body,/"omitted_events":[1-9]/)
  assert.ok(d.dropped>0)
})
test('MOCK strict config, pin, content digest, rollback and snapshot',()=>{
  const raw=readFileSync('configs/experiments/parking.json','utf8')
  const url=source(sha,'parking')
  const parse=(s,u=url,d=hash(s))=>remote(s,u,sha,'parking',d,hash)
  const p=new Presets()
  p.apply(parse(raw))
  assert.equal(p.current.invite_ms,45000)
  const d=new RecordData(randomUUID(),sha,p.current,{api:24,major:6,device:'phone'},hash)
  p.apply(p.previous)
  assert.deepEqual(p.current,profiles[0])
  assert.equal(d.config.invite_ms,45000)
  assert.throws(()=>source('main','parking'))
  assert.throws(()=>source(sha,'../parking'))
  assert.throws(()=>parse(raw,url+'?'))
  assert.throws(()=>parse(raw,url,'0'.repeat(64)))
  for(const bad of [raw.replace('45000','0'),raw.replace('retries','native'),raw.replace('0.1.1','0.2.0'),
    raw.replace('45000','"45000"'),raw.replace('BMW_ID85','ID9'),raw.replace('retries','__proto__')]) assert.throws(()=>parse(bad))
  assert.throws(()=>settings({...profiles[0],retries:3}))
})
test('MOCK fail closed on private data and unknown fields',async()=>{
  const d=await fixture()
  for(const x of ['github_'+'pat_'+'Z'.repeat(60),'password=hunter','AA:BB:CC:DD:EE:FF','1HGCM82633A004352',
    'Authorization: fake','13812345678','SSID=mycar']) {
    assert.throws(()=>scan(x))
    d.extra=x
    d.env.mac=x
    d.notes=x
    assert.ok(!report(d,hash).includes(x))
    const e=d.events[0], old=e.sanitized_details
    e.sanitized_details=x
    assert.throws(()=>freeze(d,hash,Buffer.byteLength))
    e.sanitized_details=old
  }
})
for(const status of [401,403,404,422,429,500,503]) test('MOCK GitHub '+status,async()=>{
  const j=new Job(await frozen()),q=new Queue()
  assert.equal(await q.send(j,async(path,b)=>response(b?status:200),()=>{},0),'HTTP_'+status)
  assert.ok(j.next>0 && !j.url)
  if([403,429].includes(status)) assert.ok(j.next>=60000)
})
test('MOCK offline, checkpoint before POST, timeout, restart, duplicate prevention',async()=>{
  let j=new Job(await frozen()),saved='',posts=0
  const q=new Queue()
  const save=()=>{saved=JSON.stringify(j)}
  await q.send(j,async()=>{throw Error()},save,0)
  j=JSON.parse(saved)
  await q.send(j,async(path,b)=>{
    if(!b)return response(200)
    assert.ok(JSON.parse(saved).uncertain)
    posts++
    throw Error()
  },save,60000)
  j=JSON.parse(saved)
  assert.ok(j.uncertain)
  await q.send(j,async(path,b)=>{if(b)posts++;return response(200,[receipt(j)])},save,130000)
  assert.equal(j.number,42)
  await q.send(j,async()=>posts++,save,200000)
  assert.equal(posts,1)
})
test('MOCK success, lock, 201 receipt and link',async()=>{
  const j=new Job(await frozen()),q=new Queue()
  let posts=0
  const run=()=>q.send(j,async(path,b)=>{
    if(!b)return response(200,path==='/issues/42'?receipt(j):[])
    posts++
    return response(201,receipt(j))
  },()=>{},0)
  await Promise.all([run(),run()])
  assert.equal(j.status,'SENT')
  assert.equal(posts,1)
  assert.equal(j.url,receipt(j).html_url)
})
test('static only: asset store and no automatic redirects',()=>{
  const src=readFileSync('entry/src/main/ets/platform/GitHub.ets','utf8')
  assert.match(src,/asset.add/)
  assert.match(src,/DEVICE_UNLOCKED/)
  assert.doesNotMatch(src,/preferences|console\.|writeSync/)
  assert.match(readFileSync('entry/src/main/ets/platform/Router.ets','utf8'),/maxRedirects:0/)
})
