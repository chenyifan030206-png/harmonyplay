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


if __name__ == '__main__':
    unittest.main()
