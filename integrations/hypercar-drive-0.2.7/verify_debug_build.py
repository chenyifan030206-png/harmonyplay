#!/usr/bin/env python3
"""Verify the local lab build, its input patch and test reports. Output contains no logs or keys."""
import hashlib
import json
import re
import subprocess
import sys
import xml.etree.ElementTree as ET
import zipfile
from pathlib import Path

PATCH = "hypercar-7cedbc8-linkprobe.patch"
PATCH_SHA = "7b67818e5a3ed37eebc3642cca34c3ab6d4477ae7406993a5b46ddd80ff02fc3"
UPSTREAM = "7cedbc82472d970ce42202c85f46a423f4e27489"
SOURCE_DIGEST = "75bc564a5d4834449feafc92abd52a9177d0ac8de31b65c1b9724d6cdd8607f3"
FOCUS = {
    "session.ParkedSessionTest": 8,
    "session.ScopedControlRouteTest": 7,
    "session.StartupReadinessTest": 12,
    "navigation.AmapNotificationParserTest": 21,
    "navigation.NotificationTripTest": 3,
    "AppLanguageResourcesTest": 1,
}


def require(ok, message):
    if not ok:
        raise SystemExit("check failed: " + message)


def sha(data):
    return hashlib.sha256(data).hexdigest()


def main():
    if len(sys.argv) != 3:
        raise SystemExit("Usage: python3 verify_debug_build.py SOURCE_ROOT ANDROID_BUILD_TOOLS_DIR")
    source, android = (Path(p).resolve() for p in sys.argv[1:])
    expect = Path(__file__).resolve().parent / PATCH
    require(sha(expect.read_bytes()) == PATCH_SHA, "wrong input patch")
    def git(*args):
        return subprocess.check_output(["git", "-C", str(source), *args]).decode().strip()
    require(git("rev-parse", "HEAD") == UPSTREAM, "expected a clean checkout with the patch applied but not committed")
    def inventory(source):
        files = git("ls-tree", "-r", "--name-only", "-z", "HEAD").split("\0")
        files = {name for name in files if name}
        for line in expect.read_text(encoding="utf-8").splitlines():
            if line.startswith("+++ b/"):
                files.add(line[6:])
        # The pinned patch adds and modifies files but deletes none.
        for name in sorted(files):
            require((source / name).is_file() and not (source / name).is_symlink(), "missing or linked input")
        actual = set(git("ls-files", "-co", "--exclude-standard", "-z", "--", "app/src", "rust-core/src").split("\0"))
        require(not (actual - files - {""}), "untracked source inputs")
        digest = sha(b"".join((name + "\0" + sha((source/name).read_bytes()) + "\n").encode() for name in sorted(files)))
        return digest, len(files)
    require(inventory(source) == (SOURCE_DIGEST, 878), "source inventory differs")
    apk = source / "app/build/outputs/apk/debug/app-debug.apk"
    def apk_tool(tool, *args):
        return subprocess.check_output([str(android / tool), *args, str(apk)], text=True)
    package = apk_tool("aapt", "dump", "badging")
    require("name='io.github.harmonyplay.linkprobe.drive' versionCode='20701' versionName='0.2.7.1'" in package,
            "package or version")
    require("native-code: 'arm64-v8a'" in package, "ABI")
    signature = apk_tool("apksigner", "verify", "--verbose", "--print-certs")
    require(re.search(r"Verified using v2 scheme.*: true", signature), "v2 signature")
    native = "arm64-v8a/libhypercar_core.so"
    with zipfile.ZipFile(apk) as z:
        require(z.testzip() is None, "APK CRC")
        require(not any(n.lower().endswith((".keystore", ".p12", ".pfx", ".jks", ".key")) for n in z.namelist()),
                "unexpected key container")
        library = z.read("lib/" + native)
        require(library == (source / "app/src/main/jniLibs" / native).read_bytes(), "packaged core differs from input")
        for ca in ("mfi2-accessory-ca.pem", "mfi3-accessory-ca.pem"):
            resource = "io/github/hypercar/iap2/" + ca
            require(z.read(resource) == (source / "app/src/main/resources" / resource).read_bytes(), "public CA differs")
    files = sorted((source / "app/build/test-results/testDebugUnitTest").glob("TEST-*.xml"))
    suites = {}
    for xml in files:
        report = ET.parse(xml).getroot()
        require(not any(int(report.get(k, "0")) for k in ("errors", "failures", "skipped")), "failed or skipped tests")
        name = report.attrib["name"]
        require(name not in suites, "duplicate suite")
        suites[name] = int(report.attrib["tests"])
    for name, count in FOCUS.items():
        require(suites.get("io.github.hypercar." + name) == count, "check focused test group: " + name)
    require(len(suites) == 269 and sum(suites.values()) == 2823, "expected the complete test inventory at this revision")
    print(json.dumps({"apk": sha(apk.read_bytes()), "bytes": apk.stat().st_size, "core": sha(library),
                      "suites": len(suites), "tests": sum(suites.values()), "focus": sum(FOCUS.values()),
                      "v2_signature": True, "vehicle_verified": False}, indent=2))


if __name__ == "__main__":
    main()
