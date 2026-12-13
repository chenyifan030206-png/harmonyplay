import test from 'node:test'
import assert from 'node:assert/strict'
import {readFileSync} from 'node:fs'
import {stripTypeScriptTypes} from 'node:module'
import {Stop,BMW_ID85} from '../entry/src/main/ets/connection/BMW.ts'

// Execute the actual adapter methods with OS modules replaced by local doubles.
function adapter(file,names,bindings) {
  const src=readFileSync('entry/src/main/ets/platform/'+file+'.ets','utf8')
    .replace(/^import .*$/gm,'').replace(/^export /gm,'')
  const js=stripTypeScriptTypes(src)
  return Function(...Object.keys(bindings),js+'\nreturn {'+names+'}')( ...Object.values(bindings))
}
function probe() {
  const calls=[]
  const spp={SppType:{SPP_RFCOMM:0},sppListen:(name,o,cb)=>{assert.ok(o.secure);spp.listener=cb},
    sppAccept:(fd,cb)=>{spp.accept=cb},sppCloseClientSocket:fd=>calls.push('C'+fd),
    sppCloseServerSocket:fd=>calls.push('S'+fd),getDeviceId:()=> 'car'}
  const {Probe}=adapter('Probe','Probe',{spp,BMW_ID85,router:{release(){}}})
  const p=new Probe('car',true,()=>{})
  return {spp,p,calls}
}
test('MOCK late server callback closes after cancellation',async()=>{
  const {spp,p,calls}=probe(),s=new Stop()
  const r=p.execute('RFCOMM',s)
  s.close()
  spp.listener(null,1)
  assert.equal(await r,'CANCEL')
  assert.deepEqual(calls,['S1'])
})
test('MOCK late peer, wrong peer, accepted peer, exactly once close',async()=>{
  for(const mode of ['late','wrong','accepted']){
    const {spp,p,calls}=probe(),s=new Stop()
    const r=p.execute('RFCOMM',s)
    spp.listener(null,1)
    if(mode==='late')s.close()
    if(mode==='wrong')spp.getDeviceId=()=> 'other'
    spp.accept(null,2)
    assert.equal(await r,mode==='late'?'CANCEL':mode==='wrong'?'PEER_MISMATCH':'OK')
    s.close()
    p.close()
    p.close()
    assert.deepEqual(calls.sort(),['C2','S1'])
  }
})
test('MOCK Asset Store unlock policy, overwrite, clearing and failed writes',async()=>{
  let calls=0,buf
  const asset={Tag:{ALIAS:1,SECRET:2,ACCESSIBILITY:3,CONFLICT_RESOLUTION:4},
    Accessibility:{DEVICE_UNLOCKED:2},ConflictResolution:{OVERWRITE:0},
    add:async a=>{calls++;buf=a.get(2);assert.equal(a.get(3),2);assert.equal(a.get(4),0);if(calls===2)throw Error()},
    remove:async a=>{assert.equal(a.size,1);calls++}}
  const api=adapter('GitHub','saveCredential,clearCredential',{asset,util:{TextEncoder:class {
    encodeInto(s){return new TextEncoder().encode(s)}
  }},check:assert.ok})
  const fake='github_'+'pat_'+'q'.repeat(60)
  await api.saveCredential(fake)
  assert.ok(buf.every(n=>n===0))
  await assert.rejects(api.saveCredential(fake))
  assert.ok(buf.every(n=>n===0))
  await api.clearCredential()
  assert.equal(calls,3)
})
test('MOCK binding requires WLAN, no change to system default',async()=>{
  const {Router}=adapter('Router','Router',{net:{NetBearType:{BEARER_WIFI:1},getNetCapabilities:async h=>h}})
  const r=new Router()
  let bound=0
  const h={bearerTypes:[0],bindSocket:async()=>bound++}
  await assert.rejects(r.bindCar(h,{}))
  h.bearerTypes=[1]
  await r.bindCar(h,{})
  assert.equal(bound,1)
  r.release()
})
