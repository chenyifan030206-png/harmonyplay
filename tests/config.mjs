import test from 'node:test'
import assert from 'node:assert/strict'
import {createHash} from 'node:crypto'
import {readFileSync} from 'node:fs'
import {profiles,remote,source,VERSION} from '../entry/src/main/ets/config/Config.ts'
import {approved,catalog,compare,variables} from '../entry/src/main/ets/config/Experiments.ts'
const hash=s=>createHash('sha256').update(s).digest('hex')
const read=name=>readFileSync('configs/'+name+'.json','utf8').replaceAll('\r\n','\n')
test('HOST reviewed index, UTF-8 source, runtime and schema',()=>{
  const index=read('experiments/index')
  const a=approved(index,hash)
  assert.deepEqual(a,catalog[0])
  assert.throws(()=>approved(index+' ',hash))
  const raw=read('experiments/'+a.id),e=JSON.parse(raw),schema=JSON.parse(read('schema/experiment'))
  assert.deepEqual(Object.keys(e).sort(),schema.required.sort())
  assert.equal(e.test_objective,a.objective)
  assert.ok(e.compatible_app_versions.includes(VERSION))
  assert.equal(schema.properties.compatible_app_versions.contains.const,VERSION)
  const cfg=remote(raw,source(a.commit,a.id),a.commit,a.id,a.digest,hash)
  assert.equal(cfg.sourceDigest,a.digest)
  assert.equal(cfg.sourceCommit,a.commit)
  assert.equal(cfg.invite_ms,45000)
})
test('HOST schema and runtime boundaries',()=>{
  const fields=JSON.parse(read('schema/experiment')).properties.overrides.properties
  assert.deepEqual(Object.keys(fields).sort(),variables.slice().sort())
  for(const [key,range] of Object.entries(fields)){
    for(const n of [range.minimum-1,range.maximum+1,1.2])assert.throws(()=>compare(profiles[0],key,n))
    for(const n of [range.minimum,range.maximum]){
      const original=profiles.find(s=>s[key]!==n)
      assert.deepEqual(compare(original,key,n),{...original,[key]:n})
    }
    assert.throws(()=>compare(profiles[0],key,profiles[0][key]))
  }
  assert.throws(()=>compare(profiles[0],'profile_id',3))
})
