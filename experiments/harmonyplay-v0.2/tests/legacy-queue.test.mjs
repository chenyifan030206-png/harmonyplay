import assert from 'node:assert/strict'
import { test } from 'node:test'
import { registerHooks } from 'node:module'
import { join, resolve } from 'node:path'
import { existsSync } from 'node:fs'
import { pathToFileURL } from 'node:url'
import { createHash, randomUUID } from 'node:crypto'
import { ALL, CAR_STAGES } from '../bridge/CapabilityBridge.ts'
import { preview, forwardConfirmed } from '../bridge/ReportGate.ts'
import { legacyQueueAdapter } from '../bridge/LegacyQueueAdapter.ts'
const baseline=resolve(process.env.HP_LEGACY_ROOT??'.')
if (!existsSync(join(baseline,'tests/load.mjs'))) throw Error('Set HP_LEGACY_ROOT to a HarmonyPlay repository checkout.')
await import(pathToFileURL(join(baseline,'tests/load.mjs')).href)
registerHooks({
 load(url,ctx,next){
   const result=next(url,ctx)
   if(!url.startsWith(pathToFileURL(join(baseline,'entry')).href)||!url.endsWith('github/Report.ts')) return result
   // Existing host loader ignores some type-only imports. Apply the additional
   // removal in the test process only; never change legacy runtime sources.
   return {...result,source:Buffer.from(result.source).toString().replace(/import \{([^}]+)\} from/g,(_,ns)=>
     'import { '+ns.split(',').map(n=>n.trim()).filter(n=>!['RecordData','Step'].includes(n)).join(',')+' } from')}
 }
})
const { Queue,Job }=await import(pathToFileURL(join(baseline,'entry/src/main/ets/github/Queue.ts')).href)
function report(){
 return {schema:1,app:'HARMONYPLAY_0_2',platform:'ANDROID_PUBLIC',environment:'HOST',
   capabilities:ALL.map(capability=>({capability,result:'UNTESTED',reason:'NO_TEST'})),
   carStages:CAR_STAGES.map(stage=>({stage,result:'UNTESTED',reason:'NO_AUTHORIZED_ROUTE'})),
   benchEvents:[]}
}
function make({mutatedReadback=false}={}){
 let saved,posts=0,reads=0
 const queue=new Queue()
 const request=async(path,payload)=>{
   if(path.startsWith('/issues?'))return {status:200,text:'[]',retry:0}
   if(path==='/issues'&&payload){
     posts++
     saved={id:9002,number:82,html_url:'https://github.com/chenyifan030206-png/harmonyplay/issues/82',...payload}
     return {status:201,text:JSON.stringify(saved),retry:0}
   }
   if(path==='/issues/82'){
     reads++
     return {status:200,text:JSON.stringify(mutatedReadback?{...saved,body:'mutated'}:saved),retry:0}
   }
   throw new Error('Unexpected stub path')
 }
 const id=randomUUID()
 const wrapped=legacyQueueAdapter({queue,request,persist(){},now:()=>0,hash:s=>createHash('sha256').update(s).digest('hex'),
     jobFor:s=>new Job(s),idFor:()=>id})
 return {wrapped,counts:()=>[posts,reads]}
}
test('legacy Issue Queue: denied preview never reaches POST',async()=>{
 const r=report(), q=make()
 await assert.rejects(forwardConfirmed(r,preview(r),false,q.wrapped))
 assert.deepEqual(q.counts(),[0,0])
})
test('legacy Issue Queue: isolated POST stub then successful exact read-back',async()=>{
 const r=report(), q=make()
 const result=await forwardConfirmed(r,preview(r),true,q.wrapped)
 assert.equal(result.number,82)
 assert.deepEqual(q.counts(),[1,1])
})
test('legacy Issue Queue: changed receipt body is not success',async()=>{
 const r=report(), q=make({mutatedReadback:true})
 await assert.rejects(forwardConfirmed(r,preview(r),true,q.wrapped),/ISSUE_NOT_READ_BACK/)
 assert.deepEqual(q.counts(),[1,1])
})
