// Node 24. Exercise the real probe control flow with local doubles, never device services.
import { test } from 'node:test'
import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { stripTypeScriptTypes } from 'node:module'
import { runInNewContext } from 'node:vm'
import * as model from '../entry/src/main/ets/probe/Observations.ts'

const { Findings, Outcome } = model
function harness(file, exports, doubles) {
  const source = readFileSync(new URL('../entry/src/main/ets/probe/' + file + '.ets', import.meta.url), 'utf8')
  const body = source.replace(/^import .*$/gm, '').replace(/^export /gm, '')
  return runInNewContext(stripTypeScriptTypes(body, { mode: 'transform' }) + '\n({' + exports + '})',
    { ...model, canIUse: () => true, setTimeout, clearTimeout, ...doubles })
}
const network = doubles => harness('NativeProbes', 'wifi,loopback', doubles)
const audioCheck = doubles => harness('AudioCheck', 'sound', doubles).sound

test('absent capabilities do not open sockets, request permission or access audio formats', async () => {
  const off = {canIUse: () => false}
  const f = new Findings()
  const probe = network(off), audio = audioCheck(off)
  await probe.wifi(f)
  await probe.loopback(f)
  await audio.run(false, {}, f)
  await audio.run(true, {}, f)
  for (const key of ['wifi', 'loopback', 'capture', 'playback']) assert.equal(f[key], Outcome.Unavailable)
})

test('a partial network read is uncertain unless Wi-Fi was seen', async () => {
  const f = new Findings()
  const net = {
    NetBearType: {BEARER_WIFI: 1}, getAllNets: async () => [0,1],
    getNetCapabilities: async i => { if (!i) throw Error('stale'); return {bearerTypes:[0]} }
  }
  const probe = network({net})
  await probe.wifi(f)
  assert.equal(f.wifi, Outcome.Untested)
  net.getNetCapabilities = async () => ({bearerTypes:[1]})
  assert.match(await probe.wifi(f), /检测到 Wi-Fi/)
  assert.equal(f.wifi, Outcome.Public)
})

test('UDP requires a matching receive and successful close, even after a previous pass', async () => {
  const f = new Findings(), handlers = {}
  let closes=0
  const udp = {
    bind: async () => {}, getLocalAddress: async () => ({address:'127.0.0.1',port:43210}),
    on: (k, fn) => { handlers[k]=fn }, off: k => { delete handlers[k] },
    send: async ({data,address}) => handlers.message({message:data,remoteInfo:address}),
    close: async () => { closes++ }
  }
  const probe = network({socket:{constructUDPSocketInstance:()=>udp}})
  await probe.loopback(f)
  assert.equal(f.loopback, Outcome.Public)
  udp.bind = async () => { throw Error('bind') }
  await probe.loopback(f)
  assert.equal(f.loopback, Outcome.Untested)
  udp.bind = async () => {}
  udp.close = async () => { closes++; throw Error('close') }
  await probe.loopback(f)
  assert.equal(f.loopback, Outcome.Untested)
  assert.deepEqual(handlers,{})
  assert.equal(closes,3)
})

const audio = {AudioSamplingRate:{}, AudioChannel:{}, AudioSampleFormat:{}, AudioEncodingType:{},
  SourceType:{}, StreamUsage:{}, AudioDataCallbackResult:{VALID:1}}

test('background while waiting for consent never starts the microphone', async () => {
  let grant, creates=0
  const check=audioCheck({
    audio:{...audio,createAudioCapturer:async()=>{creates++}},
    abilityAccessCtrl:{createAtManager:()=>({requestPermissionsFromUser:()=>new Promise(r=>{grant=r})})}
  })
  const f = new Findings()
  const done = check.run(true,{},f)
  check.cancel()
  grant({authResults:[0]})
  await done
  assert.equal(creates,0)
  assert.equal(f.capture,Outcome.Untested)
})

test('playback cancellation silences late callbacks and releases the renderer', async () => {
  const f = new Findings()
  let write, release=0, stop=0
  const renderer = {
    on: (_, fn) => {write=fn}, start: async()=>{}, stop: async()=>{stop++}, release:async()=>{release++}
  }
  const check = audioCheck({audio:{...audio,createAudioRenderer:async()=>renderer}})
  const done = check.run(false,{},f)
  await new Promise(r=>setImmediate(r))
  const pcm=new Int16Array(128)
  write(pcm.buffer)
  assert.ok(pcm.some(n=>n!==0))
  check.cancel()
  write(pcm.buffer)
  assert.ok(pcm.every(n=>n===0))
  await done
  assert.deepEqual([stop,release,f.playback],[1,1,Outcome.Untested])
})

