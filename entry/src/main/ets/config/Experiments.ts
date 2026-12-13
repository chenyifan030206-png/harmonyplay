import { Settings,settings,check,Hash,VERSION } from './Config'

// Only pinned, reviewed entries appear in the standard picker. No mutable branch URL.
export interface Approved {
  id:string
  commit:string
  digest:string
  objective:string
  version:string
}
export const catalog:Approved[]=[{
  id:'parking',commit:'59d83632139109bf1bc512b156a0322f3755662f',
  digest:'1ea6d362d0f6b21b632bcd6dbaf1da9d34b62279a5922aa773767d7b966fbd60',
  objective:'比较首轮与第二轮 RFCOMM 邀请情况',version:'0.1.1'
}]
export const INDEX_COMMIT='0cf956a0f19d01d0e0ccdaf38896300df548d0f0'
export const INDEX_DIGEST='947de8560b9b2e404c7ec5d66b615c5b2926aed40b2d513ade91ab0a56cbb211'
interface IndexData {schema_version:number;experiments:Approved[]}
export function approved(raw:string,hash:Hash):Approved {
  check(hash(raw)===INDEX_DIGEST)
  const data=JSON.parse(raw) as IndexData
  check(data.schema_version===1 && Array.isArray(data.experiments))
  const item=data.experiments.find((a:Approved)=>a.version===VERSION)
  check(item!==undefined && JSON.stringify(item)===JSON.stringify(catalog[0]))
  return catalog[0]
}
export const variables:string[]=['invite_ms','step_ms','retries','log_limit']
export function compare(base:Settings,key:string,value:number):Settings {
  const copy=settings(base)
  switch(key) {
    case 'invite_ms':check(value!==base.invite_ms);copy.invite_ms=value;break
    case 'step_ms':check(value!==base.step_ms);copy.step_ms=value;break
    case 'retries':check(value!==base.retries);copy.retries=value;break
    case 'log_limit':check(value!==base.log_limit);copy.log_limit=value;break
    default:throw new Error('VARIABLE')
  }
  return settings(copy)
}
