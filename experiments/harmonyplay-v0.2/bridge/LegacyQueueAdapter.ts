import { DESTINATION } from './ReportGate.ts'
import type { IssueQueue } from './ReportGate.ts'

interface Payload { title: string; body: string }
export interface Snapshot { id: string; digest: string; issue: Payload }
interface QueuedJob {
  snapshot: Snapshot
  url: string
  number: number
  phase: string
}
interface Reply { status: number; text: string; retry: number }
type Request = (path: string, body?: Payload) => Promise<Reply>
interface ExistingQueue {
  send: (job: QueuedJob, request: Request, persist: () => void, now: number) => Promise<string>
}
export interface QueueDependencies {
  queue: ExistingQueue
  request: Request
  persist: () => void
  now: () => number
  hash: (text: string) => string
  jobFor: (snapshot: Snapshot) => QueuedJob
  idFor: () => string
}
export function legacyQueueAdapter(p: QueueDependencies): IssueQueue {
  return async (destination, body) => {
    if (destination !== DESTINATION || body.length > 20480) throw Error('BAD_DESTINATION_OR_SIZE')
    const id = p.idFor()
    const digest = p.hash(body)
    if (!/^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$/.test(id) || !/^[0-9a-f]{64}$/.test(digest))
      throw Error('INVALID_SNAPSHOT')
    const snapshot: Snapshot = {id, digest, issue:{
      title: '[HarmonyPlay 0.2 capability] ' + id,
      body: 'Session ' + id + ' • SHA-256 ' + digest + '\n\n```json\n' + body + '\n```'
    }}
    const job = p.jobFor(snapshot)
    if (job.snapshot.id !== id || job.snapshot.digest !== digest || job.snapshot.issue.title !== snapshot.issue.title ||
      job.snapshot.issue.body !== snapshot.issue.body) throw Error('SNAPSHOT_MODIFIED')
    const state = await p.queue.send(job,p.request,p.persist,p.now())
    if (state!=='SENT' || job.phase!=='CONFIRMED' || job.url!==DESTINATION+'/'+job.number)
      throw Error('ISSUE_NOT_READ_BACK')
    return { number:job.number,url:job.url,postedText:body }
  }
}
