// Additive experiment. No system-wide permission changes or vehicle access.
export type Platform = 'ANDROID_SHIZUKU' | 'ANDROID_PUBLIC' | 'HARMONYOS_NATIVE'
export type Environment = 'HOST' | 'EMULATOR' | 'PHONE' | 'VEHICLE'
export type Capability = 'BT_RADIO' | 'BT_DISCOVERABLE' | 'RFCOMM' | 'WIFI_STATE' |
  'APP_SOCKET' | 'HARDWARE_ENCODER' | 'APP_DISPLAY' | 'APP_TOUCH' |
  'AUDIO_CAPTURE' | 'AUDIO_PLAYBACK' | 'LIFECYCLE' | 'ADB_ENTRY' | 'SHIZUKU_BINDER' | 'SHIZUKU_GRANT'
export type Result = 'OBSERVED' | 'UNAVAILABLE' | 'UNTESTED' | 'NOT_APPLICABLE' | 'PERMISSION_REQUIRED'
export type Reason = 'EXECUTED_PUBLIC_API' | 'EXECUTED_USER_AUTHORIZED_API' | 'PLATFORM_NOT_APPLICABLE' |
  'NO_AUTHORIZED_ROUTE' | 'NO_APPROVED_PEER' | 'NO_TEST' | 'USER_PERMISSION_NOT_GRANTED' | 'API_UNAVAILABLE'
export const ALL: ReadonlyArray<Capability> = [
  'BT_RADIO','BT_DISCOVERABLE','RFCOMM','WIFI_STATE','APP_SOCKET','HARDWARE_ENCODER','APP_DISPLAY',
  'APP_TOUCH','AUDIO_CAPTURE','AUDIO_PLAYBACK','LIFECYCLE','ADB_ENTRY','SHIZUKU_BINDER','SHIZUKU_GRANT'
]
export const CAR_STAGES = [
  'BT_DISCOVERABLE','BT_SOCKET_READY','IAP2_CONNECTED','WIFI_CONNECTED','AIRPLAY_SESSION_READY',
  'VIDEO_ENCODER_READY','FIRST_FRAME_SENT','TOUCH_EVENT_RECEIVED'
] as const
export type CarStage = typeof CAR_STAGES[number]
export type BenchEvent = 'BENCH_UI_FIRST_DRAW' | 'BENCH_APP_TOUCH' | 'BENCH_BUTTON_TOGGLED' |
  'BENCH_TCP_LOOPBACK_CONNECTED' | 'BENCH_SOFTWARE_ENCODED' | 'BENCH_SOFTWARE_DECODED'

export interface Observation { capability: Capability; result: Result; reason: Reason }
export interface StageResult { stage: CarStage; result: 'UNTESTED'; reason: 'NO_AUTHORIZED_ROUTE' }
export interface BluetoothProvider { radio(): Promise<Observation>; discoverability(): Promise<Observation>; rfcomm(): Promise<Observation> }
export interface NetworkProvider { wifi(): Promise<Observation>; socket(): Promise<Observation> }
export interface DisplayProvider { appDisplay(): Promise<Observation>; hardwareEncoder(): Promise<Observation> }
export interface InputProvider { appTouch(): Promise<Observation> }
export interface AudioProvider { capture(): Promise<Observation>; playback(): Promise<Observation> }
export interface RuntimeProvider { lifecycle(): Promise<Observation>; debugging(): Promise<Observation>; binder(): Promise<Observation>; grant(): Promise<Observation> }
export interface ProviderSet {
  bluetooth: BluetoothProvider
  network: NetworkProvider
  display: DisplayProvider
  input: InputProvider
  audio: AudioProvider
  runtime: RuntimeProvider
}
export interface CapabilityReport {
  schema: 1
  app: 'HARMONYPLAY_0_2'
  platform: Platform
  environment: Environment
  capabilities: Observation[]
  carStages: StageResult[]
  benchEvents: BenchEvent[]
}
export async function collect(platform: Platform, environment: Environment, p: ProviderSet, deadlineMs: number = 2500): Promise<CapabilityReport> {
  if (!Number.isInteger(deadlineMs) || deadlineMs < 1 || deadlineMs > 10000) throw Error('INVALID_DEADLINE')
  const settle = async (key: Capability, probe: () => Promise<Observation>): Promise<Observation> => {
    const untested: Observation = { capability: key, result: 'UNTESTED', reason: 'NO_TEST' }
    let timer: ReturnType<typeof setTimeout> | undefined
    try {
      const limit = new Promise<Observation>(resolve => { timer = setTimeout(() => resolve(untested), deadlineMs) })
      const observed = await Promise.race([probe(), limit])
      return observed.capability === key ? observed : untested
    } catch {
      return untested
    } finally {
      if (timer !== undefined) clearTimeout(timer)
    }
  }
  const probes: Array<Promise<Observation>> = [
    settle('BT_RADIO', () => p.bluetooth.radio()),
    settle('BT_DISCOVERABLE', () => p.bluetooth.discoverability()),
    settle('RFCOMM', () => p.bluetooth.rfcomm()),
    settle('WIFI_STATE', () => p.network.wifi()),
    settle('APP_SOCKET', () => p.network.socket()),
    settle('HARDWARE_ENCODER', () => p.display.hardwareEncoder()),
    settle('APP_DISPLAY', () => p.display.appDisplay()),
    settle('APP_TOUCH', () => p.input.appTouch()),
    settle('AUDIO_CAPTURE', () => p.audio.capture()),
    settle('AUDIO_PLAYBACK', () => p.audio.playback()),
    settle('LIFECYCLE', () => p.runtime.lifecycle()),
    settle('ADB_ENTRY', () => p.runtime.debugging()),
    settle('SHIZUKU_BINDER', () => p.runtime.binder()),
    settle('SHIZUKU_GRANT', () => p.runtime.grant())
  ]
  const capabilities = await Promise.all(probes)
  return { schema: 1, app: 'HARMONYPLAY_0_2', platform, environment, capabilities,
    carStages: CAR_STAGES.map((stage): StageResult => ({ stage, result: 'UNTESTED', reason: 'NO_AUTHORIZED_ROUTE' })),
    benchEvents: [] }
}
