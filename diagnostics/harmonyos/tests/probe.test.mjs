import assert from 'node:assert/strict'
import { test } from 'node:test'
import { readFileSync } from 'node:fs'
import { Findings, Outcome, visible, isLocalEcho, tone, preview } from '../entry/src/main/ets/probe/Observations.ts'

const read = path => readFileSync(new URL('../' + path, import.meta.url),'utf8')
const json = path => JSON.parse(read(path))
const initial = () => JSON.parse(preview(new Findings(), 'EMULATOR'))

test('separate Stage entry, no signing material, SDK target', () => {
  const app = json('AppScope/app.json5').app
  assert.equal(app.bundleName,'com.chenyifan.harmonyplay.nativeprobe')
  assert.equal(app.versionName,'0.2.8')
  assert.deepEqual(json('build-profile.json5').app.signingConfigs,[])
  assert.equal(json('build-profile.json5').app.products[0].targetSdkVersion,'26.0.1')
  assert.equal(json('entry/src/main/module.json5').module.mainElement,'EntryAbility')
  assert.match(read('entry/src/main/ets/EntryAbility.ets'),/loadContent\('pages\/Index'\)/)
})

test('permissions limited to network and two foreground consent checks', () => {
  const permissions = json('entry/src/main/module.json5').module.requestPermissions
  assert.deepEqual(permissions.map(p=>p.name).sort(),['ACCESS_BLUETOOTH','GET_NETWORK_INFO','INTERNET','MICROPHONE'].map(x=>'ohos.permission.'+x))
  for (const p of permissions.filter(p => /BLUETOOTH|MICROPHONE/.test(p.name))) {
    assert.equal(p.usedScene.when,'inuse')
    assert.ok(json('entry/src/main/resources/base/element/string.json').string.find(s=>'$string:'+s.name===p.reason))
  }
})
test('scan modes: connectable is not discoverable; unknown fails closed', () => {
  assert.deepEqual([0,1,2,3,4,5,-1,99].map(visible),['当前不可发现','当前不可发现','常规可发现','有限可发现','常规可发现','有限可发现','模式未知','模式未知'])
})
test('UDP receive requires loopback, assigned port, exact size and marker', () => {
  const marker = new Uint8Array([72,80,2,0]).buffer
  const check = (data=marker,host='127.0.0.1',port=40000,expected=40000) => isLocalEcho(data,host,port,expected)
  assert.ok(check())
  assert.equal(check(marker,'192.0.2.1'),false)
  assert.equal(check(marker,undefined,1),false)
  assert.equal(check(marker,undefined,0,0),false)
  assert.equal(check(marker,undefined,65536,65536),false)
  assert.equal(check(marker.slice(0,3)),false)
  assert.equal(check(new Uint8Array([72,80,2,1]).buffer),false)
})
test('tone has bounded amplitude, continuity across callbacks and silence after 300 ms', () => {
  const all = new Int16Array(17000)
  assert.equal(tone(all.buffer,0),all.length)
  assert.equal(all[0],0)
  assert.ok(all.some(n=>n>850))
  assert.ok(all.every(n=>Math.abs(n)<=900))
  assert.ok(all.slice(14400).every(n=>n===0))
  const block = new Int16Array(512)
  tone(block.buffer,512)
  assert.deepEqual(block,all.slice(512,1024))
})
test('zero observed results at startup; Android services not applicable', () => {
  const p=initial()
  assert.equal(p.platform,'HARMONYOS_NATIVE')
  assert.equal(p.capabilities.length,14)
  assert.equal(new Set(p.capabilities.map(x=>x.capability)).size,14)
  assert.ok(!p.capabilities.some(x=>x.result==='OBSERVED'))
  assert.deepEqual(p.capabilities.filter(x=>x.result==='NOT_APPLICABLE').map(x=>x.capability),['ADB_ENTRY','SHIZUKU_BINDER','SHIZUKU_GRANT'])
})
test('an explicit operator selection is required for the preview', () => {
  for (const env of ['','VEHICLE','HOST',undefined,'phone']) assert.throws(()=>preview(new Findings(),env))
  assert.equal(initial().environment,'EMULATOR')
})
test('local observations never advance car transport or hardware encoder', () => {
  const f = new Findings()
  for (const key of Object.keys(f)) f[key] = Outcome.Public
  const p = JSON.parse(preview(f,'EMULATOR'))
  assert.deepEqual(p.benchEvents,['BENCH_UI_FIRST_DRAW','BENCH_APP_TOUCH'])
  assert.equal(p.carStages.length,8)
  assert.ok(p.carStages.every(s=>s.result==='UNTESTED'&&s.reason==='NO_AUTHORIZED_ROUTE'))
  for (const key of ['RFCOMM','HARDWARE_ENCODER']) assert.equal(p.capabilities.find(x=>x.capability===key).result,'UNTESTED')
})
test('private fields and unexpected result codes do not propagate', () => {
  const f = new Findings()
  const sensitive = 'token=abc GPS=private MAC=aa:bb:cc:dd:ee:ff'
  f.raw=sensitive
  f.wifi=sensitive
  f.capture=Outcome.Permission
  const text=preview(f,'EMULATOR')
  assert.ok(!text.includes(sensitive))
  assert.equal(JSON.parse(text).capabilities.find(x=>x.capability==='AUDIO_CAPTURE').result,'PERMISSION_REQUIRED')
})
test('baseline phone checks retain local-only sockets; no pairing, audio persistence or automatic upload entry', () => {
  const code = ['NativeProbes.ets','AudioCheck.ets','Codec.ets'].map(x=>read('entry/src/main/ets/probe/'+x)).join('\n')
  assert.doesNotMatch(code,/setBluetoothScanMode|pairDevice|getPairedDevices|getDeviceId|sppAccept|sppConnect|https?:|@ohos.file|@ohos.net.http|constructTCPSocket/)
  assert.equal((code.match(/address: '127\.0\.0\.1'/g)||[]).length,2)
  assert.match(read('entry/src/main/ets/EntryAbility.ets'),/onBackground\(\): void \{\s*sound.cancel\(\)/)
})