test('dynamic status fields bind directly to ArkUI Text nodes', () => {
  const ui=readFileSync(new URL('../entry/src/main/ets/pages/Index.ets',import.meta.url),'utf8')
  for(const key of ['bt','wifiText','udpText','point','mic','playback']) assert.ok(ui.includes('Text(this.'+key+')'))
  assert.match(ui,/Text\('绘制帧 ' \+ this\.frame/)
  assert.doesNotMatch(ui,/\bbackground:\s*number/)
})

test('parked snapshots: preserve phone state, not network or vehicle identity', async () => {
  const f = new Findings()
  const access = {BluetoothState: {STATE_OFF:0, STATE_ON:2, STATE_BLE_ON:5}, getState:()=>2}
  const net = {NetBearType:{BEARER_WIFI:1},getAllNets:async()=>[0],getNetCapabilities:async()=>({bearerTypes:[1]})}
  const grant={authResults:[0]}
  const probe=harness('NativeProbes','radio,wifi',{
    access,net,bt:{getBluetoothScanMode:()=>4},
    abilityAccessCtrl:{createAtManager:()=>({requestPermissionsFromUser:async()=>grant})}
  })
  await probe.radio({}, f)
  await probe.wifi(f)
  const get=()=>JSON.parse(model.parkedPreview('EMULATOR',[f],'LISTED',new Findings(),'YES'))
  assert.deepEqual(get().phoneSamples[0],{
    phase:'BEFORE',radio:'CLASSIC_ON',discovery:'GENERAL',wifiBearer:'SEEN',localUdp:'NOT_VERIFIED'
  })
  assert.equal(get().manualHeadUnit,'UNKNOWN')
  grant.authResults[0]=-1
  net.getNetCapabilities=async()=>{throw Error('private ssid')}
  await probe.radio({},f)
  await probe.wifi(f)
  assert.deepEqual(get().phoneSamples[0],{
    phase:'BEFORE',radio:'DENIED',discovery:'UNKNOWN',wifiBearer:'UNKNOWN',localUdp:'NOT_VERIFIED'
  })
  grant.authResults[0]=0
  access.getState=()=>0
  net.getAllNets=async()=>[]
  await probe.radio({},f)
  await probe.wifi(f)
  assert.equal(get().phoneSamples[0].radio,'OFF')
  assert.equal(get().phoneSamples[0].wifiBearer,'NOT_SEEN')
})

test('parked allowlist blocks free text, unknown fields, impossible stages and fake routes', () => {
  const f=new Findings()
  const secret='token=abc 12:34:56:78:9A:BC gps=34.5678 ssid=hidden 123456'
  for (const name of Object.keys(f)) f[name]=secret
  f.radio=f.discoverability=Outcome.Authorized
  f.wifi=f.playback=Outcome.Public
  f.deviceId=secret
  const raw=model.parkedPreview('EMULATOR',[f,f,f],secret,f,secret)
  assert.doesNotMatch(raw,/token|gps|ssid|123456|deviceId|12:34/)
  const report=JSON.parse(raw)
  assert.equal(report.schema,'hp.parked.1')
  assert.equal(report.manualHeadUnit,'UNKNOWN')
  assert.equal(report.testToneOutput,'UNKNOWN')
  assert.equal(report.manuallyHeardInCar,'UNKNOWN')
  assert.equal(report.carPlaySession,'UNTESTED')
  assert.deepEqual(report.phoneSamples.map(x=>x.phase),['BEFORE','ADDING_DEVICE','AFTER'])
  for (const samples of [[],[f,f,f,f]]) assert.throws(()=>model.parkedPreview('PHONE',samples,'LISTED',f,'YES'))
  for (const env of ['','CAR','unknown']) assert.throws(()=>model.parkedPreview(env,[f],'LISTED',f,'YES'))
  assert.equal(JSON.parse(model.preview(f,'EMULATOR')).schema,1)
})

test('parked manual choices cannot promote phone readings to vehicle evidence', () => {
  const f=new Findings()
  f.outputRoute='A2DP'
  const get=()=>JSON.parse(model.parkedPreview('EMULATOR',[f,f,f],'MEDIA_CONNECTED',f,'YES'))
  assert.equal(get().testToneOutput,'UNTESTED')
  assert.equal(get().manuallyHeardInCar,'UNKNOWN')
  f.playback=f.loopback=Outcome.Public
  assert.equal(get().testToneOutput,'A2DP')
  assert.equal(get().phoneSamples[2].localUdp,'ECHO_MATCH')
  assert.equal(get().manuallyHeardInCar,'YES')
  assert.equal(get().manualHeadUnit,'MEDIA_CONNECTED')
  assert.equal(get().carPlaySession,'UNTESTED')
  assert.ok(JSON.parse(model.preview(f,'EMULATOR')).carStages.every(s=>s.result==='UNTESTED'))
})

test('only the current renderer route type is reported; a query error does not cancel audio', async () => {
  for (const [devices,expected] of [[[8],'A2DP'], [[2],'OTHER'], [[0],'UNKNOWN'], [[8,2],'MULTIPLE'], [[], 'UNKNOWN'], [null,'UNKNOWN']]) {
    let write
    const renderer={
      on:(_,fn)=>{write=fn}, start:async()=>write(new ArrayBuffer(128)),
      stop:async()=>{},release:async()=>{},
      getCurrentOutputDevicesSync:()=>devices.map(deviceType=>({deviceType,deviceName:'forbidden'}))
    }
    const check=audioCheck({
      audio:{...audio,DeviceType:{BLUETOOTH_A2DP:8,INVALID:0},createAudioRenderer:async()=>renderer},
      setTimeout:(fn)=>setTimeout(fn,1)
    })
    const f=new Findings()
    f.outputRoute='A2DP'
    await check.run(false,{},f)
    assert.equal(f.playback,Outcome.Public)
    assert.equal(f.outputRoute,expected)
    assert.doesNotMatch(model.parkedPreview('EMULATOR',[f,f,f],'FAILED',f,'NO'),/forbidden/)
  }
})
