#!/usr/bin/env python3
# DoubleSix. GPL-2.0-or-later, see LICENSE.
"""Self-test of overlay.py: a made-up phone goes through make and apply. Nothing of its owner may be in the overlay. Run: python3 tools/test_overlay.py"""
import contextlib, gzip, io, json, lzma, os, sys, tarfile, tempfile
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import overlay, plistlib

rnd = os.urandom
isp, setfile, app, cache = rnd(40000), rnd(3000), rnd(60000), rnd((1 << 26) + 4096)
gl = cache[1 << 20:(1 << 20) + 20480] + cache[1 << 22:(1 << 22) + 8192]   # a framework taken out of Apple's cache, then patched
gl = gl[:5000] + b"PATCH" + gl[5005:]
deb_app = rnd(50000)   # a program of a Cydia package, and the same one changed for this phone
patched = app[:30000] + b"PATCH" + app[30005:]
stock6 = {"Applications/App.app/App": app, "etc_same": b"same", "private/etc/hosts": b"stock hosts", "gone": b"x", "private/var/mobile/keep.txt": b"apple",
          "System/Library/LaunchDaemons/com.apple.ubd.plist": b"ubd", "System/Library/theirs.txt": b"stock"}
stock10 = {"isp.bin.gz": gzip.compress(isp), "plugin": rnd(5000) + setfile + rnd(5000), "System/Library/Caches/com.apple.dyld/dyld_shared_cache_arm64": cache}
dp = "private/var/lib/dpkg/"
SECRET = b"SECRET-"
mine = {"private/var/mobile/Library/Accounts/Accounts3.sqlite", "private/var/Keychains/keychain-2.db", "private/var/lib/tweak.db", "Library/Tweak.dylib", "private/etc/ssh/key", ".skeuse_backup/x",
        "usr/local/standalone/firmware/Baseband/Mav10/bbticket.der", "usr/lib/unknown.dylib", "usr/lib/libgmalloc.dylib.bak", dp + "info/tweak.postinst", "private/var/mobile/Library/Preferences/com.doublesix.appsize.plist"}
phone = {"Applications/App.app/App": patched, "etc_same": b"same", "private/etc/hosts": SECRET + b"hosts", "System/Library/theirs.txt": SECRET + b"themed",
         "usr/lib/libgmalloc.dylib": b"our loader", "System/Library/MediaCapture/H6ISP/fw.bin": isp, "System/Library/MediaCapture/H6ISP/1.bin": setfile,
         "System/Library/Frameworks/OpenGLE1.framework/OpenGLE1": gl,
         "System/Library/Caches/com.apple.dyld/dyld_shared_cache_arm64": cache[:-9] + b"RUNNING!!", "bin/bash": b"bash" + deb_app, "bin/changed": deb_app[:20000] + b"PATCH" + deb_app[20005:], dp + "info/bash.postinst": b"#!/bin/sh\n# theirs",
         dp + "info/bash.list": b"/.\n/bin\n/bin/bash\n/bin/changed\n/var\n/var/lib/dpkg/parts\n", dp + "info/tweak.list": b"/Library/Tweak.dylib\n/etc/ssh/key\n/var/lib/tweak.db\n/System/Library/theirs.txt\n",
         overlay.SSHD: plistlib.dumps({"Sockets": {"Listeners": {"SockServiceName": "ssh"}}}), dp + "info/openssh.list": b"/Library/LaunchDaemons/com.openssh.sshd.plist\n",
         dp + "status": b"Package: bash\nVersion: 1\n\nPackage: tweak\nVersion: " + SECRET + b"\n", **{m: SECRET + m.encode() for m in mine}}


def tree(root, files):
    for n, d in files.items():
        os.makedirs(os.path.dirname(f"{root}/{n}"), exist_ok=True); open(f"{root}/{n}", "wb").write(d)


def deb(path, control, data):
    out = b"!<arch>\n"
    for name, files, kind in (("debian-binary", None, ""), ("control.tar.gz", control, "gz"), ("data.tar.lzma", data, "")):
        b = io.BytesIO(b"2.0\n" if files is None else b"")
        if files is not None:
            with tarfile.open(fileobj=b, mode="w:" + kind) as o:
                for n, d in files.items():
                    i = tarfile.TarInfo("./" + n); i.size = len(d); o.addfile(i, io.BytesIO(d))
        b = lzma.compress(b.getvalue(), lzma.FORMAT_ALONE) if name.endswith("lzma") else b.getvalue()
        out += b"%-16s%-12d%-6d%-6d%-8s%-10d`\n" % (name.encode(), 0, 0, 0, b"100644", len(b)) + b + b"\n" * (len(b) % 2)
    open(path, "wb").write(out)


