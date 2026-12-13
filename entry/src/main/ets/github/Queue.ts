import { REPO, check } from '../config/Config'
import { Frozen, Issue, scan } from './Report'

export interface ResponseData {status:number; text:string; retry:number}
export type Request=(path:string, payload?:Issue)=>Promise<ResponseData>
interface Receipt {number:number; html_url:string; title:string; body:string}
export class Job {
  snapshot:Frozen
  attempts:number=0
  next:number=0
  status:string='QUEUED'
  uncertain:boolean=false
  url:string=''
  number:number=0
  constructor(f:Frozen){this.snapshot=f}
}
function confirm(j:Job,r:Receipt):boolean {
  if(!Number.isSafeInteger(r.number) || r.number<1 ||
    r.html_url!=='https://github.com/'+REPO+'/issues/'+r.number ||
    r.title!==j.snapshot.issue.title || typeof r.body!=='string' || !r.body.includes(j.snapshot.digest)) return false
  j.url=r.html_url
  j.number=r.number
  j.status='SENT'
  j.uncertain=false
  return true
}
export class Queue {
  private busy:boolean=false
  async send(j:Job,request:Request,persist:()=>void,now:number):Promise<string> {
    if(this.busy || j.url || j.next>now || (j.attempts>=5 && !j.uncertain)) return j.status
    this.busy=true
    try {
      scan(j.snapshot.issue.title+j.snapshot.issue.body)
      if(j.attempts<6) j.attempts++
      j.status='CHECKING'
      j.next=now+Math.min(300000,5000*Math.pow(2,j.attempts-1))
      persist()
      // List all states on an ambiguous POST. Never POST if this lookup is incomplete.
      for(let page=1;page<=5;page++) {
        const res=await request('/issues?state=all&per_page=100&page='+page)
        if(res.status!==200) return this.fail(j,res,now)
        const items=JSON.parse(res.text) as Receipt[]
        check(Array.isArray(items))
        for(const item of items) {
          if(confirm(j,item)) return j.status
          if(typeof item.title==='string' && item.title.includes(j.snapshot.id)) {
            j.status='CONFLICT'
            return j.status
          }
        }
        if(!j.uncertain || items.length<100) break
        if(page===5) {j.status='REVIEW_REQUIRED';return j.status}
      }
      if(j.attempts>5){j.status='REVIEW_REQUIRED';return j.status}
      j.uncertain=true
      j.status='POSTING'
      persist()
      const res=await request('/issues',j.snapshot.issue)
      if(res.status!==201) {
        j.uncertain=res.status>=500 || res.status===408
        return this.fail(j,res,now)
      }
      if(!confirm(j,JSON.parse(res.text) as Receipt)) j.status='UNCONFIRMED'
      return j.status
    } catch {
      j.status=j.uncertain?'UNCONFIRMED':'OFFLINE_OR_CREDENTIAL'
      return j.status
    } finally {
      this.busy=false
      persist()
    }
  }
  private fail(j:Job,res:ResponseData,now:number):string {
    if(res.status===429 || res.status===403) j.next=Math.max(j.next,now+Math.max(60000,res.retry))
    j.status='HTTP_'+res.status
    return j.status
  }
}
