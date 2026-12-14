// Only closed categories are serialised. UI text, ABI, counters and coordinates stay local.
export enum Outcome {
  Untested, Public, Authorized, Unavailable, Permission, NoPeer, NotApplicable
}
export class Findings {
  radioState: string = 'UNKNOWN'
  discoveryState: string = 'UNKNOWN'
  wifiState: string = 'UNKNOWN'
  outputRoute: string = 'UNKNOWN'
  radio: Outcome = Outcome.Untested
  discoverability: Outcome = Outcome.Untested
  wifi: Outcome = Outcome.Untested
  loopback: Outcome = Outcome.Untested
  display: Outcome = Outcome.Untested
  touch: Outcome = Outcome.Untested
  capture: Outcome = Outcome.Untested
  playback: Outcome = Outcome.Untested
  lifecycle: Outcome = Outcome.Untested
  // A hardware capability query is NOT evidence of actual encoding.
}
class Observation {
  capability: string
  result: string = 'UNTESTED'
  reason: string = 'NO_TEST'
  constructor(key: string, outcome: Outcome) {
    this.capability = key
    switch (outcome) {
      case Outcome.Public:
        this.result = 'OBSERVED'
        this.reason = 'EXECUTED_PUBLIC_API'
        break
      case Outcome.Authorized:
        this.result = 'OBSERVED'
        this.reason = 'EXECUTED_USER_AUTHORIZED_API'
        break
      case Outcome.Unavailable:
        this.result = 'UNAVAILABLE'
        this.reason = 'API_UNAVAILABLE'
        break
      case Outcome.Permission:
        this.result = 'PERMISSION_REQUIRED'
        this.reason = 'USER_PERMISSION_NOT_GRANTED'
        break
      case Outcome.NoPeer:
        this.reason = 'NO_APPROVED_PEER'
        break
      case Outcome.NotApplicable:
        this.result = 'NOT_APPLICABLE'
        this.reason = 'PLATFORM_NOT_APPLICABLE'
        break
      default:
        break
    }
  }
}
class Stage {
  stage: string
  result: string = 'UNTESTED'
  reason: string = 'NO_AUTHORIZED_ROUTE'
  constructor(key: string) { this.stage = key }
}
class Report {
  schema: number = 1
  app: string = 'HARMONYPLAY_0_2'
  platform: string = 'HARMONYOS_NATIVE'
  environment: string
  capabilities: Observation[]
  carStages: Stage[] = [
    new Stage('BT_DISCOVERABLE'), new Stage('BT_SOCKET_READY'), new Stage('IAP2_CONNECTED'),
    new Stage('WIFI_CONNECTED'), new Stage('AIRPLAY_SESSION_READY'), new Stage('VIDEO_ENCODER_READY'),
    new Stage('FIRST_FRAME_SENT'), new Stage('TOUCH_EVENT_RECEIVED')
  ]
  benchEvents: string[] = []
  constructor(values: Findings, environment: string) {
    if (environment !== 'PHONE' && environment !== 'EMULATOR') throw new Error('SELECT_ENVIRONMENT')
    this.environment = environment
    this.capabilities = [
      new Observation('BT_RADIO', values.radio),
      new Observation('BT_DISCOVERABLE', values.discoverability),
      new Observation('RFCOMM', Outcome.NoPeer),
      new Observation('WIFI_STATE', values.wifi),
      new Observation('APP_SOCKET', values.loopback),
      new Observation('HARDWARE_ENCODER', Outcome.Untested),
      new Observation('APP_DISPLAY', values.display),
      new Observation('APP_TOUCH', values.touch),
      new Observation('AUDIO_CAPTURE', values.capture),
      new Observation('AUDIO_PLAYBACK', values.playback),
      new Observation('LIFECYCLE', values.lifecycle),
      new Observation('ADB_ENTRY', Outcome.NotApplicable),
      new Observation('SHIZUKU_BINDER', Outcome.NotApplicable),
      new Observation('SHIZUKU_GRANT', Outcome.NotApplicable)
    ]
    if (values.display === Outcome.Public) this.benchEvents.push('BENCH_UI_FIRST_DRAW')
    if (values.touch === Outcome.Public) this.benchEvents.push('BENCH_APP_TOUCH')
  }
}

export function preview(values: Findings, environment: string): string {
  return JSON.stringify(new Report(values, environment), null, 2)
}

