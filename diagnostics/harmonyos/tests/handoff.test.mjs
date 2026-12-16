import { test } from 'node:test'
import assert from 'node:assert/strict'
import { stripTypeScriptTypes } from 'node:module'
import { runInNewContext } from 'node:vm'
import { readFileSync } from 'node:fs'
import { spawn } from 'node:child_process'
import { once } from 'node:events'
import { createConnection } from 'node:net'
import * as core from '../entry/src/main/ets/probe/Handoff.ts'
import * as linkFamily from '../entry/src/main/ets/probe/LinkFamily.ts'

const source = readFileSync(new URL('../entry/src/main/ets/probe/WifiHandoff.ets', import.meta.url), 'utf8')
const legacy = readFileSync(new URL('./legacy206/flow.ets', import.meta.url),'utf8')
const code = stripTypeScriptTypes((source+legacy).replace(/^import .*$/gm, '').replace(/^export /gm,''), {mode:'transform'})
const token = '00340201'
const host = '192.168.50.11'
const local = '192.168.50.8'
const gateway = '192.168.50.1'
const bytes = text => Uint8Array.from(Buffer.from(text)).buffer
const wait = async () => new Promise(resolve => setImmediate(resolve))

function fixture() {
  const hooks = {}
  const obs = { binds:0, closed:0, sent:0, connect:0, handles:0, listeners:hooks }
  const cellular = { netId:101 }
  const wlan = { netId:102, bindSocket: async tcp => {assert.equal(tcp, channel);obs.binds++} }
  const props = { interfaceName:'wifi_synthetic', linkAddresses:[{ address:{address:local}, prefixLength:24 }], routes:[{ interface:'wifi_synthetic', destination:{address:{address:'0.0.0.0'},prefixLength:0}, hasGateway:true, gateway:{address:gateway} },{interface:'wifi_synthetic',destination:{address:{address:'192.168.50.0'},prefixLength:24},hasGateway:false}] }
  const net = {
    NetBearType:{BEARER_WIFI:1, BEARER_CELLULAR:0},getDefaultNet:async()=>cellular,
    getAllNets:async()=>{obs.handles++;return [cellular,wlan]},
    getNetCapabilities:async h=>({bearerTypes:[h===cellular?0:1],networkCap:[]}),
    getConnectionProperties:async()=>props
  }
  const channel = {
    bind: async x=>{assert.equal(x.address,local)}, close:async()=>{obs.closed++},
    getLocalAddress: async()=>({address:local,port:7000}),
    on:(k,cb)=>hooks[k]=cb,off:k=>delete hooks[k], getRemoteAddress:async()=>({address:host,port:core.PEER_PORT}),
    connect:async opt=>{assert.equal(opt.address.port,core.PEER_PORT);obs.connect++},
    send:async ({data})=>{assert.equal(data.byteLength,1156);obs.sent++}
  }
  const service=runInNewContext(code + '\nhandoff', { ...core, ...linkFamily, net, socket:{constructTCPSocketInstance:()=>channel},setTimeout,clearTimeout })
  const begin=(observer=false,ip=host,marker=token)=>new Promise(resolve=>{
    service.begin(observer,ip,marker,info=>{obs.note=info},(msg,log)=>{resolve(JSON.parse(log.preview('PHONE','ACCEPTED','NOT_QUERIED')))})
  })
  return {begin,service,obs,net,wlan,channel,props,hooks}
}
const entries = report=>report.events.map(s=>s.split(':')[1])
test('refuse global, off-subnet, multicast, gateway, self, invalid markers and malformed IPv4', () => {
  for (const ip of ['','example.org',local,gateway,'192.168.50.0','192.168.50.255','192.168.50.001','192.168.50.300','192.168.51.1','224.0.0.1','1.1.1.1','127.0.0.1'])
    assert.equal(core.eligiblePeer(ip,local,24,[gateway],token),false)
  for (const pin of ['0000000','12345678X','12345678\n','12345a78']) assert.equal(core.eligiblePeer(host,local,24,[],pin),false)
  assert.ok(core.eligiblePeer(host,local,24,[],token))
  assert.ok(!core.eligibleLocal('172.32.1.4',16))
  assert.ok(core.eligibleLocal('172.31.1.4',16))
})
test('bounded allowlist never exports raw addresses, credentials, or a car verdict',()=>{
  const x=new core.HandoffLog(false)
  x.add(host);x.add(token);x.add('START')
  for(let i=0;i<120;i++) x.add(i%2?'ROUTE_OTHER':'ROUTE_CELLULAR')
  const raw=x.preview('PHONE',host,token)
  const result=JSON.parse(raw)
  assert.ok(!raw.includes(host)&&!raw.includes(token))
  assert.equal(result.events.length,80)
  assert.equal(result.truncated,true)
  assert.equal(result.carPlaySession,'UNTESTED')
  assert.equal(result.encoderOutput,'UNTESTED')
  assert.throws(()=>x.preview('CAR','NOT_SEEN','QUERY_ERROR'))
})
test('phone window binds only a socket even with cellular default; no payload or peer connection',async()=>{
  const f=fixture()
  const done=f.begin(true)
  await wait()
  f.service.stop(false)
  const result=await done
  assert.deepEqual(entries(result),['START','ROUTE_CELLULAR','WIFI_ADDRESS_SEEN','V6_LL_SOURCE_NOT_SEEN','V6_LL_ONLINK_ROUTE_NOT_SEEN','V6_OTHER_SOURCE_NOT_SEEN','V6_LL_WAIT_SOURCE','WIFI_SOCKET_BOUND','USER_STOP'])
  assert.equal(f.obs.binds,1)
  assert.equal(f.obs.connect+f.obs.sent,0)
  assert.equal(f.obs.closed,1)
  assert.equal(result.manualSystemWifiPrompt,'ACCEPTED')
  assert.equal(result.carPlaySession,'UNTESTED')
})
test('missing, ambiguous and incomplete network snapshots stop without dialing',async()=>{
  for(const [nets,stage] of [[[], 'NO_WIFI_VISIBLE'],[[{netId:103},{netId:104}], 'MULTIPLE_WIFI'],[null,'NETWORK_READ_ERROR']]){
    const f=fixture()
    f.net.getAllNets=async()=>nets
    assert.ok(entries(await f.begin()).includes(stage))
    assert.equal(f.obs.connect,0)
  }
  const f=fixture()
  f.props.linkAddresses=[]
  assert.ok(entries(await f.begin()).includes('EMPTY_ADDRESSES'))
  f.props.linkAddresses=[{address:{address:'fe80::abcd'},prefixLength:64}]
  assert.ok(entries(await f.begin()).includes('IPV6_ONLY'))
  f.props.linkAddresses=[{address:{address:'169.254.5.1'},prefixLength:16}]
  assert.ok(entries(await f.begin()).includes('NO_PRIVATE_V4'))
  assert.equal(f.obs.binds,0)
})
test('gateway is rejected before opening a socket',async()=>{
  const f=fixture()
  assert.ok(entries(await f.begin(false,gateway)).includes('PEER_REJECTED'))
  assert.equal(f.obs.binds+f.obs.connect,0)
})
test('binding failure prevents default-route fallback',async()=>{
  const f=fixture()
  f.wlan.bindSocket=async()=>{throw Error('denied')}
  assert.ok(entries(await f.begin()).includes('WIFI_BIND_FAILED'))
  assert.equal(f.obs.connect,0);assert.equal(f.obs.closed,1)
})
test('network changes during verification invalidate the old handle',async()=>{
  const f=fixture()
  f.net.getAllNets=async()=>[{...f.wlan,netId:102+f.obs.handles++}]
  assert.ok(entries(await f.begin()).includes('ROUTE_CHANGED'))
  assert.equal(f.obs.connect+f.obs.sent,0)
})
test('TCP alone and a wrong or oversized banner are not proof of the test peer',async()=>{
  for(const payload of ['WRONG','LPH1'+token+'EXTRA']){
    const f=fixture()
    const done=f.begin()
    await wait()
    f.hooks.message({message:bytes(payload)})
    const steps=entries(await done)
    assert.ok(steps.includes('TCP_CONNECTED')&&steps.includes('PEER_MISMATCH'))
    assert.equal(f.obs.sent,0)
    assert.deepEqual(f.hooks,{})
  }
})
test('partial records, early greeting and ACK before send resolution are ordered correctly',async()=>{
  const f=fixture()
  f.channel.connect=async()=>{
    f.hooks.message({message:bytes('LP')});f.hooks.message({message:bytes('H1'+token)})
  }
  f.channel.send=async()=>{f.hooks.message({message:bytes('LPA1'+token)})}
  const r=await f.begin()
  assert.deepEqual(entries(r).slice(-4),['TCP_CONNECTED','PEER_MATCH','BENCH_FRAME_WRITTEN','BENCH_ACK_MATCH'])
  assert.equal(r.manualSystemWifiPrompt,'NOT_APPLICABLE')
  assert.equal(r.carPlaySession,'UNTESTED')
})
test('a failed frame write and a false receipt never become success',async()=>{
  for (const fail of [true,false]){
    const f=fixture()
    f.channel.send=async()=>{if(fail)throw Error('write failed');f.hooks.message({message:bytes('LPA1BAD')})}
    const done=f.begin()
    await wait()
    f.hooks.message({message:bytes('LPH1'+token)})
    const steps=entries(await done)
    assert.ok(!steps.includes('BENCH_ACK_MATCH'))
    assert.equal(steps.at(-1),fail?'FRAME_WRITE_FAILED':'ACK_MISMATCH')
  }
})
test('hide during verification cancels late work before any send',async()=>{
  const f=fixture(), done=f.begin()
  await wait()
  f.hooks.message({message:bytes('LPH1'+token)})
  f.service.stop(true)
  const r=await done
  await wait()
  assert.equal(entries(r).at(-1),'INTERRUPTED')
  assert.equal(f.obs.closed,1);assert.equal(f.obs.sent,0)
})
test('real loopback TCP using the actual Python receiver and TS-generated bytes (not a device)', {timeout:6000}, async t=>{
  const py=spawn('python3',['-B','-u','-c',[
    'import socket,sys',
    'from bench_peer import receive_one',
    's=socket.socket();s.bind(("127.0.0.1",0));s.listen(1);s.settimeout(4)',
    'print(s.getsockname()[1])',
    'c,_=s.accept()',
    'with c: ok=receive_one(c,b"'+token+'")',
    's.close();sys.exit(0 if ok else 1)'].join('\n')], {cwd:new URL('../tools/', import.meta.url)})
  t.after(()=>py.kill())
  const finished=once(py,'exit')
  const [line]=await once(py.stdout,'data')
  const port=Number(line.toString().trim())
  const f=fixture()
  let tcp
  f.channel.connect=async()=>{
    tcp=createConnection(port,'127.0.0.1')
    tcp.on('data',buf=>f.hooks.message?.({message:Uint8Array.from(buf).buffer}))
    tcp.on('close',()=>f.hooks.close?.())
    await once(tcp,'connect')
  }
  f.channel.send=async ({data})=>{tcp.write(Buffer.from(data))}
  f.channel.close=async()=>tcp?.destroy()
  const r=await f.begin()
  assert.equal(entries(r).at(-1),'BENCH_ACK_MATCH')
  assert.equal((await finished)[0],0)
})

