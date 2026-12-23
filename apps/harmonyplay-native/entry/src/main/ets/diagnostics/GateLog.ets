import { preferences } from '@kit.ArkData'
import cryptoFramework from '@ohos.security.cryptoFramework'
import systemDateTime from '@ohos.systemDateTime'
import picker from '@ohos.file.picker'
import fs from '@ohos.file.fs'
import { common } from '@kit.AbilityKit'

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
export async function exportReport(context: common.UIAbilityContext, data: string): Promise<string> {
  try {
    const destination = new picker.DocumentViewPicker(context)
    const options = new picker.DocumentSaveOptions()
    options.newFileNames = ['HarmonyPlay-events.txt']
    const uris = await destination.save(options)
    if (uris.length !== 1) return '未保存'
    const file = await fs.open(uris[0], fs.OpenMode.WRITE_ONLY | fs.OpenMode.TRUNC)
    try {
      const count = await fs.write(file.fd, data)
      if (count !== data.length) return '写入未完成，请重新保存'
    } finally { await fs.close(file) }
    return '已保存到所选位置'
  } catch { return '未保存。' }
}
class GateLog {
  private store?: preferences.Preferences
  private start: number = 0
  private id: string = 'startup'
  private gen: number = 0
  private rows: string[] = []
  private dirty: boolean = false
  init(ctx: common.UIAbilityContext): void {
    try {
      this.store = preferences.getPreferencesSync(ctx, {name:'hp_journal_v1'})
      const last = String(this.store.getSync('timeline',''))
      this.rows = last.split('\n').filter((s:string) =>
        /^(startup|[0-9a-f]{16}) \d+ \d+ NATIVE_RUNTIME [A-Z0-9_]{1,48} -?\d+$/.test(s)).slice(-128)
      this.start = mono()
      if (this.store.getSync('active',false) === true) this.note('INTERRUPTED_ATTEMPT')
      this.store.putSync('active',false)
      this.note('FOREGROUND_INIT')
    } catch { this.dirty = true }
  }
  begin(generation: number): string {
    this.id = randomId(8)
    this.start = mono()
    this.gen = generation
    try { this.store?.putSync('active',true) } catch { this.dirty=true }
    this.note('BUILD_304')
    this.note('PERMISSION_CHECK')
    return this.id
  }
  finish(): void {
    try { this.store?.putSync('active',false) } catch { this.dirty=true }
    this.note('CLEANUP')
    this.id='startup'
    this.gen=0
    try { this.start=mono() } catch { this.dirty=true }
  }
  note(code:string, error:number=0):void {
    if (!/^[A-Z0-9_]{1,48}$/.test(code) || !Number.isSafeInteger(error)) return
    let elapsed=0
    try { elapsed=mono()-this.start } catch { this.dirty=true; return }
    this.rows.push(this.id+' '+this.gen+' '+elapsed+' NATIVE_RUNTIME '+code+' '+error)
    // Keep the initial call sequence as well as the tail of a noisy attempt.
    if (this.rows.length>128) {
      if (this.gen>0 && this.rows[0].startsWith(this.id+' ')) this.rows.splice(32,1)
      else this.rows.shift()
    }
    try {
      this.store?.putSync('timeline',this.rows.join('\n'))
      this.store?.flush().catch(() => { this.dirty=true })
    } catch { this.dirty=true }
  }
  report(): string {
    return 'HarmonyPlay 0.3.4 / 304\nattempt generation elapsed_ms source event error_or_value\n' +
      (this.dirty ? 'PERSISTENCE_ERROR\n' : '') + this.rows.join('\n') + '\n'
  }
}
export const journal = new GateLog()
