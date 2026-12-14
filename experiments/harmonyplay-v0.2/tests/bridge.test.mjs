import assert from 'node:assert/strict'
import { test } from 'node:test'
import { ALL, CAR_STAGES, collect } from '../bridge/CapabilityBridge.ts'
import { DESTINATION, preview, forwardConfirmed } from '../bridge/ReportGate.ts'

function fixture() {
 const pair = (capability) => async () => ({capability,result:'UNTESTED',reason:'NO_TEST'})
 return {
  bluetooth:{radio:pair('BT_RADIO'),discoverability:pair('BT_DISCOVERABLE'),rfcomm:pair('RFCOMM')},
  network:{wifi:pair('WIFI_STATE'),socket:pair('APP_SOCKET')},
  display:{appDisplay:pair('APP_DISPLAY'),hardwareEncoder:pair('HARDWARE_ENCODER')},
  input:{appTouch:pair('APP_TOUCH')},
  audio:{capture:pair('AUDIO_CAPTURE'),playback:pair('AUDIO_PLAYBACK')},
  runtime:{lifecycle:pair('LIFECYCLE'),debugging:pair('ADB_ENTRY'),binder:pair('SHIZUKU_BINDER'),grant:pair('SHIZUKU_GRANT')}
 }
}
const make=() => collect('HARMONYOS_NATIVE','HOST',fixture())
test('all 14 capabilities and 8 untested stages are reported',async()=>{
 const r=await make()
 assert.deepEqual(r.capabilities.map(x=>x.capability),ALL)
 assert.deepEqual(r.carStages.map(x=>x.stage),CAR_STAGES)
 assert.ok(r.carStages.every(s=>s.result==='UNTESTED'))
})
test('an exception or mislabel does not stop other probes or leak the error',async()=>{
 const p=fixture()
 p.bluetooth.radio=async()=>{throw Error('raw device id')}
 p.bluetooth.discoverability=p.bluetooth.rfcomm
 const r=await collect('ANDROID_PUBLIC','HOST',p)
 assert.equal(r.capabilities.length,ALL.length)
 assert.equal(r.capabilities[0].reason,'NO_TEST')
 assert.equal(r.capabilities[1].capability,'BT_DISCOVERABLE')
 assert.doesNotMatch(preview(r).text,/raw device id/)
})
test('unknown fields are dropped before any preview',async()=>{
 const r=await make()
 Object.assign(r,{wifiPassword:'hidden-sample',gps:'test-coordinates',token:'fake-secret',uniqueID:'unique-vehicle'})
 Object.assign(r.capabilities[0],{raw:'aa:bb:cc:dd:ee:ff',ssid:'private-network'})
 const p=preview(r)
 for(const s of ['hidden-sample','test-coordinates','fake-secret','unique-vehicle','aa:bb','private-network'])
  assert.ok(!p.text.includes(s))
})
test('unknown enum and duplicate capabilities fail closed',async()=>{
 const r=await make()
 r.capabilities[0].reason='FAKE_TOKEN'
 assert.throws(()=>preview(r),/INVALID_ENUM/)
 r.capabilities[0]=r.capabilities[1]
 assert.throws(()=>preview(r),/DUPLICATE_OR_MISSING/)
})
test('vehicle environment and stage success cannot be emitted by host bench',async()=>{
 const r=await make()
 r.environment='VEHICLE'
 assert.throws(()=>preview(r),/VEHICLE_REPORT/)
 r.environment='HOST';r.carStages[0].result='OBSERVED'
 assert.throws(()=>preview(r),/FALSE_VEHICLE_STAGE/)
})
test('native reporter cannot mark Shizuku verified',async()=>{
 const r=await make()
 const b=r.capabilities.find(c=>c.capability==='SHIZUKU_BINDER')
 b.result='OBSERVED';b.reason='EXECUTED_PUBLIC_API'
 assert.throws(()=>preview(r),/INVALID_ON_NATIVE/)
})
test('authorization requires confirmed exact and unchanged preview',async()=>{
 const r=await make(), p=preview(r)
 let attempts=0
 const queue=async()=>{attempts++}
 await assert.rejects(forwardConfirmed(r,p,false,queue),/CONFIRMATION/)
 r.benchEvents.push('BENCH_UI_FIRST_DRAW')
 await assert.rejects(forwardConfirmed(r,p,true,queue),/CONFIRMATION/)
 assert.equal(attempts,0)
})
test('only verified receipt and fixed destination can leave the boundary',async()=>{
 const r=await make(), p=preview(r)
 await assert.rejects(forwardConfirmed(r,p,true,async(_,body)=>({number:4,url:'https://example.test/4',postedText:body})),/RECEIPT/)
 const res=await forwardConfirmed(r,p,true,async(endpoint,body)=>{
  assert.equal(endpoint,DESTINATION)
  return {number:8,url:DESTINATION+'/8',postedText:body}
 })
 assert.equal(res.number,8)
})

test('an unresponsive platform adapter does not stop the report',async()=>{
 const p=fixture()
 p.bluetooth.radio=()=>new Promise(()=>{})
 const result=await collect('ANDROID_PUBLIC','HOST',p,5)
 assert.equal(result.capabilities.length,ALL.length)
 assert.equal(result.capabilities.find(c=>c.capability==='BT_RADIO').result,'UNTESTED')
})