test('206 archived panel regression; run observer, preview, reset, stop and background with host doubles',async()=>{
  const load=path=>readFileSync(new URL('../entry/src/main/ets/'+path,import.meta.url),'utf8')
  const index=load('pages/Index.ets'), panel=readFileSync(new URL('./legacy206/panel.ets',import.meta.url),'utf8'), stage=load('EntryAbility.ets')
  assert.match(index,/HandoffPanel\(\)\s+LocalMediaPanel\(\)\s+this\.parkedPanel\(\)/)
  assert.match(panel,/Button\('已驻车，观察 60 秒'\).*this\.startCheck\(\)/)
  assert.match(panel,/Button\('仅连接我的测试端一次'\)[^{}]+\{ this\.startCheck\(\) \}/)
  assert.match(panel,/Button\('真机 · 查看切网记录'\).*this\.show\('PHONE'\)/)
  assert.match(panel,/Button\('结束本次检查'\).*handoff\.stop\(false\)/)
  assert.match(stage,/onBackground\(\): void \{[^}]*dualBench\.background\(\)/)
  const f=fixture()
  const actions='class HandoffPanel {'+panel.split('struct HandoffPanel {')[1].split('@Builder')[0]
    .replace(/@StorageProp\(.+\) @Watch\(.+\) /g,'').replaceAll('@State ','')+'}'
  const view=runInNewContext(stripTypeScriptTypes(actions,{mode:'transform'})+'\nnew HandoffPanel()',{
    ...core,handoff:f.service,codecDeclaration:()=> 'AVC_HW_DECLARED'
  })
  view.startCheck()
  await wait()
  assert.ok(view.running)
  assert.equal(f.obs.connect,0)
  view.left()
  view.show('PHONE')
  assert.equal(entries(JSON.parse(view.details)).at(-1),'INTERRUPTED')
  view.peerMode=true;view.hostText=host;view.pairText=token
  view.startCheck()
  await wait()
  assert.equal(view.pairText+view.hostText+view.details,'')
  assert.equal(f.obs.connect,1)
  f.service.stop(false)
  view.show('EMULATOR')
  assert.equal(JSON.parse(view.details).environmentDeclared,'EMULATOR')
  assert.equal(JSON.parse(view.details).codecDeclaration,'AVC_HW_DECLARED')
  assert.equal(entries(JSON.parse(view.details)).at(-1),'USER_STOP')
})
test('all panel windows terminate on time and never promote a stale callback',async()=>{
  const timers=new Map()
  let number=0
  const service=runInNewContext(code+'\nhandoff',{...core,...linkFamily,net:{getAllNets:()=>new Promise(()=>{})},
    setTimeout:(fn,ms)=>{timers.set(++number,{fn,ms});return number},clearTimeout:id=>timers.delete(id)})
  for(const [observer,ms,expected] of [[true,4000,'SAMPLE_TIMEOUT'],[true,60000,'WINDOW_END'],[false,8000,'PEER_TIMEOUT']]){
    const result=[]
    service.begin(observer,host,token,()=>{},(info,log)=>result.push(entries(JSON.parse(log.preview('PHONE','','')))))
    const set=[...timers.values()]
    set.find(t=>t.ms===ms).fn()
    for(const t of set)t.fn()
    assert.equal(result.length,1)
    assert.equal(result[0].at(-1),expected)
    timers.clear()
  }
})
test('208 release labels, two-layer resources and the drill remain separate from vehicle stages',()=>{
  const read=p=>readFileSync(new URL('../'+p,import.meta.url))
  const {app}=JSON.parse(read('AppScope/app.json5'))
  assert.deepEqual([app.versionCode,app.versionName,app.icon,app.vendor],[208,'0.2.8','$media:linkprobe_layered','LinkProbe'])
  assert.equal(JSON.parse(read('entry/src/main/module.json5')).module.abilities[0].icon,app.icon)
  assert.equal(JSON.parse(read('entry/src/main/module.json5')).module.abilities[0].startWindowIcon,'$media:linkprobe_foreground')
  assert.equal(JSON.parse(read('AppScope/resources/base/element/string.json')).string[0].value,'连测匣')
  for(const root of ['AppScope','entry/src/main']){
    const dir=root+'/resources/base/media/'
    const layers=JSON.parse(read(dir+'linkprobe_layered.json'))['layered-image']
    for(const name of ['background','foreground']){
      const image=read(dir+layers[name].replace('$media:','')+'.png')
      assert.equal(image.readUInt32BE(16),1024);assert.equal(image.readUInt32BE(20),1024)
      assert.equal(image[25],name==='background'?2:6)
    }
  }
  assert.doesNotMatch(source,/setAppNet|getScanInfos|\bssid\b|sppConnect|console\.|\.send\(.*(?:code|ip)/i)
  assert.equal((legacy.match(/tcp\.connect\(/g)||[]).length,1)
})

const {LinkFamily,LinkFamilyTracker,RouteSample}=linkFamily
const wifi='wifi_synthetic'
const feRoute=(iface=wifi,via=false,excluded=false,address='fe80::',bits=64)=>new RouteSample(address,bits,iface,via,excluded)

test('IPv4 socket bind, other global IPv6 or a default IPv6 route do not authorize a link-local peer',()=>{
  const v6Default=new RouteSample('::',0,wifi,true,false)
  const own=['192.168.88.7','2001:db8::8','::','::1','ff02::1']
  const l=new LinkFamily(wifi,own,[v6Default,feRoute()])
  assert.equal(l.status(),'V6_LL_WAIT_SOURCE')
  assert.equal(l.supportingV6,'V6_OTHER_SOURCE_SEEN')
  assert.equal(l.peerRoute('fe80::11%wifi_synthetic',true),'V6_LL_WAIT_SOURCE')
})
test('candidate is fail-closed for absent link information, off-link routes, wrong scope or another network',()=>{
  assert.equal(new LinkFamily('', ['fe80::8'], [feRoute()]).status(),'V6_LL_WAIT_INTERFACE')
  assert.equal(new LinkFamily(wifi, ['fe80::8'], []).status(),'V6_LL_WAIT_ROUTE_UNKNOWN')
  assert.equal(new LinkFamily(wifi, ['fe80::8%other'], [feRoute()]).status(),'V6_LL_WAIT_SOURCE_SCOPE')
  for (const route of [feRoute('other'),feRoute(wifi,true),feRoute(wifi,false,true),feRoute(wifi,false,false,'::',0)]) {
    assert.equal(new LinkFamily(wifi,['fe80::8'],[route]).status(),'V6_LL_WAIT_ONLINK_ROUTE')
  }
  const now=new LinkFamily(wifi, ['fe80::8'], [feRoute()])
  assert.equal(now.peerRoute('fe80::11',false),'UNVERIFIED_PEER')
  assert.equal(now.peerRoute('fe80::11%other',true),'WRONG_PEER_SCOPE')
  assert.equal(now.peerRoute('FE80:0:0:0:0000:0000:0000:0008',true),'SELF_ADDRESS')
  assert.equal(now.peerRoute('fe91::11',true),'NO_MATCHING_ONLINK_ROUTE')
  for(const addr of ['fe80::::11','fc80::9','::','fe80::a:b:c:d:e:f:g:h','fe80::12345']) {
    assert.equal(now.peerRoute(addr,true),'NOT_LINK_LOCAL_PEER')
  }
  assert.equal(now.peerRoute('fe80::11%'+wifi,true),'ELIGIBLE_NOT_CONNECTED')
  const exclusion=new LinkFamily(wifi,['fe80::8'], [feRoute(),feRoute(wifi,false,true,'fe80::11',128)])
  assert.equal(exclusion.peerRoute('fe80::11',true),'PEER_ROUTE_EXCLUDED')
})

test('readiness is trackable only on the same live handle and interface',()=>{
  const t=new LinkFamilyTracker()
  assert.equal(t.next(103,wifi,'V6_LL_WAIT_SOURCE'),'')
  assert.equal(t.next(103,wifi,'V6_LL_LOCAL_CANDIDATE'),'V6_LL_SAME_NETWORK_READY_LATE')
  assert.equal(t.next(103,wifi,'V6_LL_WAIT_ONLINK_ROUTE'),'V6_LL_SAME_NETWORK_READINESS_LOST')
  assert.equal(t.next(103,'new_if','V6_LL_LOCAL_CANDIDATE'),'V6_LL_NETWORK_EPOCH_CHANGED')
  assert.equal(t.next(104,'new_if','V6_LL_LOCAL_CANDIDATE'),'V6_LL_NETWORK_EPOCH_CHANGED')
  t.next(0,'','')
  assert.equal(t.next(104,'new_if','V6_LL_LOCAL_CANDIDATE'),'')
})

test('same Wi-Fi starts IPv4-only, late IPv6 is observed locally; never dials or promotes car state',async()=>{
  const f=fixture()
  const done=f.begin(true)
  await wait()
  f.props.linkAddresses.push({address:{address:'fe80::8'},prefixLength:64})
  f.props.routes.push({interface:wifi,hasGateway:false,destination:{address:{address:'fe80::'},prefixLength:64}})
  await new Promise(resolve=>setTimeout(resolve,1050))
  f.service.stop(false)
  const r=await done
  const s=entries(r)
  assert.ok(s.indexOf('WIFI_SOCKET_BOUND') > s.indexOf('V6_LL_WAIT_SOURCE'))
  assert.ok(s.indexOf('V6_LL_SAME_NETWORK_READY_LATE') > s.indexOf('WIFI_SOCKET_BOUND'))
  assert.equal(r.carPlaySession,'UNTESTED')
  assert.equal(f.obs.sent+f.obs.connect,0)
  assert.equal(f.obs.binds,1)
  assert.doesNotMatch(JSON.stringify(r),/fe80|wifi_synthetic/i)
})

test('native route proof requires most-specific direct prefix on the authorized Wi-Fi',()=>{
  const {onLinkV4,PeerRouteLease}=linkFamily
  const r=(host,bits,gateway=false,iface=wifi,excluded=false)=>new RouteSample(host,bits,iface,gateway,excluded)
  assert.equal(onLinkV4(host,wifi,[r('0.0.0.0',0,true)]),false)
  assert.equal(onLinkV4(host,wifi,[r('192.168.50.0',24,false,'not_wifi')]),false)
  assert.equal(onLinkV4(host,wifi,[r('192.168.50.0',24)]),true)
  assert.equal(onLinkV4(host,wifi,[r('192.168.50.0',24),r(host,32,true)]),false)
  assert.equal(onLinkV4(host,wifi,[r('192.168.50.0',24),r(host,32,false,wifi,true)]),false)
  assert.equal(onLinkV4(host,wifi,[r('192.168.50.0',29)]),false)
  assert.equal(new PeerRouteLease(8,wifi).contains(8,wifi),true)
  assert.equal(new PeerRouteLease(8,wifi).contains(9,wifi),false)
  assert.equal(new PeerRouteLease(8,wifi).contains(8,'other'),false)
})
test('native bench waits before any TCP until same Wi-Fi receives peer route',async()=>{
  const f=fixture()
  const direct=f.props.routes.pop()
  const d=f.begin()
  await wait()
  assert.equal(f.obs.connect+f.obs.binds,0)
  f.props.routes.push(direct)
  await new Promise(resolve=>setTimeout(resolve,280))
  assert.equal(f.obs.connect,1);assert.equal(f.obs.binds,1)
  f.hooks.message({message:bytes('LPH1'+token)})
  await wait()
  f.hooks.message({message:bytes('LPA1'+token)})
  const result=await d
  const s=entries(result)
  assert.ok(s.includes('PEER_ONLINK_PENDING'))
  assert.ok(s.indexOf('TCP_CONNECTED')>s.indexOf('PEER_ONLINK_READY'))
  assert.equal(s.at(-1),'BENCH_ACK_MATCH')
})
test('native bench never hands a waiting test to replacement interface or emits a late result',async()=>{
  const f=fixture()
  f.props.routes.pop()
  const d=f.begin()
  await wait()
  f.props.interfaceName='foreign_if'
  const result=await d
  assert.equal(entries(result).at(-1),'PEER_NETWORK_CHANGED')
  assert.equal(f.obs.connect+f.obs.binds,0)
  const g=fixture()
  g.props.routes.pop()
  const pending=g.begin()
  await wait()
  g.service.stop(true)
  g.props.routes.push({interface:wifi,hasGateway:false,destination:{address:{address:'192.168.50.0'},prefixLength:24}})
  await new Promise(resolve=>setTimeout(resolve,280))
  assert.equal(entries(await pending).at(-1),'INTERRUPTED')
  assert.equal(g.obs.connect+g.obs.binds,0)
})
test('native route changing before image ACK cannot be presented as a validated transfer',async()=>{
  const f=fixture(),done=f.begin()
  await wait()
  f.hooks.message({message:bytes('LPH1'+token)})
  await wait()
  f.props.routes.pop()
  f.hooks.message({message:bytes('LPA1'+token)})
  assert.equal(entries(await done).at(-1),'ROUTE_CHANGED')
})
