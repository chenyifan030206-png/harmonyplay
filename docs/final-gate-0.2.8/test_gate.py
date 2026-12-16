import concurrent.futures
import socket
import unittest
from bench_peer import digest, endpoint, reply, serve
from verdict import add_receiver, decide, verify

def ev(stage, platform="ANDROID", source="BENCH_PHONE", kind="REMOTE_ACK",
       result="PASS", code="OK", generation=1):
    return dict(schema=3,build="0.2.8",commit="093a76f",platform=platform,
                source=source,kind=kind,runId="r1",leaseAlias="l1",generation=generation,
                elapsedMs=10,stage=stage,result=result,code=code,detailCategory="NETWORK",
                evidenceKind=kind)

def event(*a,**kw):
    e=ev(*a,**kw)
    del e["kind"]
    return e

class TestGate(unittest.TestCase):
    def test_real_ipv4_ipv6_host_loopback(self):
        code=b"01234567"; nonce=b"0123456789abcdef"*2
        q=b"HP028 "+nonce+b" "+digest(b"HP028",nonce,code)+b"\n"
        for fam,addr in ((socket.AF_INET,"127.0.0.1"),(socket.AF_INET6,"::1")):
            with self.subTest(family=fam), socket.socket(fam) as server:
                if fam==socket.AF_INET6:
                    server.setsockopt(socket.IPPROTO_IPV6,socket.IPV6_V6ONLY,1)
                server.bind((addr,0))
                server.listen()
                with concurrent.futures.ThreadPoolExecutor() as ex:
                    result=ex.submit(serve,server,code,3,1)
                    with socket.socket(fam) as client:
                        client.settimeout(2)
                        client.connect(server.getsockname())
                        client.sendall(q)
                        with client.makefile("rb") as stream:
                            self.assertEqual(stream.readline(128),reply(q,code))
                    self.assertEqual(result.result(),1)
        self.assertIsNone(reply(q,b"77777777"))
        self.assertIsNone(reply(q+b"\n",code))
    def test_explicit_scope_and_reject_public(self):
        self.assertEqual(endpoint("fe80::1%12",socket.AF_INET6,42828),("fe80::1",42828,0,12))
        for address,fam in (("0.0.0.0",socket.AF_INET),("8.8.8.8",socket.AF_INET),
                            ("fe80::1",socket.AF_INET6),("ff02::1%12",socket.AF_INET6)):
            with self.assertRaises(ValueError): endpoint(address,fam,42828)
    def test_host_and_properties_not_remote_phone(self):
        items=[event("BENCH_ACK_V6",source="HOST"),event("BENCH_ACK_V6",kind="PROPERTY")]
        self.assertEqual(decide(items)["bench"]["ANDROID"]["IPv6"],"UNKNOWN")
        self.assertEqual(decide(items+[event("BENCH_ACK_V6")])["bench"]["ANDROID"]["IPv6"],"PASS")
    def test_difference_requires_comparable_bench(self):
        items=[event("BENCH_ACK_V4"),event("BENCH_ACK_V4","NATIVE"),event("BENCH_ACK_V6","NATIVE"),
               event("BENCH_SOURCE_V6",result="FAIL",kind="PROPERTY",code="SOURCE_MISSING")]
        self.assertEqual(decide(items)["verdict"],"INCONCLUSIVE")
        self.assertEqual(decide(items,True)["verdict"],"COMPAT_NETWORK_DIFFERENCE_SUPPORTED")
    def test_receiver_outcomes_remain_independent(self):
        s=event("AUTHORIZED_SESSION",source="CAR_PHONE",kind="AUTHORIZED_SESSION")
        frame=event("FRAME_WRITTEN",source="CAR_PHONE",kind="TRANSPORT")
        mismatch=event("RECEIVER_DISPLAY_CONFIRMED",source="RECEIVER_USER",kind="USER_CONFIRMED",generation=2)
        self.assertEqual(decide([s,frame,mismatch])["verdict"],"INCONCLUSIVE")
        confirmed=add_receiver([s],{"display":"PASS","audio":"FAIL","navigation":"NOT_RUN"})
        result=decide(confirmed)
        self.assertEqual(result["verdict"],"ANDROID_DISPLAY_VERIFIED")
        self.assertEqual(result["receiver"]["audio"],"FAIL")
        self.assertFalse(result["android_basic_verified"])
        with self.assertRaises(ValueError): add_receiver([frame],{"display":"PASS"})
    def test_reject_raw_field(self):
        e=event("BENCH_ACK_V6");e["address"]="192.168.0.5"
        with self.assertRaises(ValueError): verify(e)

if __name__=="__main__": unittest.main()
