// Host boundary tests of production logic. No device/network verdicts.
import { test } from 'node:test'
import assert from 'node:assert/strict'
import { createHash, randomBytes } from 'node:crypto'
import { stripTypeScriptTypes } from 'node:module'
import { readFileSync } from 'node:fs'
import { runInNewContext } from 'node:vm'

const root = '../entry/src/main/ets/probe/'
const src = ['Handoff.ts','LinkFamily.ts','WifiHandoff.ets','GateLog.ets','BenchLease.ts','DualStackBench.ets']
  .map(file=>readFileSync(new URL(root+file,import.meta.url),'utf8').replace(/^import .*$/gm,'').replace(/^export /gm,'')).join('\n')
const program = stripTypeScriptTypes(src,{mode:'transform'})+'\n;({ dualBench, summaryJson, timelineJsonl, LinkSnapshot, AddressFact, RouteSample, validPeer, Proof })'
const iface='test_wifi'
const code='00156238'
const v4='192.168.23.21'
const v6='fe80::24'
const peer='192.168.23.22'
const peer6='fe80::31'
const sha=s=>createHash('sha256').update(s).digest('hex')
const cryptoFramework={
  createRandom:()=>({generateRandomSync:len=>({data:randomBytes(len)})}),
  createMd:alg=>{const h=createHash(alg);return {updateSync:b=>h.update(b.data),digestSync:()=>({data:h.digest()})}}
}
const tick=()=>new Promise(resolve=>setImmediate(resolve))
const address=(s,bits=64)=>({address:{address:s},prefixLength:bits})
const route=(s,bits=64)=>({destination:address(s,bits),interface:iface,hasGateway:false})
function host() {
  let time=0,id=0
  const timers=new Map()
  const history=[]
  const watch={}
  const hooks={}
  const h={netId:3,bindSocket:async()=>history.push('bound')}
  const props={interfaceName:iface,linkAddresses:[address(v4,24),address(v6)],routes:[route('fe80::'),route('192.168.23.0',24)]}
  const net={
    NetBearType:{BEARER_WIFI:1,BEARER_CELLULAR:0},
    createNetConnection:()=>({register:cb=>cb(),unregister:cb=>{history.push('unregister');cb()},on:(k,cb)=>watch[k]=cb}),
    getAllNets:async()=>[h],
    getNetCapabilities:async()=>({bearerTypes:[1]}),
    getDefaultNet:async()=>({netId:5}),
    getConnectionProperties:async()=>structuredClone(props)
  }
  const expected=msg=>{
    const m=/^HP028 ([0-9a-f]{32}) ([0-9a-f]{64})\n$/.exec(msg)
    assert.ok(m)
    assert.equal(m[2],sha('HP028|'+m[1]+'|'+code))
    return 'HP028-ACK '+m[1]+' '+sha('HP028-ACK|'+m[1]+'|'+code)+'\n'
  }
  const channel={
    bind:async x=>{assert.equal(x.address,v4);assert.equal(x.family,1)},
    getLocalAddress:async()=>({address:v4,port:42100}),
    getRemoteAddress:async()=>({address:peer,port:41200}),
    connect:async()=>history.push('connect'),
    send:async({data})=>{
      const ack=expected(data)
      history.push('send')
      for(const s of [ack.slice(0,12),ack.slice(12)]) hooks.message({message:Uint8Array.from(Buffer.from(s)).buffer})
    },
    close:async()=>history.push('close'),on:(k,cb)=>hooks[k]=cb,off:k=>delete hooks[k]
  }
  const bridge={
    bind6:(id,netId,name,src,addr,port,line,ack)=>{
      assert.deepEqual([netId,name,src,addr,port],[3,iface,v6,peer6,41200])
      assert.equal(ack,expected(line));history.push('bind6');return 'BOUND'
    },
    step6:()=>{if(!history.includes('connect6')){history.push('connect6');return 'CONNECTED'}
      history.push('ack6');return 'ACK'},
    close6:()=>history.push('close6')
  }
  const mod=runInNewContext(program,{
    cryptoFramework,net,socket:{constructTCPSocketInstance:()=>channel},
    systemDateTime:{TimeType:{STARTUP:0},getUptime:()=>time},
    bind6:(...a)=>bridge.bind6(...a),step6:()=>bridge.step6(),close6:()=>bridge.close6(),
    setTimeout:(cb,ms)=>{timers.set(++id,{cb,at:time+ms});return id},clearTimeout:key=>timers.delete(key)
  })
  const bench=mod.dualBench
  bench.foreground()
  const start=(family,confirmed=true)=>bench.start(family,confirmed,family===4?peer:peer6,41200,code,
    (info,r4,r6,done)=>{if(done)history.push('done')})
  async function advance(ms){
    const limit=time+ms
    await tick()
    while(timers.size){
      const [key,t]=[...timers].sort((a,b)=>a[1].at-b[1].at)[0]
      if(t.at>limit)break
      timers.delete(key);time=t.at;t.cb();await tick()
    }
    time=limit
  }
  return {mod,start,advance,net,h,props,bridge,channel,watch,hooks,history,timers,bench,events:()=>JSON.parse(mod.summaryJson()).events}
}
test('IPv6 LL, ULA, default, wrong scope and interface remain independent from IPv4',()=>{
  const {validPeer,LinkSnapshot,AddressFact,RouteSample}=host().mod
  const check=(src,prefix,bits=64,dev=iface,target=peer6)=>{
    const l=new LinkSnapshot('r',1,3,iface,src?[new AddressFact(src,64)]:[],
      prefix?[new RouteSample(prefix,bits,dev,false,false)]:[],[],0)
    return l.statusV6(target)
  }
  assert.equal(check(v6,'fe80::').ready(),true)
  assert.equal(check('fd01::7','fd01::',64,iface,'fd01::6').ready(),true)
  assert.equal(check(v6,null).route,'ROUTE_UNKNOWN')
  assert.equal(check(null,'fe80::').source,'SOURCE_MISSING')
  for(const a of [check(v6,'::',0),check(v6,'fe80::',64,'other'),check(v6+'%other','fe80::'),
    check('2001:db8::1','fe80::'),check(v6,'fd99::'),check(v6,'fe80::',64,iface,v6)]) assert.equal(a.ready(),false)
  for(const addr of ['::','::1','fe80::2%en0','ff02::1','2001:db8::1','fe80::zz']) assert.equal(validPeer(6,addr,4200,code),false)
  assert.equal(validPeer(4,peer,80,code),false)
  assert.equal(validPeer(4,peer,4200,'1234'),false)
})
test('HOST only: v4 exact digest + fragmented early ACK; v6-only uses explicitly scoped bridge, no v4 dependency',async()=>{
  for(const fam of [4,6]){
    const f=host()
    f.props.linkAddresses=f.props.linkAddresses.filter(a=>a.address.address.includes(':')===(fam===6))
    f.start(fam);await tick()
    const e=f.events()
    assert.deepEqual(e.slice(-5).map(x=>x.stage),['SOURCE','ROUTE','BIND','TCP','ACK'].map(s=>'BENCH_'+s+'_V'+fam))
    assert.ok(e.every(x=>x.source==='HOST'&&x.schema===3&&Object.keys(x).length===14))
    assert.equal(e.at(-1).evidenceKind,'REMOTE_ACK')
    assert.equal(e.at(-1).result,'PASS')
    assert.deepEqual(f.mod.timelineJsonl().trim().split('\n').map(x=>JSON.parse(x)),e)
    assert.doesNotMatch(f.mod.summaryJson(),/test_wifi|192\.168|fe80:|HP028|[a-f0-9]{32}/)
    assert.equal(f.history.filter(x=>x.startsWith('close')).length,1)
    assert.equal(f.timers.size,0)
  }
})
test('bounded wait for missing route; a new interface, stale callback or foreground loss cancels immediately',async()=>{
  for(const outcome of ['ready','switch','cancel','background','expire']){
    const f=host()
    f.props.routes=[]
    f.start(6);await tick()
    assert.deepEqual(f.history,[])
    if(outcome==='ready')f.props.routes=[route('fe80::')]
    if(outcome==='switch')f.props.interfaceName='other'
    if(outcome==='cancel')f.bench.cancel()
    if(outcome==='background')f.bench.background()
    await f.advance(3500)
    f.watch.netLost(f.h)
    assert.equal(f.events().at(-1).code,({ready:'ACK_VERIFIED',switch:'NETWORK_CHANGED',cancel:'USER_CANCELLED',
      background:'BACKGROUND',expire:'ROUTE_UNKNOWN'})[outcome])
    assert.equal(f.history.includes('bind6'),outcome==='ready')
    assert.equal(f.history.filter(s=>s==='done').length,1)
    assert.equal(f.timers.size,0)
  }
})
test('no speculative calls for consent failure, permission denial, ambiguous Wi-Fi, changed route or invalid ACK',async()=>{
  const blocked=host();blocked.start(4,false);assert.deepEqual(blocked.history,['done'])
  for(const mode of ['deny','multi','lost','ack','timeout']){
    const f=host()
    if(mode==='deny')f.net.getAllNets=async()=>{throw {code:201}}
    if(mode==='multi')f.net.getAllNets=async()=>[f.h,{netId:4}]
    if(mode==='lost')f.channel.connect=async()=>{f.props.routes=[];f.watch.netConnectionPropertiesChange({netHandle:f.h,connectionProperties:f.props})}
    if(mode==='ack')f.channel.send=async()=>{f.hooks.message({message:new ArrayBuffer(129)})}
    if(mode==='timeout')f.channel.connect=()=>new Promise(()=>{})
    f.start(4);await f.advance(3500)
    assert.equal(f.events().at(-1).code,({deny:'PERMISSION_DENIED',multi:'MULTIPLE_WIFI',lost:'NETWORK_CHANGED',
      ack:'BENCH_ACK_MISMATCH',timeout:'TCP_TIMEOUT'})[mode])
    assert.ok(!f.history.includes('send'))
    assert.equal(f.timers.size,0)
  }
})
test('observer takes seven scheduled samples, never opens a socket or marks receiver success',async()=>{
  const f=host()
  f.start(0);await f.advance(61000)
  assert.deepEqual(f.events().filter(e=>e.stage==='CAR_SOURCE_V6').map(e=>e.elapsedMs),[0,2000,5000,10000,20000,40000,60000])
  assert.equal(f.events().find(e=>e.stage==='CAR_REMOTE').result,'UNKNOWN')
  assert.deepEqual(f.history,['unregister','done'])
})
