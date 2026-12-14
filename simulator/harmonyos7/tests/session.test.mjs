import { test } from 'node:test'
import assert from 'node:assert/strict'
import { idle, start, advance, confirm, disconnect, fit, Stage, Scenario, ScreenPreset, Dimensions, screenSpec } from '../entry/src/main/ets/simulator/Session.ts'
const normal = idle(Scenario.Normal)
const discover = (s=normal) => start(s, 100)
const found = (s=normal) => advance(discover(s), 1000)
test('initial state isolated and offline', () => {
  assert.equal(normal.stage, Stage.Idle); assert.equal(normal.deadline, 0); assert.deepEqual(normal.log, [])
})
test('normal flow requires explicit confirmation', () => {
  let s=discover()
  assert.equal(s.stage,Stage.Discovery)
  assert.strictEqual(confirm(s,300),s)
  assert.strictEqual(advance(s,999),s)
  s=advance(s,1000)
  assert.equal(s.stage,Stage.Confirmation)
  s=confirm(s,1100)
  assert.equal(s.stage,Stage.Projection)
  assert.strictEqual(advance(s,100000),s)
  assert.equal(s.deadline,0)
  assert.equal(s.log.length,3)
})
test('missing receiver fails only at deadline', () => {
  const s=discover(idle(Scenario.NoPeer))
  assert.strictEqual(advance(s,3599),s)
  const f=advance(s,3600)
  assert.equal(f.stage,Stage.Failed)
  assert.match(f.reason,/查找超时/)
})
test('expired confirmation refuses even if callback is delayed', () => {
  let s=found()
  assert.equal(s.deadline,21000)
  assert.equal(confirm(s,20999).stage,Stage.Projection)
  assert.equal(confirm(s,21000).stage,Stage.Failed)
})
test('projection interruption starts counting at confirmation', () => {
  const s=confirm(found(idle(Scenario.Interrupted)),8000)
  assert.strictEqual(advance(s,13499),s)
  assert.equal(advance(s,13500).stage,Stage.Failed)
})
test('cancel, end, and reconnect', () => {
  for (const old of [discover(),found(),confirm(found(),1000)]) {
    const s=disconnect(old)
    assert.equal(s.stage,Stage.Disconnected)
    assert.strictEqual(advance(s,40000),s)
    assert.strictEqual(disconnect(s),s)
    assert.equal(confirm(found(s),1050).stage,Stage.Projection)
  }
})
test('duplicate taps are idempotent and cannot skip stages', () => {
  for(const s of [discover(),found(),confirm(found(),1000)]) assert.strictEqual(start(s,1200),s)
  assert.strictEqual(confirm(normal,1200),normal)
})
test('a new attempt from failed state does not inherit the old deadline', () => {
  const f=advance(discover(idle(Scenario.NoPeer)),3600)
  const s=start(f,10000)
  assert.equal(s.deadline,13500); assert.strictEqual(advance(s,10001),s)
  assert.equal(confirm(found(),1200).stage,Stage.Projection)
})
test('event list is capped and past states are unchanged', () => {
  let s=normal
  for(let i=0;i<20;i++) s=disconnect(start(s,2*i))
  assert.equal(s.log.length,10); assert.equal(normal.log.length,0)
})
for (const [name, preset] of Object.entries({ wide:ScreenPreset.Wide,standard:ScreenPreset.Standard,compact:ScreenPreset.Compact })) {
  test(name+' maintains proportions on folded, unfolded, and landscape viewport samples', () => {
    const content=screenSpec(preset)
    for (const [w,h] of [[244,185],[288,185],[310,185],[420,185],[500,185],[180,110]]) {
      const b=fit(new Dimensions(w,h),content)
      assert.ok(b.width<=w+1e-10 && b.height<=h+1e-10)
      assert.ok(Math.abs(b.width/b.height-content.width/content.height)<1e-10)
      assert.ok(Math.abs(b.width-w)<1e-10 || Math.abs(b.height-h)<1e-10)
    }
  })
}
test('guard rejects invalid, zero, or negative viewport and content', () => {
  for (const [w,h] of [[0,1],[-1,2],[1,0],[NaN,2],[4,Infinity]]) {
    const d=new Dimensions(w,h), ok=new Dimensions(1,1)
    assert.equal(fit(d,ok).width,0); assert.equal(fit(ok,d).height,0)
  }
})
