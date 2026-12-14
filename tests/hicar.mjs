import test from 'node:test'
import assert from 'node:assert/strict'
import { hiCarError, hiCarMessage, hiCarState } from '../entry/src/main/ets/connection/HiCar.ts'

test('reports only a running HiCar service as connected', () => {
  assert.equal(hiCarState(1,0),'CONNECTED')
  assert.equal(hiCarState(0,0),'IDLE')
  for(const type of [1,2,-1]) assert.equal(hiCarState(1,type),'UNKNOWN')
  for(const state of [2,-1,NaN]) assert.equal(hiCarState(state,0),'UNKNOWN')
})

test('distinguishes denied, unsupported and unknown without assuming disconnected', () => {
  assert.equal(hiCarError(201),'PERMISSION_DENIED')
  assert.equal(hiCarError(801),'UNAVAILABLE')
  for(const code of [0,401,503]) assert.equal(hiCarError(code),'UNKNOWN')
})

test('connected language does not claim CarPlay, and idle is not a device rejection', () => {
  assert.match(hiCarMessage('CONNECTED'),/不代表 CarPlay 已连接/)
  assert.match(hiCarMessage('IDLE'),/当前未连接/)
  assert.match(hiCarMessage('PERMISSION_DENIED'),/系统/)
})
