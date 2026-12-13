import { test } from 'node:test';
import assert from 'node:assert/strict';
import { blockers } from './final-gate.mjs';

const commit = 'a'.repeat(40), sha256 = 'b'.repeat(64);
const pkg = {extension: '.hap', sha256};
const field = {
  mode: 'parked-vehicle', model: 'HUAWEI Pura X Max', os: 'HarmonyOS 7',
  headUnit: 'BMW iDrive 8.5', link: 'wireless-carplay', signedPackageInstalls: true,
  paired: true, wifiSession: true, firstFrame: true, audio: true, touch: true,
  screenFit: true, successfulReconnects: 2
};
const record = {schema: 1, commit, route: 'native-harmonyos', field,
  package: {sha256, releaseSignatureVerified: true, singleInstallVerified: true}};
test('exact matching signed artifact and target evidence enter human review', () => {
  assert.deepEqual(blockers(record,pkg,commit),[]);
});
test('software simulation cannot substitute for a parked vehicle', () => {
  assert.deepEqual(blockers({...record,field:{...field,mode:'software-simulation'}},pkg,commit),['TARGET_FIELD_RUN_MISSING']);
});
for (const [key, value] of Object.entries({
  model:'Mate 60', os:'HarmonyOS 4.2', headUnit:'BMW iDrive 7', link:'hicar',
})) test('different target ' + key + ' is rejected', () => {
  assert.deepEqual(blockers({...record,field:{...field,[key]:value}},pkg,commit),['TARGET_FIELD_RUN_MISSING']);
});
test('commit, hash, signing and install count are independent gates', () => {
  const no = {...record.package,releaseSignatureVerified:false,singleInstallVerified:false};
  assert.deepEqual(blockers({...record,package:no},{...pkg,sha256:'c'.repeat(64)},'d'.repeat(40)),
    ['SOURCE_COMMIT_UNVERIFIED','PACKAGE_MISSING_OR_HASH_MISMATCH','RELEASE_SIGNATURE_UNVERIFIED','SINGLE_INSTALL_UNVERIFIED']);
});
test('field frame or reconnect cannot be replaced with pairing and connectivity', () => {
  assert.deepEqual(blockers({...record,field:{...field,firstFrame:false,successfulReconnects:1}},pkg,commit),
    ['FIELD_FIRST_FRAME_UNVERIFIED','FIELD_RECONNECT_UNVERIFIED']);
});
test('an APK cannot be represented as a native HarmonyOS deployment', () => {
  assert.deepEqual(blockers(record,{...pkg,extension:'.apk'},commit),['PACKAGE_MISSING_OR_HASH_MISMATCH']);
});
test('the Android compatibility target requires its own matched APK', () => {
  const a={...record,route:'android-compatibility'};
  assert.deepEqual(blockers(a,{...pkg,extension:'.apk'},commit),[]);
  assert.deepEqual(blockers(a,pkg,commit),['PACKAGE_MISSING_OR_HASH_MISMATCH']);
});
test('ill-typed claims never pass', () => {
  assert.ok(blockers({...record,route:'__proto__',field:{...field,touch:'true',successfulReconnects:'2'}},pkg,commit)
    .includes('FIELD_TOUCH_UNVERIFIED'));
  assert.ok(blockers(null,undefined,undefined).length > 1);
});
test('CLI reads the actual artifact, and blocks a changed file', async () => {
  const { createHash } = await import('node:crypto');
  const { spawnSync } = await import('node:child_process');
  const { mkdtemp, writeFile, rm } = await import('node:fs/promises');
  const { tmpdir } = await import('node:os');
  const { join } = await import('node:path');
  const { fileURLToPath } = await import('node:url');
  const dir = await mkdtemp(join(tmpdir(), 'hp-final-gate-'));
  try {
    const artifact = join(dir, 'synthetic-fixture.hap');
    const evidence = join(dir, 'evidence.json');
    const bytes = Buffer.from('simulated byte fixture only');
    await writeFile(artifact, bytes);
    await writeFile(evidence, JSON.stringify({...record,package:{...record.package,
      sha256:createHash('sha256').update(bytes).digest('hex')}}));
    const args = [fileURLToPath(new URL('./final-gate.mjs',import.meta.url)),evidence,artifact,commit];
    const before = spawnSync(process.execPath,args,{encoding:'utf8'});
    assert.equal(before.status,0);
    assert.equal(JSON.parse(before.stdout).status,'EVIDENCE_READY_FOR_REVIEW');
    await writeFile(artifact,'changed bytes');
    const after = spawnSync(process.execPath,args,{encoding:'utf8'});
    assert.equal(after.status,1);
    assert.deepEqual(JSON.parse(after.stdout).blockers,['PACKAGE_MISSING_OR_HASH_MISMATCH']);
  } finally {
    await rm(dir,{recursive:true,force:true});
  }
});
