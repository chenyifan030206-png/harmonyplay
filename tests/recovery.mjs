import test from 'node:test'
import assert from 'node:assert/strict'
import {adapter} from './adapter.mjs'
import {createHash,randomUUID} from 'node:crypto'
import {RecordData,Session,plan} from '../entry/src/main/ets/diagnostics/Session.ts'
import {Stop,BMW_ID85,checks,resultFor} from '../entry/src/main/ets/connection/BMW.ts'
import {profiles,settings,Presets,REPO,check,VERSION,COMMIT} from '../entry/src/main/ets/config/Config.ts'
import {compare} from '../entry/src/main/ets/config/Experiments.ts'
import {freeze,report} from '../entry/src/main/ets/github/Report.ts'
import {Queue,Job} from '../entry/src/main/ets/github/Queue.ts'
const sha='a'.repeat(40)
const hash=s=>createHash('sha256').update(s).digest('hex')
const data=()=>new RecordData(randomUUID(),sha,profiles[0],{device:'phone',api:24,major:6},hash)
const run=d=>new Session(d,()=>1,()=>{})
function prepare() {
  const calls=[],observed=[]
  const spp={SppType:{SPP_RFCOMM:0},sppListen:(s,o,cb)=>spp.listen=cb,sppAccept:(fd,cb)=>spp.accept=cb,
    sppCloseServerSocket:n=>calls.push('S'+n),sppCloseClientSocket:n=>calls.push('C'+n),getDeviceId:()=> 'car',isConnected:()=>true}
  const access={getState:()=>2,BluetoothState:{STATE_ON:2},on:(key,cb)=>access.callback=cb,off:()=>calls.push('off')}
  const {Probe}=adapter('Probe','Probe',{spp,BMW_ID85,access,router:{release(){},refresh:async()=>[]},bt:{getPairedDevices:()=>['car']}})
  const p=new Probe('car',true,(s,a)=>observed.push([s,a]))
  return {spp,access,p,calls,observed}
}
test('MOCK matched peer does not imply authentication',async()=>{
  const {spp,p}=prepare()
  const r=p.listen(new Stop())
  spp.listen(null,3)
  spp.accept(null,4)
  assert.equal(await r,'OK')
  assert.equal(await p.execute('AUTH',new Stop()),'AUTH_NOT_IMPLEMENTED')
  assert.equal(resultFor('AUTH_DEPENDENCY_UNAVAILABLE'),'UNAVAILABLE')
  assert.equal(resultFor('AUTH_TIMEOUT'),'TIMEOUT')
  p.close()
})
test('MOCK registration succeeds, accept fails, numeric detail only',async()=>{
  const {spp,p,calls,observed}=prepare()
  const r=p.listen(new Stop())
  spp.listen(null,1)
  spp.accept({code:2900003,message:'private radio name'})
  assert.equal(await r,'BT_ACCEPT')
  assert.equal(observed.find(x=>x[0]==='BT_ACCEPT')[1].numeric_code,2900003)
  assert.ok(!JSON.stringify(observed).includes('private'))
  assert.deepEqual(calls,['S1'])
  p.close()
})
test('MOCK local-only T04 never accepts, release failure cannot pass',async()=>{
  const {spp,p}=prepare()
  spp.sppCloseServerSocket=()=>{throw {code:801}}
  const result=p.listen(new Stop(),true)
  spp.listen(null,9)
  assert.equal(await result,'BT_CLOSE')
  assert.equal(spp.accept,undefined)
  assert.throws(()=>p.close())
})
test('MOCK Bluetooth off while accepting then late callback',async()=>{
  const {spp,access,p,calls}=prepare()
  assert.equal(await p.execute('CAPABILITY',new Stop()),'OK')
  const r=p.listen(new Stop())
  spp.listen(null,6)
  access.callback(0)
  assert.equal(await r,'BT_OFF')
  spp.accept(null,7)
  p.close()
  assert.deepEqual(calls,['S6','C7','off'])
})
for(const reason of ['CANCEL','BACKGROUND','APP_EXIT','DEADLINE']) test('MOCK '+reason+' release after race',async t=>{
  t.mock.timers.enable({apis:['setTimeout']})
  const {p,spp,calls}=prepare(),session=run(data())
  const r=session.run({execute:(id,stop)=>p.listen(stop),close:()=>p.close()})
  spp.listen(null,1)
  if(reason==='DEADLINE') t.mock.timers.tick(10001)
  else session.cancel(reason)
  await r
  spp.accept(null,7)
  assert.equal(session.data.reason,reason)
  assert.deepEqual(calls,['S1','C7'])
})
test('MOCK two rapid starts, subsequent connection after release',async()=>{
  const {spp,p}=prepare()
  const stop=new Stop(),r=p.listen(stop)
  assert.equal(await p.listen(new Stop()),'BUSY')
  stop.close()
  assert.equal(await r,'CANCEL')
  const again=p.listen(new Stop(),true)
  spp.listen(null,4)
  assert.equal(await again,'OK')
  p.close()
})
test('MOCK observation flush by time and batch, preserve transitions',t=>{
  t.mock.timers.enable({apis:['setTimeout']})
  const d=data(),saves=[]
  const session=new Session(d,()=>1,x=>saves.push(x.sequence))
  session.event('BEGIN','ENTER')
  session.event('CELL')
  t.mock.timers.tick(750)
  assert.deepEqual(saves,[1,2])
  for(let i=0;i<160;i++)session.event('WLAN')
  assert.equal(saves.length,12)
  assert.equal(d.events[0].event_type,'ENTER')
})
test('MOCK Lab start reproduces history or changes one variable',async()=>{
  const {lab}=adapter('Store','lab',{Queue,Presets,settings,check,devices:{stop(){}},permission:async()=>true,compare,checks,
    util:{generateRandomUUID:randomUUID},hash,plan,RecordData,Session,COMMIT_SHA:sha,Probe:class {execute(){return Promise.resolve('NO_TARGET')}close(){}},
    info:{deviceType:'phone',sdkApiVersion:26,majorVersion:7},clock:{TimeType:{STARTUP:1},getUptime:()=>3}})
  lab.persist=()=>{}
  lab.prune=()=>{}
  await Promise.all([lab.start({},''),lab.start({},'')])
  assert.equal(lab.history.length,1)
  const history=lab.history[0].data
  lab.presets.apply(profiles[1])
  await lab.start({},'','BMW_FIELD','ALL',history)
  assert.equal(lab.history[0].data.configHash,history.configHash)
  await lab.start({},'','BMW_FIELD','ALL',history,'retries',2)
  const d=lab.history[0].data
  const m=JSON.parse(report(d,hash)).manifest
  assert.deepEqual(m.changed_parameters,['retries'])
  assert.equal(m.parent_session_id,history.id)
  assert.equal(m.experiment_id,history.experiment_id)
  assert.equal(d.config.retries,2)
  assert.equal(history.config.retries,0)
  assert.notEqual(m.effective_config_digest,history.configHash)
})
test('MOCK self-check continues after failure, no T10 POST',async()=>{
  const d=data()
  plan(d,'SELF_TEST','MOCK')
  const {SelfTest}=adapter('SelfTest','SelfTest',{access:{getState:()=>0,BluetoothState:{STATE_ON:2}},bt:{getPairedDevices:()=>[]},
    router:{refresh:async()=>[]},github:async(path,body)=>{assert.equal(body,undefined);return {status:200}},
    check,VERSION,COMMIT,freeze,hash,bytes:s=>Buffer.from(s)})
  const p=new SelfTest({listen:async()=> 'OK',close(){}},d,true,'ALL','')
  await run(d).run(p)
  assert.equal(d.timeline[1].error_code,'BT_OFF')
  assert.equal(d.timeline[8].result,'PASS')
  assert.equal(d.timeline[9].error_code,'AWAIT_CONFIRM')
  assert.equal(JSON.parse(report(d,hash)).manifest.test_type,'SELF_TEST')
  assert.match(freeze(d,hash,Buffer.byteLength).issue.title,/SYNTHETIC/)
})
async function job(){
  const d=data()
  plan(d,'BUILD_CAPABILITY','PHONE')
  await run(d).run({execute:async()=> 'OK',close(){}})
  return new Job(freeze(d,hash,Buffer.byteLength))
}
const ok=(status,data)=>({status,text:JSON.stringify(data),retry:0})
const receipt=j=>({...j.snapshot.issue,id:555,number:9,html_url:'https://github.com/'+REPO+'/issues/9'})
test('MOCK malformed 201 cannot generate a second POST',async()=>{
  const j=await job()
  let count=0
  const send=async(p,b)=>{if(!b)return ok(200,[]);count++;return {status:201,text:'{'}}
  await new Queue().send(j,send,()=>{},0)
  assert.equal(j.phase,'CREATED')
  await new Queue().send(j,send,()=>{},60000)
  assert.equal(count,1)
})
test('MOCK persisted 201, changed issue ID, restart then GET only',async()=>{
  let j=await job(),snapshot
  await new Queue().send(j,async(p,b)=>b?ok(201,receipt(j)):ok(200,p==='/issues/9'?{...receipt(j),id:556}:[]),
    ()=>{snapshot=JSON.stringify(j)},0)
  assert.equal(j.phase,'CREATED')
  j=JSON.parse(snapshot)
  const paths=[]
  await new Queue().send(j,async p=>{paths.push(p);return ok(200,receipt(j))},()=>{},10000)
  assert.deepEqual(paths,['/issues/9'])
  assert.equal(j.phase,'CONFIRMED')
})
test('MOCK GET parse failure and unresolved POST have different phases',async()=>{
  const j=await job(),q=new Queue()
  await q.send(j,async()=>({status:200,text:'{'}),()=>{},0)
  assert.equal(j.phase,'NOT_SENT')
  await q.send(j,async(p,b)=>{if(b)throw Error();return ok(200,[])},()=>{},60000)
  assert.equal(j.phase,'UNKNOWN')
})
