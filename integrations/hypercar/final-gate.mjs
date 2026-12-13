#!/usr/bin/env node
// Release-evidence consistency check. It does not sign packages or verify field-test claims.
import { createHash } from 'node:crypto';
import { createReadStream } from 'node:fs';
import { readFile } from 'node:fs/promises';
import { extname } from 'node:path';
import { pathToFileURL } from 'node:url';

const hex = (x, length) => typeof x === 'string' && x.length === length && /^[0-9a-f]+$/u.test(x);
const target = Object.freeze({ model: 'HUAWEI Pura X Max', os: 'HarmonyOS 7', headUnit: 'BMW iDrive 8.5', link: 'wireless-carplay' });
const stages = ['paired', 'wifiSession', 'firstFrame', 'audio', 'touch', 'screenFit'];
const packageType = Object.freeze({ 'native-harmonyos': '.hap', 'android-compatibility': '.apk' });

export function blockers(record, artifact, expectedCommit) {
  const fail = [];
  if (record?.schema !== 1) fail.push('UNKNOWN_EVIDENCE_SCHEMA');
  if (!hex(expectedCommit, 40) || expectedCommit !== record?.commit) fail.push('SOURCE_COMMIT_UNVERIFIED');
  const route = record?.route;
  if (!Object.hasOwn(packageType, route)) fail.push('TARGET_RUNTIME_UNVERIFIED');
  if (!artifact || !Object.hasOwn(packageType, route) || artifact.extension !== packageType[route]
      || !hex(record?.package?.sha256, 64) || artifact.sha256 !== record.package.sha256) {
    fail.push('PACKAGE_MISSING_OR_HASH_MISMATCH');
  }
  if (record?.package?.releaseSignatureVerified !== true) fail.push('RELEASE_SIGNATURE_UNVERIFIED');
  if (record?.package?.singleInstallVerified !== true) fail.push('SINGLE_INSTALL_UNVERIFIED');
  const field = record?.field;
  if (field?.mode !== 'parked-vehicle' || Object.entries(target).some(([key, value]) => field?.[key] !== value)) {
    fail.push('TARGET_FIELD_RUN_MISSING');
  }
  if (field?.signedPackageInstalls !== true) fail.push('TARGET_INSTALL_UNVERIFIED');
  for (const stage of stages) {
    if (field?.[stage] !== true) fail.push('FIELD_' + stage.replace(/([A-Z])/gu, '_$1').toUpperCase() + '_UNVERIFIED');
  }
  if (!Number.isSafeInteger(field?.successfulReconnects) || field.successfulReconnects < 2) {
    fail.push('FIELD_RECONNECT_UNVERIFIED');
  }
  return fail;
}

async function digest(path) {
  const sha = createHash('sha256');
  for await (const chunk of createReadStream(path)) sha.update(chunk);
  return { sha256: sha.digest('hex'), extension: extname(path).toLowerCase() };
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  const [evidenceFile, artifactFile, commit] = process.argv.slice(2);
  if (!evidenceFile) {
    console.error('Usage: node final-gate.mjs EVIDENCE.json [PACKAGE|-] [EXPECTED_GIT_COMMIT]');
    process.exitCode = 2;
  } else {
    try {
      const record = JSON.parse(await readFile(evidenceFile, 'utf8'));
      const result = blockers(record, artifactFile && artifactFile !== '-' ? await digest(artifactFile) : undefined, commit);
      console.log(JSON.stringify({status: result.length ? 'FINAL_BLOCKED' : 'EVIDENCE_READY_FOR_REVIEW', blockers: result}, null, 2));
      if (result.length) process.exitCode = 1;
    } catch (error) {
      // Avoid printing local paths or raw evidence/log text.
      console.error('Cannot read candidate package or parse evidence:', error.name);
      process.exitCode = 2;
    }
  }
}