with tempfile.TemporaryDirectory() as t:
    os.mkdir(t + "/p"); deb(t + "/p/bash_1_iphoneos-arm.deb", {"postinst": phone[dp + "info/bash.postinst"]}, {"bin/bash": phone["bin/bash"], "bin/changed": deb_app})
    tree(t + "/6", stock6); tree(t + "/10", stock10)
    os.symlink("private/var", t + "/6/var")
    with tarfile.open(t + "/r.tar", "w") as o:
        i = tarfile.TarInfo("./var"); i.type = tarfile.SYMTYPE; i.linkname = "private/var"; o.addfile(i)
        for n, d in phone.items():
            i = tarfile.TarInfo("./" + n.replace("private/etc/ssh", "etc/ssh")); i.size = len(d); i.uid = 7; o.addfile(i, io.BytesIO(d))
        i = tarfile.TarInfo("./" + dp + "parts"); i.type = tarfile.DIRTYPE; i.mode = 0o755; o.addfile(i)
    a = {"root-tar": t + "/r.tar", "ios6": t + "/6", "ios10": t + "/10", "out": t + "/o.tar", "packages": t + "/p", "overlay": t + "/o.tar", "stage": t + "/s", "owners": t + "/own"}
    with contextlib.redirect_stdout(io.StringIO()): overlay.make(a); overlay.apply(a)
    with tarfile.open(t + "/o.tar") as o:
        raw = b"".join(o.extractfile(m).read() for m in o)
    assert SECRET not in raw and not any(m.encode() in raw for m in mine)
    assert isp[:200] not in raw and setfile[:200] not in raw and app[:200] not in raw and cache[:200] not in raw and gl[:200] not in raw and gl[-200:] not in raw   # nothing of Apple's
    assert deb_app[:200] not in raw and b"# theirs" not in raw   # nor of the packages
    got = {os.path.relpath(os.path.join(d, f), t + "/s"): open(os.path.join(d, f), "rb").read() for d, _, fs in os.walk(t + "/s") for f in fs}
    for n in set(phone) - mine - {overlay.SSHD, dp + "info/tweak.list", dp + "status", "private/etc/hosts", "System/Library/theirs.txt", "System/Library/Caches/com.apple.dyld/dyld_shared_cache_arm64"}: assert got[n] == phone[n], n
    assert got["System/Library/Caches/com.apple.dyld/dyld_shared_cache_arm64"] == cache
    assert plistlib.loads(got[overlay.SSHD])["Sockets"]["Listeners"] == {"SockServiceName": "ssh", "SockNodeName": "127.0.0.1"}   # never on Wi-Fi
    assert got["private/etc/hosts"] == b"stock hosts" and got["System/Library/theirs.txt"] == b"stock" and got["private/var/mobile/keep.txt"] == b"apple"
    assert got[dp + "status"] == b"Package: bash\nVersion: 1\n\n" and "gone" not in got and os.readlink(t + "/s/var") == "private/var" and os.path.isdir(t + "/s/" + dp + "parts") and set(overlay.PLISTS) <= set(got)
    own = json.load(open(t + "/own")); assert own["usr/lib/libgmalloc.dylib"][0] == 7 and {n for n in got if n not in own} == {"System/Library/LaunchDaemons/com.apple.ubd.plist"}
    open(t + "/6/etc_same", "w").write("other")   # the wrong firmware is noticed
    with contextlib.redirect_stdout(io.StringIO()):
        try: overlay.apply(a)
        except SystemExit: pass
        else: raise AssertionError("not noticed")
fake = b"\xce\xfa\xed\xfe" + bytes(12) + b"\x01" + bytes(11) + b"\x2a\0\0\0\x10\0\0\0"
assert overlay.apple_built(fake + b"\0\0\x10\0\0\0\0\0") and not overlay.apple_built(fake + bytes(8))
rel = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "release", "overlay.tar")
with tarfile.open(rel) as o:   # what we publish
    E = json.load(o.extractfile("manifest.json"))["entries"]
    assert len({e["p"] for e in E}) == len(E) and not any("ssh_host" in e["p"] for e in E)
    assert b"127.0.0.1" in o.extractfile("blobs/%d" % next(e["blob"] for e in E if e["p"] == overlay.SSHD)).read()
    lists = [e for e in E if e["p"].startswith(dp + "info/") and e["p"].endswith(".list") and "doublesix" not in e["p"]]   # other people's packages: nothing of them is in here
    listed = {overlay.canon(l) for e in lists for l in o.extractfile("blobs/%d" % e["blob"]).read().decode().splitlines()}
    for e in E:
        if e.get("how") == "whole": assert e["p"] not in listed or e["p"] == overlay.SSHD, e["p"]
        if e.get("how") == "whole": assert not overlay.apple_built(o.extractfile("blobs/%d" % e["blob"]).read()), e["p"]
    P = {e["p"]: e for e in E}; text = lambda p: o.extractfile("blobs/%d" % P[p]["blob"]).read().decode(); debs = open(os.path.join(os.path.dirname(rel), "..", "files", "packages.txt")).read()
    for n in ("com.victorlobe.veteris", "com.victorlobe.veterishelper"):   # preinstalled as Cydia would have done it, and every Mac is told where to get it
        s, = [x for x in text(dp + "status").split("\n\n") if x.startswith("Package: %s\n" % n)]; v = s.split("\nVersion: ")[1].split("\n")[0]
        assert "\nStatus: install ok installed\n" in s and "/%s_%s_iphoneos-arm.deb\n" % (n, v) in debs, n
        for l in text(dp + "info/%s.list" % n).split("\n")[1:-1]: assert P[l[1:]].get("src", "package:").startswith("package:"), l
print("overlay tests ok")