// ScanMode numeric values per @ohos.bluetooth.connection. Unknown future modes are not a success.
export function visible(mode: number): string {
  switch (mode) {
    case 0: case 1: return '当前不可发现'
    case 2: case 4: return '常规可发现'
    case 3: case 5: return '有限可发现'
    default: return '模式未知'
  }
}
export function isLocalEcho(data: ArrayBuffer, from: string, port: number, expected: number): boolean {
  if (from !== '127.0.0.1' || !Number.isInteger(expected) || expected <= 0 || expected > 65535 ||
      port !== expected || data.byteLength !== 4) return false
  const b = new Uint8Array(data)
  return b[0] === 72 && b[1] === 80 && b[2] === 2 && b[3] === 0
}
export function tone(buffer: ArrayBuffer, index: number): number {
  const samples = new Int16Array(buffer)
  const duration = 14400 // 300 ms at 48 kHz, with short fade-in/out
  for (let i = 0; i < samples.length; i++) {
    const n = i + index
    const envelope = Math.max(0, Math.min(1, n / 480, (duration - n) / 480))
    samples[i] = Math.round(900 * envelope * Math.sin(2 * Math.PI * 440 * n / 48000))
  }
  return index + samples.length
}

// Independent local-only field record. User observations never feed the capability / vehicle gate.
function category(value: string, choices: string[]): string {
  return choices.includes(value) ? value : 'UNKNOWN'
}
export function discoveryCode(mode: number): string {
  switch (mode) {
    case 0: case 1: return 'NOT_VISIBLE'
    case 2: case 4: return 'GENERAL'
    case 3: case 5: return 'LIMITED'
    default: return 'UNKNOWN'
  }
}
class Snapshot {
  phase: string
  radio: string
  discovery: string
  wifiBearer: string
  localUdp: string
  constructor(index: number, f: Findings) {
    this.phase = ['BEFORE', 'ADDING_DEVICE', 'AFTER'][index]
    this.radio = f.radio === Outcome.Permission ? 'DENIED' :
      f.radio === Outcome.Unavailable ? 'UNAVAILABLE' :
      f.radio === Outcome.Authorized ? category(f.radioState, ['OFF', 'BLE_ONLY', 'CLASSIC_ON', 'TRANSITION']) : 'UNKNOWN'
    this.discovery = this.radio === 'CLASSIC_ON' && f.discoverability === Outcome.Authorized ?
      category(f.discoveryState, ['NOT_VISIBLE', 'GENERAL', 'LIMITED']) : 'UNKNOWN'
    this.wifiBearer = f.wifi === Outcome.Public ? category(f.wifiState, ['SEEN', 'NOT_SEEN']) :
      f.wifi === Outcome.Unavailable ? 'UNAVAILABLE' : 'UNKNOWN'
    this.localUdp = f.loopback === Outcome.Public ? 'ECHO_MATCH' :
      f.loopback === Outcome.Unavailable ? 'UNAVAILABLE' : 'NOT_VERIFIED'
  }
}
class ParkedReport {
  schema: string = 'hp.parked.1'
  environmentDeclared: string
  parkedDeclared: boolean = true
  phoneSamples: Snapshot[] = []
  manualHeadUnit: string
  testToneOutput: string
  manuallyHeardInCar: string
  carPlaySession: string = 'UNTESTED'
  constructor(environment: string, samples: Findings[], screen: string, sound: Findings, heard: string) {
    if (environment !== 'PHONE' && environment !== 'EMULATOR') throw new Error('SELECT_ENVIRONMENT')
    if (samples.length < 1 || samples.length > 3) throw new Error('NO_PARKED_SAMPLE')
    this.environmentDeclared = environment
    for (let i = 0; i < samples.length; i++) this.phoneSamples.push(new Snapshot(i, samples[i]))
    this.manualHeadUnit = samples.length === 3 ?
      category(screen, ['NOT_LISTED', 'LISTED', 'PAIRING_PROMPT', 'MEDIA_CONNECTED', 'FAILED']) : 'UNKNOWN'
    this.testToneOutput = samples.length === 3 && sound.playback === Outcome.Public ?
      category(sound.outputRoute, ['A2DP', 'OTHER', 'MULTIPLE']) : 'UNTESTED'
    this.manuallyHeardInCar = this.testToneOutput === 'UNTESTED' ? 'UNKNOWN' : category(heard, ['YES', 'NO'])
  }
}
export function parkedPreview(environment: string, samples: Findings[], screen: string, sound: Findings,
  heard: string): string {
  return JSON.stringify(new ParkedReport(environment, samples, screen, sound, heard), null, 2)
}
