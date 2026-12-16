#!/usr/bin/env python3
"""Verify this private 0.2.8 Android delivery. Run from the patched HyperCar root."""
import hashlib
import json
from pathlib import Path
import re
import subprocess
import sys
import zipfile
from xml.etree import ElementTree as ET

PIN = '7cedbc82472d970ce42202c85f46a423f4e27489'
STAMP = '9bacd00b349ff8572b8038cb728bd14de89fcfa0'
CERT = '5baf35b17c0dc44ee7f4f1bab54e3c01a95de9ca968443791b818a294d0d95a0'
TREE = '4518df1bff251c25685cb07ba6592cc62effb226'
PKG = 'io.github.harmonyplay.linkprobe.drive'

def sha(b):
    return hashlib.sha256(b).hexdigest()

def require(condition, message):
    if not condition:
        raise SystemExit(message)

def cmd(*args):
    return subprocess.check_output(args, text=True)

def verify(apk, archive):
    require(cmd('git','write-tree').strip() == TREE, 'stage both patches with git apply --index')
    require(not cmd('git','diff','--name-only'), 'unexpected worktree changes')
    files = set(cmd('git','ls-files','-z').strip('\0').split('\0'))
    extra = cmd('git','ls-files','--others','--exclude-standard','--','app/src','rust-core/src')
    require(not extra and len(files)==884, 'source inventory')
    require(not Path('keystore.properties').exists(), 'release signing config present')
    with zipfile.ZipFile(archive) as z:
        names=[n for n in z.namelist() if not n.endswith('/')]
        require(len(names)==len(files) and set(names)==files, 'archive differs from staged source')
        for name in names:
            require(not Path(name).is_symlink() and Path(name).read_bytes()==z.read(name),'archive bytes')
            require(not name.lower().endswith(('.jks','.keystore','.p12','.pfx','.key','.apk','.so')),'private/compiled inputs')
        require(b'GNU GENERAL PUBLIC LICENSE' in z.read('LICENSE'), 'GPL')
    package=cmd('aapt','dump','badging',str(apk))
    require("name='%s' versionCode='20800' versionName='0.2.8.0'" % PKG in package, 'application identity')
    for token in ["sdkVersion:'31'", "targetSdkVersion:'34'", "native-code: 'arm64-v8a'",
                  "launchable-activity: name='io.github.hypercar.ui.MainActivity'","application-debuggable"]:
        require(token in package, token)
    require('REQUEST_INSTALL_PACKAGES' not in package, 'unexpected install permission')
    xml=cmd('aapt','dump','xmltree',str(apk),'AndroidManifest.xml')
    block=next(s for s in re.split(r'\n\s+E: ',xml) if 'io.github.hypercar.gate.FinalGateActivity' in s)
    require('android:exported' in block and re.search(r'android:exported.*\)0x0\b',block), 'private activity')
    sig=cmd('apksigner','verify','--verbose','--print-certs',str(apk))
    require(re.search(r'Verified using v2 scheme.*: true',sig),'APK v2 signature')
    cert=re.search(r'Signer #1 certificate SHA-256 digest: ([a-f0-9]+)',sig)[1]
    require(cert==CERT,'different debug signer from 0.2.7.1')
    subprocess.run(['zipalign','-c','-P','16','4',str(apk)],check=True)
    with zipfile.ZipFile(apk) as z:
        require(z.testzip() is None,'CRC')
        require(not any(n.lower().endswith(('.keystore','.p12','.pfx','.jks','.key')) for n in z.namelist()),'key container')
        core='arm64-v8a/libhypercar_core.so'
        library=z.read('lib/'+core)
        require(library==Path('app/src/main/jniLibs',core).read_bytes(),'packaged core')
        require(b'linkprobe_receiver_proof' in library,'native proof observation')
        dex=[z.read(n) for n in z.namelist() if n.endswith('.dex')]
        for token in [STAMP, 'Lio/github/hypercar/gate/FinalGateActivity;', 'BENCH_ACK_V6', 'AUTHORIZED_SESSION',
                      'linkprobe_receiver_proof','HP028-ACK','summary.json','timeline.jsonl']:
            require(any(token.encode() in d for d in dex), 'missing DEX '+token)
        for ca in ('mfi2-accessory-ca.pem','mfi3-accessory-ca.pem'):
            resource='io/github/hypercar/iap2/'+ca
            original=subprocess.check_output(['git','show',PIN+':app/src/main/resources/'+resource])
            require(z.read(resource)==original,'CA differs')
    tests={}
    for f in Path('app/build/test-results/testDebugUnitTest').glob('TEST-*.xml'):
        report=ET.parse(f).getroot()
        require(not any(int(report.get(k, '0')) for k in ('errors','failures','skipped')), 'test failure or skip')
        tests[report.attrib['name']]=int(report.attrib['tests'])
    require(len(tests)==270 and sum(tests.values())==2828 and tests['io.github.hypercar.gate.FinalGateTest']==5,
            'full test suite')
    output=dict(source_commit=STAMP,hypercar=PIN,tree=TREE,source_files=len(files),
                source_sha256=sha(archive.read_bytes()),apk_sha256=sha(apk.read_bytes()),apk_size=apk.stat().st_size,
                version='0.2.8.0',code=20800,package=PKG,abi='arm64-v8a',min_api=31,target_api=34,
                debug_v2_cert_sha256=cert,same_debug_signer_as_0271=True,zipalign_16k=True,public_ca_unchanged=True,
                core_sha256=sha(library),entrypoints='manifest and DEX verified; no installation',
                test_suites=len(tests),host_tests=sum(tests.values()),failures=0,errors=0,skipped=0,
                not_verified=['Android device','compatibility runtime','phone network','BMW','receiver output'])
    print(json.dumps(output,indent=2))

if __name__=='__main__':
    verify(*map(Path,sys.argv[1:]))
