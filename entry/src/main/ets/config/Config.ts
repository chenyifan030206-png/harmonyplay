export const VERSION = '0.1.1'
export const REPO = 'chenyifan030206-png/harmonyplay'
export const VEHICLE = 'BMW_ID85'
export const COMMIT = /^[a-f0-9]{40}$/
export const DIGEST = /^[a-f0-9]{64}$/
export type Hash = (s: string) => string

export interface Settings {
  sourceCommit?:string
  sourceDigest?:string
  profile_id: string
  invite_ms: number
  retries: number
  step_ms: number
  log_limit: number
}
export const profiles: Settings[] = [
  {profile_id:'default', invite_ms:30000, retries:0, step_ms:10000, log_limit:128},
  {profile_id:'stable', invite_ms:60000, retries:1, step_ms:15000, log_limit:256},
  {profile_id:'low_latency', invite_ms:15000, retries:0, step_ms:5000, log_limit:64},
  {profile_id:'experimental', invite_ms:45000, retries:1, step_ms:10000, log_limit:256}
]
export function check(ok: boolean): void {
  if (!ok) throw new Error('INVALID')
}
function integer(n:number, min:number, max:number): number {
  check(Number.isInteger(n) && n >= min && n <= max)
  return n
}
export function settings(s: Settings): Settings {
  check(typeof s.profile_id === 'string' && /^[a-z_]{1,24}$/.test(s.profile_id))
  const remoteSource=s.sourceCommit!==undefined || s.sourceDigest!==undefined
  check(Object.keys(s).length === (remoteSource?7:5))
  const out:Settings={profile_id:s.profile_id, invite_ms:integer(s.invite_ms,10000,90000),
    retries:integer(s.retries,0,2), step_ms:integer(s.step_ms,3000,20000),
    log_limit:integer(s.log_limit,64,512)}
  if(remoteSource) {
    check(typeof s.sourceCommit==='string' && COMMIT.test(s.sourceCommit) &&
      typeof s.sourceDigest==='string' && DIGEST.test(s.sourceDigest))
    out.sourceCommit=s.sourceCommit
    out.sourceDigest=s.sourceDigest
  }
  return out
}
export function diff(a:Settings,b:Settings):string {
  return ['配置 '+a.profile_id+' → '+b.profile_id,
    '邀请等待 ms  '+a.invite_ms+' → '+b.invite_ms,
    '重试次数  '+a.retries+' → '+b.retries,
    '单步超时 ms  '+a.step_ms+' → '+b.step_ms,
    '日志条数  '+a.log_limit+' → '+b.log_limit].join('\n')
}
export class Presets {
  current:Settings = settings(profiles[0])
  previous:Settings = settings(profiles[0])
  draft:Settings = settings(profiles[0])
  apply(next:Settings):void {
    const valid = settings(next)
    this.previous = this.current
    this.current = valid
    this.draft = settings(valid)
  }
}
interface Experiment {
  schema_version:number
  profile_id:string
  base_profile:string
  description:string
  compatible_app_versions:string[]
  overrides:Record<string,number>
  test_objective:string
}
export function source(sha:string,id:string):string {
  check(COMMIT.test(sha) && /^[a-z_]{1,18}$/.test(id))
  return 'https://api.github.com/repos/'+REPO+'/contents/configs/experiments/'+id+'.json?ref='+sha
}
export function remote(raw:string, url:string, sha:string, id:string, digest:string, hash:Hash):Settings {
  check(url === source(sha,id) && raw.length <= 8192 && DIGEST.test(digest) && hash(raw) === digest)
  const e = JSON.parse(raw) as Experiment
  check(Object.keys(e).length === 7 && e.schema_version === 1 && e.base_profile === VEHICLE && e.profile_id === id)
  check(Array.isArray(e.compatible_app_versions) && e.compatible_app_versions.every((v:string) =>
    typeof v === 'string' && /^\d+\.\d+\.\d+$/.test(v)) && e.compatible_app_versions.includes(VERSION))
  check(typeof e.description === 'string' && typeof e.test_objective === 'string' &&
    e.description.length > 0 && e.test_objective.length > 0)
  const o = e.overrides
  check(typeof o === 'object' && !Array.isArray(o) && Object.keys(o).length > 0)
  const s = settings(profiles[0])
  s.profile_id = 'test_'+id
  s.sourceCommit=sha
  s.sourceDigest=digest
  for (const key of Object.keys(o)) {
    switch (key) {
      case 'invite_ms': s.invite_ms = o[key]; break
      case 'step_ms': s.step_ms = o[key]; break
      case 'retries': s.retries = o[key]; break
      case 'log_limit': s.log_limit = o[key]; break
      default: throw new Error('HAP_UPDATE_REQUIRED')
    }
  }
  return settings(s)
}
