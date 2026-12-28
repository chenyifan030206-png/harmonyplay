// Host-only deterministic callback tests. No N-API, vehicle or authorization session.
const assert = require('node:assert/strict')
const fs = require('node:fs')
const path = require('node:path')
const test = require('node:test')
const ts = require(process.env.HP_TYPESCRIPT || 'typescript')
const root = path.resolve(__dirname,'../../../apps/harmonyplay-native/entry/src/main/ets')
const source = fs.readFileSync(path.join(root,'platform/BluetoothTransport.ets'),'utf8')
const js = ts.transpileModule(source,{compilerOptions:{module:ts.ModuleKind.CommonJS,target:ts.ScriptTarget.ES2020}}).outputText
const tick = () => new Promise(resolve => setImmediate(resolve))
async function open(profile=true) {
  const timers = new Map(), closed = [], reads = [], logs = [], exports = {}
  let ticket=0, accept, dial, paired=true
  const socket = {
    SppType:{SPP_RFCOMM:0},
    sppListen(name,opt,cb) {assert.ok(opt.secure && opt.uuid.endsWith('cafe'));cb(null,7)},
    sppAccept(id,cb) {assert.equal(id,7);accept=cb},
    sppConnect(target,opt,cb) {assert.equal(target,'selected');assert.ok(opt.secure && opt.uuid.endsWith('caff'));dial=cb},
    sppReadAsync(id) {return new Promise((resolve,reject)=>reads.push({id,resolve,reject}))},
    getDeviceId(id) {return id===99?'foreign':'selected'},
    isConnected(){return false},
    sppCloseServerSocket(id){closed.push(id)},sppCloseClientSocket(id){closed.push(id)}
  }
  const modules={
    '@ohos.bluetooth.connection':{default:{getPairedDevices:()=>paired?['selected']:[]}},
    '@ohos.bluetooth.socket':{default:socket},
    '@ohos.wifiManager':{default:{isWifiActive:()=>true}},
    '../diagnostics/GateLog':{journal:{note:(...args)=>logs.push(args)}},
    'libharmonyplay.so':{end:()=>{}}
  }
  new Function('exports','require','setTimeout','clearTimeout',js)(exports,
    id=>modules[id]||{},(fn,ms)=>{timers.set(++ticket,{fn,ms});return ticket},id=>timers.delete(id))
  const link = new exports.BluetoothTransport(1)
  const pending=link.accept('selected',profile)
  await tick()
  return {link,pending,unpair:()=>{paired=false},reads,closed,logs,timers,incoming:id=>accept(null,id),outgoing:id=>dial(null,id),
    fire(ms){const [id,v]=[...timers].find(([,v])=>v.ms===ms);timers.delete(id);v.fn()}}
}
test('304 first-read disconnect keeps listener and retries on a fresh socket',async()=>{
  const h=await open()
  h.incoming(11)
  h.reads[0].reject({code:2901054})
  await tick()
  assert.deepEqual(h.closed,[11])
  assert.ok(h.logs.some(([k,v])=>k==='SPP_FIRST_READ_ERROR' && v===2901054))
  h.incoming(12)
  const bytes=Uint8Array.of(255,85).buffer
  h.reads[1].resolve(bytes)
  await h.pending
  assert.equal(h.link.firstRead,bytes)
  assert.equal(h.timers.size,0)
  h.link.close()
  assert.deepEqual(h.closed,[11,12,7])
})
test('wrong peer rejected and late outbound socket closed',async()=>{
  const h=await open()
  h.incoming(99)
  h.fire(8000)
  h.incoming(11)
  h.outgoing(12)
  assert.deepEqual(h.closed,[99,12])
  assert.deepEqual(h.reads.map(r=>r.id),[11])
  const rejected=assert.rejects(h.pending,/CANCELLED/)
  h.link.close()
  await rejected
  h.reads[0].resolve(new ArrayBuffer(3))
  await tick()
  assert.equal(h.link.firstRead,undefined)
})
test('outbound winner owns read, late incoming socket is released',async()=>{
  const h=await open()
  h.fire(8000)
  h.outgoing(12)
  h.incoming(13)
  assert.deepEqual(h.closed,[13])
  assert.equal(h.reads[0].id,12)
  h.reads[0].resolve(new ArrayBuffer(1))
  await h.pending
  h.link.close()
})
test('three early disconnects stop retry without creating a link',async()=>{
  const h=await open()
  const rejection=assert.rejects(h.pending,e=>e.code===2901054)
  for(let i=0;i<3;i++){
    h.incoming(10+i)
    h.reads[i].reject({code:2901054})
    await tick()
  }
  await rejection
  assert.deepEqual(h.closed,[10,11,12])
  assert.equal(h.timers.size,0)
  h.link.close()
})
test('MGU stays passive and does not retry unrelated system errors',async()=>{
  const h=await open(false)
  assert.equal(h.timers.size,0)
  h.incoming(11)
  const rejection=assert.rejects(h.pending,e=>e.code===801)
  h.reads[0].reject({code:801})
  await rejection
  assert.deepEqual(h.closed,[11])
  h.link.close()
})
test('silent socket times out and cleanup discards late reads',async()=>{
  const h=await open()
  h.incoming(11)
  const rejection=assert.rejects(h.pending,/IAP2_TIMEOUT/)
  h.fire(15000)
  await rejection
  h.link.close()
  h.reads[0].resolve(new ArrayBuffer(2))
  await tick()
  assert.equal(h.link.firstRead,undefined)
  assert.deepEqual(h.closed,[11,7])
})
test('pairing lost during read prevents first packet admission',async()=>{
  const h=await open()
  h.incoming(11)
  h.unpair()
  const rejection=assert.rejects(h.pending,/UNPAIRED/)
  h.reads[0].resolve(new ArrayBuffer(1))
  await rejection
  assert.equal(h.link.firstRead,undefined)
  h.link.close()
})
