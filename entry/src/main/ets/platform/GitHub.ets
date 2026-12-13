import asset from '@ohos.security.asset'
import util from '@ohos.util'
import crypto from '@ohos.security.cryptoFramework'
import { REPO, check, source, remote, Settings } from '../config/Config'
import { INDEX_COMMIT,approved } from '../config/Experiments'
import { Issue } from '../github/Report'
import { ResponseData } from '../github/Queue'
import { router } from './Router'

export function bytes(s:string):Uint8Array {return new util.TextEncoder().encodeInto(s)}
export function hash(s:string):string {
  const md=crypto.createMd('SHA256')
  md.updateSync({data:bytes(s)})
  let out=''
  for(const b of md.digestSync().data) out+=b.toString(16).padStart(2,'0')
  return out
}
function alias():asset.AssetMap {
  const a:asset.AssetMap=new Map()
  a.set(asset.Tag.ALIAS,bytes('harmonyplay.github.v1'))
  return a
}
export async function clearCredential():Promise<void> { await asset.remove(alias()) }
export async function saveCredential(value:string):Promise<void> {
  check(/^github_pat_[A-Za-z0-9_]{40,240}$/.test(value))
  const a=alias()
  const buf=bytes(value)
  a.set(asset.Tag.SECRET,buf)
  a.set(asset.Tag.ACCESSIBILITY,asset.Accessibility.DEVICE_UNLOCKED)
  a.set(asset.Tag.CONFLICT_RESOLUTION,asset.ConflictResolution.OVERWRITE)
  try { await asset.add(a) } finally {buf.fill(0)}
}
export async function github(path:string,body?:Issue):Promise<ResponseData> {
  check(/^\/issues(\?state=all&per_page=100&page=[1-5]|\/[1-9][0-9]{0,9})?$/.test(path))
  const query=alias()
  query.set(asset.Tag.RETURN_TYPE,asset.ReturnType.ALL)
  const row=await asset.query(query).catch(()=>{throw new Error('NO_CREDENTIAL')})
  if(!row.length) throw new Error('NO_CREDENTIAL')
  const buf=row[0].get(asset.Tag.SECRET) as Uint8Array
  try {
    const headers:Record<string,string>={'Accept':'application/vnd.github+json','Content-Type':'application/json',
      'User-Agent':'HarmonyPlay-Lab','Authorization':'Bearer '+util.TextDecoder.create('utf-8').decodeToString(buf)}
    return await router.fetch('https://api.github.com/repos/'+REPO+path,headers,body?JSON.stringify(body):'')
  } finally {buf.fill(0)}
}
export async function latest():Promise<Settings> {
  const headers:Record<string,string>={'Accept':'application/vnd.github.raw+json','User-Agent':'HarmonyPlay-Lab'}
  const res=await router.fetch(source(INDEX_COMMIT,'index'),headers,'',true)
  check(res.status===200)
  const item=approved(res.text,hash)
  return download(item.commit,item.id,item.digest)
}
export async function download(sha:string,id:string,digest:string):Promise<Settings> {
  const url=source(sha,id)
  const headers:Record<string,string>={'Accept':'application/vnd.github.raw+json','User-Agent':'HarmonyPlay-Lab'}
  const res=await router.fetch(url,headers,'',true)
  check(res.status===200)
  return remote(res.text,url,sha,id,digest,hash)
}
