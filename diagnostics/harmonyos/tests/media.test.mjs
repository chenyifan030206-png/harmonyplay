// HOST: exercise the real listener/lifetime code with local API doubles; no
// format, speaker, OS picker, permission or vehicle capability is tested here.
import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { stripTypeScriptTypes } from 'node:module'
import { test } from 'node:test'
import { runInNewContext } from 'node:vm'

const body = readFileSync(new URL('../entry/src/main/ets/probe/LocalMedia.ets', import.meta.url), 'utf8')
  .replace(/^import .*$/gm, '').replace(/^export /gm, '')
const js = stripTypeScriptTypes(body, { mode: 'transform' }) + '\nlocalMedia'
const tick = () => new Promise(resolve => setImmediate(resolve))
const selected = 'file://docs/PRIVATE_TRACK.mp3'

function setup(override = {}) {
  const events = [], calls = [], views = [], listeners = {}
  const emit = state => { player.state = state; listeners.stateChange(state) }
  const player = {
    state: 'idle', on: (event, handler) => { listeners[event] = handler },
    set fdSrc(src) { calls.push('fd:' + src.fd); emit('initialized') },
    async prepare() { calls.push('prepare'); emit('prepared') },
    async play() { calls.push('play'); emit('playing') },
    async pause() { calls.push('pause'); emit('paused') },
    async stop() { calls.push('stop'); emit('stopped') },
    async release() { calls.push('release'); emit('released') }
  }
  const fileIo = {
    OpenMode: { READ_ONLY: 0 },
    async open(uri, mode) {
      assert.equal(uri, selected)
      assert.equal(mode, 0)
      calls.push('open')
      return { fd: 7 }
    },
    async close(file) { calls.push('close:' + file.fd) }
  }
  const env = {
    fileIo,
    canIUse: () => true,
    setTimeout, clearTimeout,
    media: { createAVPlayer: async () => player },
    picker: {
      AudioSelectOptions: class {},
      AudioViewPicker: class { async select(options) {
        assert.equal(options.maxSelectNumber, 1)
        return [selected]
      } }
    },
    GateRun: class {},
    recordMedia: (result, code) => events.push([result, code]),
    ...override
  }
  const audio = runInNewContext(js, env)
  audio.attach((phase, message) => views.push([phase, message]))
  audio.foreground()
  return { audio, events, calls, listeners, player, views, env }
}

test('picker cannot autoplay or claim success; AVPlayer progress is local only; release precedes close', async () => {
  const { audio, events, calls, listeners, views } = setup()
  const pending = audio.choose({})
  audio.background()
  await pending
  await audio.toggle()
  assert.deepEqual(calls, [])
  audio.foreground()
  await audio.toggle()
  assert.deepEqual(calls, ['open', 'fd:7', 'prepare', 'play'])
  listeners.timeUpdate(0)
  listeners.timeUpdate(NaN)
  assert.deepEqual(events, [])
  listeners.timeUpdate(100)
  await audio.toggle()
  await audio.toggle()
  listeners.timeUpdate(200)
  audio.stop()
  audio.stop()
  await tick()
  listeners.timeUpdate(500)
  listeners.stateChange('prepared')
  listeners.error({message: selected})
  assert.deepEqual(calls.slice(4), ['pause', 'play', 'stop', 'release', 'close:7'])
  assert.equal(views.at(-1)[0], 'IDLE')
  assert.deepEqual(events, [['PASS','PLAYBACK_PROGRESS']])
  assert.doesNotMatch(JSON.stringify([events, views]), /PRIVATE_TRACK|file:\/\//)
})

test('background during open closes the late descriptor and never creates a player', async () => {
  const {audio, env, events, calls} = setup()
  let done
  env.fileIo.open = () => new Promise(resolve => { done = resolve })
  await audio.choose({})
  const pending = audio.toggle()
  audio.background()
  audio.foreground()
  done({fd: 12})
  await pending
  assert.deepEqual(calls, ['close:12'])
  assert.deepEqual(events, [['NOT_RUN', 'USER_CANCELLED']])
})

test('denial, protected audio and cancellation do not generate playback evidence or expose source', async () => {
  const {audio, env, events, calls, views, listeners} = setup()
  await audio.choose({})
  await audio.toggle()
  listeners.mediaKeySystemInfoUpdate([{}])
  listeners.timeUpdate(20)
  await tick()
  env.fileIo.open = async () => { throw {code: 13900012, message: selected} }
  await audio.choose({})
  await audio.toggle()
  env.picker.AudioViewPicker = class { async select() { return [] } }
  await audio.choose({})
  assert.deepEqual(events, [['FAIL', 'MEDIA_NOT_STARTED'], ['FAIL', 'PERMISSION_DENIED'], ['NOT_RUN', 'USER_CANCELLED']])
  assert.deepEqual(calls.slice(-3), ['stop','release','close:7'])
  assert.doesNotMatch(JSON.stringify([events, views]), /PRIVATE_TRACK|file:\/\//)
})

test('missing player and an unresponsive source fail closed, leaving selection available', async () => {
  const timers = new Map()
  const {audio, env, events, calls, views} = setup({
    canIUse: () => false,
    setTimeout: fn => { timers.set(1, fn); return 1 },
    clearTimeout: id => timers.delete(id)
  })
  await audio.choose({})
  assert.deepEqual(calls, [])
  env.canIUse = () => true
  await audio.choose({})
  await audio.toggle()
  timers.get(1)()
  await tick()
  assert.deepEqual(events, [['UNSUPPORTED','API_UNSUPPORTED'], ['FAIL','MEDIA_NOT_STARTED']])
  assert.equal(views.at(-1)[0], 'IDLE')
  assert.equal(timers.size, 0)
  assert.deepEqual(calls.slice(-3), ['stop','release','close:7'])
})
