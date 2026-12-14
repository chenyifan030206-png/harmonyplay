"""Host-only checks. No connection to a phone, network device, or car."""
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile
import unittest
from zipfile import ZipFile

ROOT = Path(__file__).resolve().parent.parent
APK = Path(sys.argv.pop(1)).resolve()
BT = Path(os.environ['BT'])
PKG = 'com.chenyifan.harmonyplay.probe'
SRC = '\n'.join(p.read_text() for p in (ROOT/'src').glob('*.java'))


def run(*args):
    return subprocess.check_output([str(a) for a in args], encoding='utf8')


class ProbeApk(unittest.TestCase):
    def test_report_and_host(self):
        with tempfile.TemporaryDirectory() as temp:
            run('javac', '-encoding', 'UTF-8', '-d', temp, ROOT/'src/Report.java',
                ROOT/'src/LocalTcp.java', ROOT/'tests/ProbeTests.java')
            report = json.loads(run('java', '-cp', temp, PKG + '.ProbeTests'))
        self.assertEqual(set(report), set(('schema scope api release abi dev_settings java_debugger '
            'adb_pairing manager binder self_grant classic_bt discoverable rfcomm_api rfcomm_link '
            'default_wifi tcp_loopback avc_hw avc_output own_canvas own_touch mic playback lifecycle').split()))
        self.assertEqual(report['scope'], 'android_local')
        self.assertEqual(report['schema'], 'hp.android.probe.1')

    def test_zip_content(self):
        with ZipFile(APK) as z:
            self.assertIsNone(z.testzip())
            self.assertCountEqual(z.namelist(), ('AndroidManifest.xml', 'resources.arsc', 'classes.dex',
                'assets/Shizuku-API-LICENSE.txt', 'META-INF/MANIFEST.MF', 'META-INF/PROBE.SF', 'META-INF/PROBE.RSA'))
            self.assertEqual(z.read('assets/Shizuku-API-LICENSE.txt'),
                             (ROOT/'assets/Shizuku-API-LICENSE.txt').read_bytes())
            self.assertIn(b'Copyright (c) 2021 RikkaW', z.read('assets/Shizuku-API-LICENSE.txt'))

    def test_signatures(self):
        log = run(BT/'apksigner', 'verify', '--verbose', '--print-certs', APK)
        for version in ['v2', 'v3']:
            self.assertRegex(log, 'Verified using ' + version + r' scheme .*: true')
        self.assertIn('Number of signers: 1', log)

    def test_alignment(self):
        run(BT/'zipalign', '-c', '4', APK)

    def test_permissions_and_launcher(self):
        log = run(BT/'aapt2', 'dump', 'badging', APK)
        self.assertIn("package: name='" + PKG + "' versionCode='20001' versionName='0.2.0'", log)
        self.assertIn("launchable-activity: name='" + PKG + ".MainActivity'", log)
        self.assertIn("minSdkVersion:'24'", log)
        self.assertIn("targetSdkVersion:'35'", log)
        permissions = re.findall("uses-permission: name='([^']+)'", log)
        allowed = ['android.permission.' + k for k in ('ACCESS_NETWORK_STATE', 'INTERNET',
            'BLUETOOTH', 'BLUETOOTH_SCAN', 'BLUETOOTH_CONNECT', 'RECORD_AUDIO')]
        self.assertCountEqual(permissions, allowed + ['moe.shizuku.manager.permission.API_V23'])
        self.assertIn("usesPermissionFlags='neverForLocation'", log)

    def test_provider_guard(self):
        xml = run(BT/'aapt2', 'dump', 'xmltree', APK, '--file', 'AndroidManifest.xml')
        provider = xml.split('E: provider (')[1].split('E: activity (')[0]
        for name in ['rikka.shizuku.ShizukuProvider', PKG+'.shizuku',
                     'android.permission.INTERACT_ACROSS_USERS_FULL']:
            self.assertIn(name, provider)
        self.assertIn('moe.shizuku.client.V3_SUPPORT', xml)
        self.assertRegex(xml, r'allowBackup\(.+?\)=false')
        self.assertRegex(provider, r'multiprocess\(.+?\)=false')

    def test_dex(self):
        dex = run(BT/'dexdump', APK)
        for clazz in ['MainActivity', 'Checks', 'AvcProbe', 'AudioProbe', 'Pattern', 'ProbeApp']:
            self.assertIn('L' + PKG.replace('.', '/') + '/' + clazz + ';', dex)
        for clazz in ['rikka/shizuku/Shizuku', 'rikka/shizuku/ShizukuProvider',
                      'moe/shizuku/server/IShizukuService', 'rikka/shizuku/ShizukuApiConstants']:
            self.assertIn('L' + clazz + ';', dex)

    def test_own_source_boundaries(self):
        # Guard against accidental new external tests & privileged operations in our source.
        self.assertIn('InetAddress.getLoopbackAddress()', SRC)
        self.assertNotRegex(SRC, r'(https?://|\.requestPermission\(|\.bindUserService\(|\.transactRemote\(|'
                                 r'\.newProcess\(|\.startDiscovery\(|\.startScan\(|\.getRemoteDevice\(|'
                                 r'\.listenUsing|\.onBinderReceived\(|\.getAddress\(|\.getSSID\(|\.getBSSID\()')
        self.assertIn('ShizukuProvider.disableAutomaticSuiInitialization()', SRC)
        self.assertIn('Shizuku.pingBinder()', SRC)
        self.assertIn('Shizuku.checkSelfPermission()', SRC)
        self.assertIn('setPositiveButton("确认复制"', SRC)
        self.assertIn('ClipData.newPlainText("HarmonyPlay", snapshot)', SRC)

if __name__ == '__main__':
    unittest.main(verbosity=2)
