// Closed schema: personal data is never copied; there is no free-form field or raw blob.
import { ALL, CAR_STAGES } from './CapabilityBridge.ts'
import type { CapabilityReport, BenchEvent, Observation, Platform, Environment, Result, Reason, StageResult } from './CapabilityBridge.ts'

const PLATFORMS: Platform[] = ['ANDROID_SHIZUKU','ANDROID_PUBLIC','HARMONYOS_NATIVE']
const ENVS: Environment[] = ['HOST','EMULATOR','PHONE','VEHICLE']
const BENCH: BenchEvent[] = ['BENCH_UI_FIRST_DRAW','BENCH_APP_TOUCH','BENCH_BUTTON_TOGGLED',
  'BENCH_TCP_LOOPBACK_CONNECTED','BENCH_SOFTWARE_ENCODED','BENCH_SOFTWARE_DECODED']
const REASONS: Record<Result, Reason[]> = {
  OBSERVED: ['EXECUTED_PUBLIC_API','EXECUTED_USER_AUTHORIZED_API'],
  UNAVAILABLE: ['API_UNAVAILABLE','NO_AUTHORIZED_ROUTE'],
  UNTESTED: ['NO_TEST','NO_APPROVED_PEER','NO_AUTHORIZED_ROUTE'],
  NOT_APPLICABLE: ['PLATFORM_NOT_APPLICABLE'],
  PERMISSION_REQUIRED: ['USER_PERMISSION_NOT_GRANTED']
}
export interface Preview { readonly text: string; readonly destination: 'https://github.com/chenyifan030206-png/harmonyplay/issues' }
export const DESTINATION = 'https://github.com/chenyifan030206-png/harmonyplay/issues'
function one<T extends string>(value: T, choices: ReadonlyArray<T>): T {
  if (!choices.includes(value)) throw Error('INVALID_ENUM')
  return value
}
export function sanitize(input: CapabilityReport): CapabilityReport {
  if (input.schema !== 1 || input.app !== 'HARMONYPLAY_0_2') throw Error('INVALID_SCHEMA')
  const platform = one(input.platform, PLATFORMS)
  const environment = one(input.environment, ENVS)
  if (environment === 'VEHICLE') throw Error('VEHICLE_REPORT_NOT_SUPPORTED_BY_BENCH')
  if (input.capabilities.length !== ALL.length || input.carStages.length !== CAR_STAGES.length) throw Error('INCOMPLETE')
  const capabilities: Observation[] = ALL.map((key): Observation => {
    const matches = input.capabilities.filter((entry): boolean => entry.capability === key)
    if (matches.length !== 1) throw Error('DUPLICATE_OR_MISSING')
    const e = matches[0]
    const reasons = Object.hasOwn(REASONS, e.result) ? REASONS[e.result] : undefined
    if (!reasons) throw Error('INVALID_RESULT')
    if (platform === 'HARMONYOS_NATIVE' && ['ADB_ENTRY','SHIZUKU_BINDER','SHIZUKU_GRANT'].includes(key) &&
      e.result === 'OBSERVED') throw Error('ANDROID_CAPABILITY_INVALID_ON_NATIVE')
    return { capability: key, result: e.result, reason: one(e.reason, reasons) }
  })
  const carStages: StageResult[] = CAR_STAGES.map((stage, i): StageResult => {
    const s = input.carStages[i]
    if(s.stage !== stage || s.result !== 'UNTESTED' || s.reason !== 'NO_AUTHORIZED_ROUTE') throw Error('FALSE_VEHICLE_STAGE')
    return { stage, result: 'UNTESTED', reason: 'NO_AUTHORIZED_ROUTE' }
  })
  if (input.benchEvents.length > BENCH.length) throw Error('TOO_MANY_EVENTS')
  const benchEvents = input.benchEvents.map((e): BenchEvent => one(e, BENCH))
  if (new Set(benchEvents).size !== benchEvents.length) throw Error('DUPLICATE_EVENT')
  return { schema: 1, app: 'HARMONYPLAY_0_2', platform, environment, capabilities, carStages, benchEvents }
}
export function preview(input: CapabilityReport): Preview {
  const text = JSON.stringify(sanitize(input), null, 2)
  return Object.freeze({text, destination: DESTINATION})
}
export interface IssueReply { number: number; url: string; postedText: string }
export type IssueQueue = (destination: typeof DESTINATION, sanitizedBody: string) => Promise<IssueReply>
export async function forwardConfirmed(input: CapabilityReport, prior: Preview, confirmed: boolean,
  enqueue: IssueQueue): Promise<IssueReply> {
  const current = preview(input)
  if(!confirmed || prior.destination !== current.destination || prior.text !== current.text)
    throw Error('PREVIEW_OR_CONFIRMATION_REQUIRED')
  const reply = await enqueue(current.destination, current.text)
  if (!Number.isSafeInteger(reply.number) || reply.number < 1 ||
    reply.url !== DESTINATION + '/' + reply.number || reply.postedText !== current.text)
    throw Error('RECEIPT_NOT_VERIFIED')
  return { number: reply.number, url: reply.url, postedText: current.text }
}
