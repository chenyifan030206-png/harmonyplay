// Import explicit, local user-provided diagnostic summaries. Unknown input never makes a success.
import { ALL, CAR_STAGES } from './CapabilityBridge.ts'
import type { Capability, CapabilityReport, Observation, Platform, StageResult } from './CapabilityBridge.ts'
import { sanitize } from './ReportGate.ts'

const PAIRS: Array<[Capability,string,string[]]> = [
  ['BT_RADIO','classic_bt',['YES']], ['BT_DISCOVERABLE','discoverable',['YES']],
  ['WIFI_STATE','default_wifi',['YES']], ['APP_SOCKET','tcp_loopback',['PASS']],
  ['HARDWARE_ENCODER','avc_output',['HW']], ['APP_DISPLAY','own_canvas',['PASS']],
  ['APP_TOUCH','own_touch',['PASS']], ['AUDIO_CAPTURE','mic',['HAS_SAMPLES']],
  ['AUDIO_PLAYBACK','playback',['PASS']], ['LIFECYCLE','lifecycle',['RETURNED']],
  ['SHIZUKU_BINDER','binder',['REACHABLE']], ['SHIZUKU_GRANT','self_grant',['GRANTED']]
]
export function importProbe(text: string, location: 'EMULATOR'|'PHONE'): CapabilityReport {
  if (text.length > 32768 || !['EMULATOR','PHONE'].includes(location)) throw Error('BAD_IMPORT')
  const raw = JSON.parse(text)
  if (typeof raw !== 'object' || raw===null || Array.isArray(raw)) throw Error('BAD_IMPORT')
  if (raw.schema===1 && raw.platform==='HARMONYOS_NATIVE') {
    if(raw.environment!==location) throw Error('ENVIRONMENT_MISMATCH')
    return sanitize(raw as CapabilityReport)
  }
  if (raw.schema!=='hp.android.probe.1' || raw.scope!=='android_local') throw Error('UNKNOWN_PROBE')
  const binderAlive=raw.binder==='REACHABLE'
  const platform: Platform=binderAlive?'ANDROID_SHIZUKU':'ANDROID_PUBLIC'
  const capabilities=ALL.map((capability): Observation => {
    const entry = PAIRS.find(([key])=>key===capability)
    if(!entry) return {capability,result:'UNTESTED',reason:capability==='RFCOMM'?'NO_APPROVED_PEER':'NO_TEST'}
    const value = raw[entry[1]]
    if(capability==='SHIZUKU_GRANT' && !binderAlive) return {capability,result:'UNTESTED',reason:'NO_TEST'}
    if(typeof value==='string' && entry[2].includes(value))
      return {capability,result:'OBSERVED',reason:capability==='SHIZUKU_GRANT'?'EXECUTED_USER_AUTHORIZED_API':'EXECUTED_PUBLIC_API'}
    if(value==='DENIED'||value==='NEEDED'||value==='NOT_GRANTED')
      return {capability,result:'PERMISSION_REQUIRED',reason:'USER_PERMISSION_NOT_GRANTED'}
    if(value==='UNAVAILABLE') return {capability,result:'UNAVAILABLE',reason:'API_UNAVAILABLE'}
    return {capability,result:'UNTESTED',reason:'NO_TEST'}
  })
  return sanitize({schema:1,app:'HARMONYPLAY_0_2',platform,environment:location,capabilities,
    carStages:CAR_STAGES.map((stage): StageResult=>({stage,result:'UNTESTED',reason:'NO_AUTHORIZED_ROUTE'})),
    benchEvents:[]})
}
