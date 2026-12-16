"""HOST: compiled Kotlin framing only, not a phone, Android route, permission or car."""
import concurrent.futures, pathlib, sys, socket, subprocess, secrets, tempfile, os, hashlib
from pathlib import Path
H = Path(os.environ["GRADLE_USER_HOME"])
stdlib = next((H/"caches/modules-2/files-2.1/org.jetbrains.kotlin/kotlin-stdlib/2.0.21").glob("*/*.jar"))
peer = Path(sys.argv[1]).resolve()
sys.path.insert(0, str(peer.parent))
import bench_peer
print("peer sha256", hashlib.sha256(peer.read_bytes()).hexdigest())
java = """
import java.net.*;
import java.io.*;
import java.security.SecureRandom;
import io.github.hypercar.gate.Proof;
public class HostProof {
    public static void main(String[] args) throws Exception {
        var n = new byte[16]; new SecureRandom().nextBytes(n);
        var proof = new Proof(new BufferedReader(new InputStreamReader(System.in)).readLine(),n);
        try (Socket s = new Socket()) {
            s.connect(new InetSocketAddress(InetAddress.getByName(args[0]),Integer.parseInt(args[1])),3500);
            s.setSoTimeout(3500);
            s.getOutputStream().write(proof.getRequest());
            if (!proof.verify(s.getInputStream(), () -> kotlin.Unit.INSTANCE)) throw new AssertionError();
        }
    }
}
"""
with tempfile.TemporaryDirectory() as folder, concurrent.futures.ThreadPoolExecutor(2) as pool:
    cp = os.pathsep.join(["app/build/tmp/kotlin-classes/debug", str(stdlib),folder])
    f=Path(folder)/"HostProof.java"; f.write_text(java)
    subprocess.run(["javac","-cp",cp,str(f)],check=True)
    for family, host in [(socket.AF_INET,"127.0.0.1"),(socket.AF_INET6,"::1")]:
        with socket.socket(family,socket.SOCK_STREAM) as sock:
            if family == socket.AF_INET6: sock.setsockopt(socket.IPPROTO_IPV6,socket.IPV6_V6ONLY,1)
            sock.bind((host,0)); sock.listen(1)
            code=("%08d" % secrets.randbelow(100_000_000)).encode()
            res = pool.submit(bench_peer.serve, sock, code, 5, 1)
            subprocess.run(["java","-cp",cp,"HostProof",host,str(sock.getsockname()[1])],input=code+b"\n",timeout=10,check=True)
            assert res.result()==1
            print("HOST Kotlin Proof <-> Python listener",family.name, "ACK verified")
