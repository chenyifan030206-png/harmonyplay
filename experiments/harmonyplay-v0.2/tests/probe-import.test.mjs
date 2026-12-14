import { test } from 'node:test'
import assert from 'node:assert/strict'
import { preview } from '../bridge/ReportGate.ts'
import { importProbe } from '../bridge/ProbeImport.ts'
import { ALL, CAR_STAGES } from '../bridge/CapabilityBridge.ts'
const android=(more={})=>JSON.stringify({schema:'hp.android.probe.1',scope:'android_local',...more})
const by=(r,k)=>r.capabilities.find(e=>e.capability===k)
test('Android output proves neither hardware nor permission on package visibility/static evidence',()=>{
 const r=importProbe(android({manager:'VISIBLE',self_grant:'GRANTED',rfcomm_api:'API_ONLY',rfcomm_link:'PASS',
  avc_hw:'YES',avc_output:'SW',dev_settings:'VISIBLE',adb_pairing:'NOT_EXPOSED'}),'PHONE')
 assert.equal(r.platform,'ANDROID_PUBLIC')
 for(const key of ['SHIZUKU_GRANT','RFCOMM','HARDWARE_ENCODER','ADB_ENTRY']) assert.equal(by(r,key).result,'UNTESTED')
})
test('only positive runtime codes carry forward; identifiers and details do not',()=>{
 const r=importProbe(android({binder:'REACHABLE',self_grant:'GRANTED',avc_output:'HW',tcp_loopback:'PASS',
   own_canvas:'PASS',default_wifi:'NO',classic_bt:'DENIED',location:'not-for-upload'}),'EMULATOR')
 assert.equal(r.platform,'ANDROID_SHIZUKU');assert.equal(r.environment,'EMULATOR')
 for(const key of ['SHIZUKU_GRANT','HARDWARE_ENCODER','APP_SOCKET','APP_DISPLAY']) assert.equal(by(r,key).result,'OBSERVED')
 assert.equal(by(r,'BT_RADIO').result,'PERMISSION_REQUIRED')
 assert.equal(by(r,'WIFI_STATE').result,'UNTESTED')
 assert.doesNotMatch(preview(r).text,/not-for-upload/)
})
test('native schema is only accepted with matching environment; arbitrary roots rejected',()=>{
 const r=JSON.stringify({schema:1,app:'HARMONYPLAY_0_2',platform:'HARMONYOS_NATIVE',environment:'EMULATOR',
  capabilities:ALL.map(capability=>({capability,result:'UNTESTED',reason:'NO_TEST'})),
  carStages:CAR_STAGES.map(stage=>({stage,result:'UNTESTED',reason:'NO_AUTHORIZED_ROUTE'})),benchEvents:[]})
 assert.equal(importProbe(r,'EMULATOR').platform,'HARMONYOS_NATIVE')
 assert.throws(()=>importProbe(r,'PHONE'),/ENVIRONMENT_MISMATCH/)
 assert.throws(()=>importProbe('[]','EMULATOR'),/BAD_IMPORT/)
})
