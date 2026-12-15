import sys
import unittest
from pathlib import Path
from io import StringIO
from unittest.mock import patch
sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'tools'))
import bench_peer as peer
import hypercar_local as hc


class TestReadOnly(unittest.TestCase):
    def test_exact_categories_only(self):
        data = hc.compact([
            'WIFI: 加入热点 private, psk=example',
            'request_id=unique-id elapsed_ms=1 request_submitted',
            'request_id=unique-id callback=available handle=101',
            'phase=bind_precheck result=no_usable_address',
            'phase=bind result=ok',
            'request_id=unique-id callback=lost_ignored source=specifier',
            'request_id=unique-id callback=unavailable handle_present=false',
            'framework_failure=ip_provisioning code=4',
            'request_id=abc callback=lost_source_unknown',
            'phase=verify result=ok_but_unconfirmed',
            'framework_failure=unsupported'
        ])
        self.assertEqual(data['events'], ['JOIN_INTENT','REQUEST_SUBMITTED','CALLBACK_AVAILABLE',
            'BIND_PRECHECK_NO_USABLE_ADDRESS','BIND_OK','CALLBACK_LOST_IGNORED',
            'CALLBACK_UNAVAILABLE','FRAMEWORK_IP_PROVISIONING'])
        self.assertEqual(data['cause'], 'UNDETERMINED')
        self.assertNotIn('unique-id', str(data))
        self.assertNotIn('private', str(data))

    def test_one_callback_is_not_rejection(self):
        data = hc.compact(['request_id=abc callback=unavailable'])
        self.assertNotIn('USER_REJECT', str(data))
        self.assertEqual(data['carPlaySession'], 'UNTESTED')

    def test_unsupported_lines_and_overlong_data(self):
        data = hc.compact(['x'*9000, 'opaque'])
        self.assertTrue(data['truncated'])
        self.assertEqual(data['events'], [])
        self.assertEqual(len(hc.compact(['phase=verify result=ok'] * 150)['events']), 120)

    def test_file_errors_never_disclose_name(self):
        with patch.object(sys, 'argv', ['test','private.sample.no_such_path']), patch('sys.stdout',new_callable=StringIO) as sink:
            self.assertEqual(hc.main(), 1)
            self.assertNotIn('private', sink.getvalue())

    def test_private_lan_only(self):
        for ip in ['0.0.0.0/0','192.168.1.0/24','192.168.1.255/24','192.168.1.1/31','127.0.0.1/8','8.8.8.8/24']:
            with self.assertRaises(ValueError):
                peer.local_interface(ip)
        self.assertEqual(str(peer.local_interface('10.2.1.5/24').ip), '10.2.1.5')

    def test_corrupt_frame_is_never_acked(self):
        class Client:
            seen = []
            def recv(self, count): return bytes(count)
            def settimeout(self, _): pass
            def sendall(self, data): self.seen.append(data)
        client = Client()
        self.assertFalse(peer.receive_one(client, b'00000001'))
        self.assertEqual(client.seen, [b'LPH100000001'])

    def test_glued_attempt_recognizes_recovery_then_blocked_ipv6(self):
        blocks = [
            'CAR-WIFI-RESUME: attempt=71 trigger=manual skipped=target_not_selected',
            'HS#7 +1ms attempt=71 iap2 link ready',
            'HS#7 +3ms attempt=71 RFCOMM close EOF local_cancel=false',
            'HS#8 +4ms attempt=71 iap2 link ready',
            'HS#8 +5ms attempt=71 iap2 rx=0x4301 airPlayPort=32113 ips=[fe91::116]',
            'WIFI-JOIN: attempt=71 request_id=synthetic_contact callback=unavailable',
            'WIFI-JOIN: attempt=71 request_id=synthetic_contact callback=available',
            'WIFI-JOIN: attempt=71 request_id=x callback=link_properties v4_count=1 v6_count=0',
            'WIFI +17ms ✓ 已绑定车机网络：if=synthetic2 ipv4=[192.168.43.7/24] ipv6=0',
            'NET: 控制 socket 失败 network=#101 fe91::116%synthetic2:32113 SocketException: ENETUNREACH；if=synthetic2 ipv4=[192.168.43.7/24] ipv6=0',
            'CTRL-DIAG: mDNS 注册成功 attempt=71',
            'ATTEMPT#71 source=manual outcome=FAILED last=CTRL_REGISTERED record=false invite=false reason=unreachable',
            'WIFI-LOST: attempt=71'
        ]
        raw = '# ATTEMPT#71 outcome=FAILED last=CTRL_REGISTERED record=false invite=false\n' + ''.join('10:00:%02d.000  %s' % (i, line) for i, line in enumerate(blocks))
        report = hc.compact([raw])
        self.assertEqual(report['handshakeCount'], 2)
        self.assertEqual(report['events'][0], 'CACHED_RESUME_SKIPPED_NO_TARGET')
        self.assertEqual(report['evidence'], 'BOUND_WIFI_V4_WITHOUT_V6_SOURCE_AT_SCOPED_CONTROL_FAILURE')
        self.assertEqual(report['lastEvidence'], 'LOCAL_CTRL_REGISTERED_NOT_PEER_INVITE')
        self.assertEqual(report['nextEvidence'], 'SAME_NETWORK_REACHABLE_ENDPOINT_OR_VALIDATED_PEER_INVITATION')
        self.assertEqual(report['events'][-1], 'REQUEST_LOST')
        self.assertNotIn('PEER_CTRL_INVITE_REPORTED', report['events'])
        for secret in ('synthetic2','192.168.43.7','fe91::116','synthetic_contact','10:00'):
            self.assertNotIn(secret, str(report))

    def test_fifo_do_not_equate_closed_bt_and_wifi_loss_or_separate_attempts(self):
        err = 'NET: 控制 socket 失败 network=#110 [fe80::5%fake]:88 IOException ENETUNREACH ipv4=[192.168.99.4/24] ipv6=0'
        bind = 'WIFI +10ms ✓ 已绑定车机网络：一条合成记录'
        self.assertEqual(hc.compact([bind,err])['evidence'],
            'BOUND_WIFI_V4_WITHOUT_V6_SOURCE_AT_SCOPED_CONTROL_FAILURE')
        self.assertNotIn('NO_V6', hc.compact([err,bind])['evidence'])
        self.assertNotIn('NO_V6', hc.compact([bind,err.replace('%fake','')])['evidence'])
        self.assertEqual(hc.compact([bind,err,'ATTEMPT#1 outcome=FAILED','ATTEMPT#2 outcome=FAILED'])['evidence'],
            'MULTIPLE_ATTEMPTS_OR_HISTORY')
        self.assertEqual(hc.compact(['===== 上次运行（进程重启/崩溃前）最后 88 行 =====',bind])['lastEvidence'],
            'SELECT_ONE_ATTEMPT_WITHOUT_HISTORY')

    def test_connect_exception_scope_matches_destination_port_and_interface(self):
        lead = 'NET: 控制 socket 失败 network=#101 fe99::14:32113 ConnectException: '
        tail = ' from /:: ENETUNREACH；if=lan9 ipv4=[192.168.71.5/27] ipv6=0'
        good = lead + 'failed to connect to /fe99:0:0:0:0:0:0:14%lan9 (port 32113)' + tail
        self.assertEqual(hc.explicit_link_local_failure(good), 'CONTROL_V6_LL_UNREACHABLE_WITH_V4_NO_V6')
        for bad in (good.replace(':0:14%',':0:15%'), good.replace('port 32113','port 32114'),
                    good.replace('%lan9','%other'), good.replace('if=lan9','if=?'),
                    good.replace('failed to connect to','unrelated address'),
                    good.replace('ipv6=0','ipv6=1')):
            self.assertEqual(hc.explicit_link_local_failure(bad), 'CONTROL_V6_LL_UNREACHABLE')
        primary = good.replace('fe99::14:32113','[fe99::14%other]:32113')
        self.assertEqual(hc.explicit_link_local_failure(primary), 'CONTROL_V6_LL_UNREACHABLE')

    def test_observed_route_guard_signals_never_claim_control_reachable(self):
        result=hc.compact([
            'SCOPED-CONTROL-ROUTE: state=MISSING_SOURCE family=V6_LL',
            'SCOPED-CONTROL-ROUTE: state=READY family=V4',
            'SCOPED-CONTROL-ROUTE: state=READY family=unexpected',
        ])
        self.assertEqual(result['events'], ['ROUTE_V6_LL_MISSING_SOURCE','ROUTE_V4_READY'])
        self.assertEqual(result['carPlaySession'], 'UNTESTED')

    def test_short_excerpt_does_not_prove_wifi_failure_or_peer_rejection(self):
        result=hc.compact([
            'iap2 0x1d01 可选消息声明：StartHID(0x6800)=未知 CarPlayStartSession(0x4301)=会发',
            'iap2 0x1d01 协议代际：请求 WiFi 配置(0x5702)=不收 回 WiFi 配置(0x5703)=不发',
            'iap2 tx=0xaa02 certificate-chain=verified privately-listed',
            'iap2 rx=0xaa03 signature=verified',
            'MFi RFCOMM written id=0xaa05',
            'PHASE MFI_EXCHANGE -> EA_AND_HID previousElapsed=9ms',
            '\ufffd'
        ])
        self.assertEqual(result['lastEvidence'], 'EA_HID_PHASE_ENTERED')
        self.assertEqual(result['evidence'], 'INPUT_TRUNCATED_OR_DAMAGED')
        self.assertNotIn('ENDPOINT_REPORTED', result['events'])
        self.assertNotIn('privately-listed', str(result))


if __name__ == '__main__':
    unittest.main()
