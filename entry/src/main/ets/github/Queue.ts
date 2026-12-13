import { REPO, check } from '../config/Config'
import { Frozen, Issue, scan } from './Report'

export interface ResponseData {status:number; text:string; retry:number}
export type Request=(path:string, payload?:Issue)=>Promise<ResponseData>
interface Receipt {id:number;number:number;html_url:string;title:string;body:string}
export class Job {
  snapshot:Frozen
  attempts:number=0
  next:number=0
  status:string='QUEUED'
  phase:string='NOT_SENT'
  uncertain:boolean=false
  url:string=''
  number:number=0
  issueId:number=0
  constructor(f:Frozen){this.snapshot=f}
}
export function explain(j:Job):string {
  let text=j.status
  switch(j.status) {
    case 'SENT':text='回读验证成功';break
    case 'HTTP_401':case 'NO_CREDENTIAL':text='请检查令牌、有效期及设备解锁状态';break
    case 'HTTP_403':case 'HTTP_429':text='权限不足或限流，请核对 Issues 权限与等待时间';break
    case 'HTTP_404':text='请检查仓库可见性和 Issues 功能';break
    case 'HTTP_422':text='GitHub 拒绝了报告内容，请导出检查';break
    case 'OFFLINE':text='无法联网，保留在本机';break
    case 'UNKNOWN':text='写入结果未知，下次先查重';break
    case 'UNCONFIRMED':text='已返回创建状态，尚未完成回读';break
    case 'CONFLICT':case 'REVIEW_REQUIRED':text='需人工核对，禁止再次写入';break
    case 'INVALID_RESPONSE':text='响应格式不符，保留报告';break
    default:if(j.status.startsWith('HTTP_5')) text='GitHub 服务异常，下次先查重'
  }
  return text+' · '+j.phase
}
function same(j:Job,r:Receipt):boolean {
  return Number.isSafeInteger(r.id) && r.id>0 && Number.isSafeInteger(r.number) && r.number>0 &&
    (!j.issueId || j.issueId===r.id) && (!j.number || j.number===r.number) &&
    r.html_url==='https://github.com/'+REPO+'/issues/'+r.number && r.title===j.snapshot.issue.title &&
    typeof r.body==='string' && r.body.replace(/\r\n/g,'\n')===j.snapshot.issue.body &&
    r.body.includes(j.snapshot.id) && r.body.includes(j.snapshot.digest)
}
function confirm(j:Job,r:Receipt):string {
  if(!same(j,r)) {j.status='UNCONFIRMED';return j.status}
  j.issueId=r.id
  j.url=r.html_url
  j.number=r.number
  j.status='SENT'
  j.phase='CONFIRMED'
  j.uncertain=false
  return j.status
}
export class Queue {
  private busy:boolean=false
  async send(j:Job,request:Request,persist:()=>void,now:number):Promise<string> {
    if(this.busy || j.url || j.next>now || j.status==='CONFLICT') return j.status
    if(j.attempts>=6 || (j.attempts>=5 && !j.uncertain)) {j.status='REVIEW_REQUIRED';persist();return j.status}
    this.busy=true
    try {
      scan(j.snapshot.issue.title+j.snapshot.issue.body)
      j.attempts++
      j.status='CHECKING'
      j.next=now+Math.min(300000,5000*Math.pow(2,j.attempts-1))
      persist()
      if(j.phase==='CREATED' && j.number>0) return await this.read(j,request,now)
      for(let page=1;page<=5;page++) {
        const res=await request('/issues?state=all&per_page=100&page='+page)
        if(res.status!==200) return this.fail(j,res,now)
        const items=JSON.parse(res.text) as Receipt[]
        check(Array.isArray(items))
        for(const item of items) {
          if(same(j,item)) return confirm(j,item)
          if(typeof item.title==='string' && item.title.includes(j.snapshot.id)) {
            j.status='CONFLICT'
            return j.status
          }
        }
        if(!j.uncertain || items.length<100) break
        if(page===5) {j.status='REVIEW_REQUIRED';return j.status}
      }
      if(j.attempts>5 || j.phase==='CREATED'){j.status='REVIEW_REQUIRED';return j.status}
      j.uncertain=true
      j.phase='UNKNOWN'
      j.status='POSTING'
      persist()
      const res=await request('/issues',j.snapshot.issue)
      if(res.status!==201) {
        j.uncertain=res.status>=500 || res.status===408
        j.phase=j.uncertain?'UNKNOWN':'REJECTED'
        return this.fail(j,res,now)
      }
      j.phase='CREATED'
      j.status='UNCONFIRMED'
      persist()
      const r=JSON.parse(res.text) as Receipt
      if(!same(j,r)) return j.status
      j.number=r.number
      j.issueId=r.id
      persist()
      return await this.read(j,request,now)
    } catch(e) {
      const why=(e as Error).message
      if(j.phase==='CREATED') j.status='UNCONFIRMED'
      else if(j.uncertain) j.status='UNKNOWN'
      else if(why==='NO_CREDENTIAL') j.status=why
      else if(e instanceof SyntaxError || why==='INVALID') j.status='INVALID_RESPONSE'
      else j.status='OFFLINE'
      return j.status
    } finally {
      this.busy=false
      persist()
    }
  }
  private async read(j:Job,request:Request,now:number):Promise<string> {
    const res=await request('/issues/'+j.number)
    if(res.status!==200) return this.fail(j,res,now)
    return confirm(j,JSON.parse(res.text) as Receipt)
  }
  private fail(j:Job,res:ResponseData,now:number):string {
    if(res.status===429 || res.status===403) j.next=Math.max(j.next,now+Math.max(60000,res.retry))
    j.status='HTTP_'+res.status
    return j.status
  }
}
