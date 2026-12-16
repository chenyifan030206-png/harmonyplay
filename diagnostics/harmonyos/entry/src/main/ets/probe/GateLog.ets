import cryptoFramework from '@ohos.security.cryptoFramework'
import systemDateTime from '@ohos.systemDateTime'
import picker from '@ohos.file.picker'
import fs from '@ohos.file.fs'
import { common } from '@kit.AbilityKit'

// P4 replaces the marker with the checked-out source commit before DevEco assembly.
export const sourceCommit: string = 'UNKNOWN'
export const buildName: string = '0.2.8'
export function mono(): number {
  return Math.floor(systemDateTime.getUptime(systemDateTime.TimeType.STARTUP))
}
function hex(bytes: Uint8Array): string {
  let out = ''
  for (let i = 0; i < bytes.length; i++) out += bytes[i].toString(16).padStart(2, '0')
  return out
}
function randomId(bytes: number): string {
  const random = cryptoFramework.createRandom().generateRandomSync(bytes).data
  if (random.length !== bytes) throw new Error('RANDOM_UNAVAILABLE')
  return hex(random)
}
function digest(text: string): string {
  const buf = new Uint8Array(text.length)
  for (let i = 0; i < text.length; i++) buf[i] = text.charCodeAt(i)
  const hash = cryptoFramework.createMd('SHA256')
  hash.updateSync({ data: buf })
  const result = hash.digestSync().data
  if (result.length !== 32) throw new Error('HASH_UNAVAILABLE')
  return hex(result)
}
export class Proof {
  request: string
  expected: string
  constructor(code: string) {
    if (code.length !== 8 || !/^[0-9]{8}$/.test(code)) throw new Error('INVALID_CODE')
    const n = randomId(16)
    this.request = 'HP028 ' + n + ' ' + digest('HP028|' + n + '|' + code) + '\n'
    this.expected = 'HP028-ACK ' + n + ' ' + digest('HP028-ACK|' + n + '|' + code) + '\n'
  }
}

class GateEvent {
  schema: number = 3
  build: string = buildName
  commit: string = sourceCommit
  platform: string = 'NATIVE'
  source: string
  runId: string
  leaseAlias: string
  generation: number
  elapsedMs: number
  stage: string
  result: string
  code: string
  detailCategory: string
  evidenceKind: string
  constructor(run: GateRun, stage: string, result: string, code: string, detail: string, kind: string) {
    this.source = run.source
    this.runId = run.id
    this.leaseAlias = run.alias
    this.generation = run.generation
    this.elapsedMs = Math.max(0, mono() - run.began)
    this.stage = stage
    this.result = result
    this.code = code
    this.detailCategory = detail
    this.evidenceKind = kind
  }
}
class Summary {
  schema: number = 3
  events: GateEvent[] = []
}
const report: Summary = new Summary()
let phone: boolean = false
let generation: number = 0

export function declarePhone(confirmed: boolean): void { phone = confirmed }

export class GateRun {
  readonly began: number = mono()
  readonly id: string = randomId(8)
  readonly alias: string = randomId(8)
  readonly generation: number = ++generation
  readonly source: string
  constructor(parked: boolean) {
    this.source = !phone ? 'HOST' : parked ? 'CAR_PHONE' : 'BENCH_PHONE'
  }
  add(stage: string, result: string, code: string, detail: string = 'NETWORK', kind: string = 'PUBLIC_API'): void {
    // Callers supply only closed local constants, never SDK error messages or device identifiers.
    for (const field of [stage, result, code, detail, kind]) {
      if (!/^[A-Z][A-Z0-9_]{0,63}$/.test(field)) throw new Error('NON_TOKEN')
    }
    if (report.events.length >= 224) report.events.shift()
    report.events.push(new GateEvent(this, stage, result, code, detail, kind))
  }
}

export function recordMedia(result: string, code: string, run?: GateRun): void {
  if (!['PLAYBACK_PROGRESS','MEDIA_NOT_STARTED','API_UNSUPPORTED','PERMISSION_DENIED','USER_CANCELLED'].includes(code)) return
  try { (run ?? new GateRun(false)).add('NATIVE_LOCAL_PLAYBACK', result, code, 'MEDIA', 'AVPLAYER') } catch {}
}
export function recordCapability(stage: string, result: string, code: string): void {
  try { new GateRun(false).add(stage, result, code, 'PERMISSION', 'PUBLIC_API') } catch {}
}
export function recordProviderBoundary(): void {
  if (report.events.some((e: GateEvent) => e.stage === 'NATIVE_CARPLAY_PROVIDER')) return
  try {
    new GateRun(false).add('NATIVE_CARPLAY_PROVIDER', 'UNSUPPORTED', 'NO_AUTHORIZED_PROVIDER',
      'INTEGRATION', 'BUILD_CONFIGURATION')
  } catch {}
}
export function summaryJson(): string { return JSON.stringify(report) }
export function timelineJsonl(): string {
  return report.events.map((e: GateEvent) => JSON.stringify(e)).join('\n') + '\n'
}
export function clearEvents(): void { report.events = [] }

export async function exportReport(context: common.UIAbilityContext, data: string, timeline: boolean): Promise<string> {
  try {
    const destination = new picker.DocumentViewPicker(context)
    const options = new picker.DocumentSaveOptions()
    options.newFileNames = [timeline ? 'timeline.jsonl' : 'summary.json']
    const uris = await destination.save(options)
    if (uris.length !== 1) return '未保存'
    const file = await fs.open(uris[0], fs.OpenMode.WRITE_ONLY | fs.OpenMode.TRUNC)
    try {
      const count = await fs.write(file.fd, data)
      if (count !== data.length) return '写入未完成，请重新保存'
    } finally { await fs.close(file) }
    return '已保存到所选位置'
  } catch { return '未保存。可长按复制上方脱敏内容。' }
}
