#!/usr/bin/env python3
# Skeuse - iOS 6.1.4 on iPhone SE (1st gen, A9).
# Copyright (C) 2026  KiwiOnGit
# GPL-2.0-or-later, see LICENSE.
"""DoubleSix overlay (from Skeuse): the DoubleSix system image as a difference against Apple's own firmware.

The image is stock iOS 6.1.4 (10B350) plus files taken from iOS 10.2.1 (14D27) plus DoubleSix's own files. The overlay
only holds the last part: a file that equals one in iOS 10.2.1 is a reference, a patched Apple file is a binary delta
against the copy you already have.

  overlay.py make  --root-tar R --ios6 DIR --ios10 DIR --packages DIR --out overlay.tar     (ios6 mounted with owners on)
  overlay.py apply --overlay overlay.tar --ios6 DIR --ios10 DIR --packages DIR --stage DIR --owners owners.json
  overlay.py kernel-make  --stock STOCK.raw --patched PATCHED.raw --out kernel.delta
  overlay.py kernel-apply --stock STOCK.raw --delta kernel.delta --out PATCHED.raw

--ios6 / --ios10: the root filesystems, mounted (for apply without owners, so that every file can be read). `apply` fills --stage with iOS 6.1.4 plus the overlay
and writes the owners tools/build_flash_image.py needs (--owners)."""
import collections
import gzip
import hashlib
import io
import json
import os
import plistlib
import re
import shutil
import stat
import struct
import sys
import tarfile

STOCK_JUNK = (".DS_Store", ".fseventsd", ".Trashes", ".Spotlight-V100", ".TemporaryItems", ".file")


def sha1(b):
    return hashlib.sha1(b).hexdigest()


def norm(n):
    while n.startswith("./"):
        n = n[2:]
    return n.strip("/")


def read(path):
    with open(path, "rb") as f:
        return f.read()


def packages(folder):
    """Cydia packages (.deb) as downloaded: ({sha1: file}, {path on the phone: sha1}). Read in memory: a Mac's disk does not tell "a" from "A"."""
    files, paths = {}, {}
    for deb in sorted(os.listdir(folder)):
        if not deb.endswith(".deb"):
            continue
        b, o = read(os.path.join(folder, deb)), 8
        while o < len(b):
            name, size = b[o:o + 16].decode().strip(" /"), int(b[o + 48:o + 58])
            if ".tar" in name:
                with tarfile.open(fileobj=io.BytesIO(b[o + 60:o + 60 + size])) as t:
                    for m in t:
                        if m.isreg():
                            d = t.extractfile(m).read()
                            files[sha1(d)] = d
                            paths[DPKG + "info/" + deb.split("_")[0] + "." + norm(m.name) if name.startswith("control") else canon(m.name)] = sha1(d)
            o += 60 + size + size % 2
    return files, paths


def read_src(roots, src, ranges=None):
    """"ios10:path" -> the file's bytes, or those ranges of it; Apple's .gz files are used unpacked. "package:sha1" is a file of a Cydia package"""
    root, rel = src.split(":", 1)
    if root == "package":
        return roots[root][rel]
    if ranges:
        with open(os.path.join(roots[root], rel), "rb") as f:
            out = b""
            for o, n in ranges:
                f.seek(o)
                out += f.read(n)
            return out
    b = read(os.path.join(roots[root], rel))
    return gzip.decompress(b) if rel.endswith(".gz") and b[:2] == b"\x1f\x8b" else b


# ------------------------------------------------------------------ deltas
def runs_delta(src, dst):
    """Same-size files: [(offset, bytes)] where they differ."""
    out = []
    n = len(dst)
    step = 1 << 10   # small, so that a patch carries little of Apple's bytes around it
    i = 0
    while i < n:
        j = min(i + step, n)
        if src[i:j] != dst[i:j]:
            a = i
            while a < j and src[a] == dst[a]:
                a += 1
            b = j
            while b > a and src[b - 1] == dst[b - 1]:
                b -= 1
            if out and a - (out[-1][0] + len(out[-1][1])) < 16:
                o, d = out.pop()
                out.append((o, d + dst[o + len(d):b]))
            else:
                out.append((a, dst[a:b]))
        i = j
    return out


def pack_runs(runs):
    return b"SKR1" + b"".join(struct.pack("<QI", o, len(d)) + d for o, d in runs)


def apply_runs(src, blob):
    out = bytearray(src)
    p = 4
    while p < len(blob):
        o, n = struct.unpack_from("<QI", blob, p)
        p += 12
        out[o:o + n] = blob[p:p + n]
        p += n
    return bytes(out)


def zstd_delta(src, dst):
    import zstandard
    d = zstandard.ZstdCompressionDict(src, dict_type=zstandard.DICT_TYPE_RAWCONTENT)
    params = zstandard.ZstdCompressionParameters.from_level(19, source_size=len(dst), dict_size=len(src), window_log=27, enable_ldm=True)
    return b"SKZ1" + zstandard.ZstdCompressor(compression_params=params, dict_data=d).compress(dst)


def apply_zstd(src, blob):
    import zstandard
    d = zstandard.ZstdCompressionDict(src, dict_type=zstandard.DICT_TYPE_RAWCONTENT)
    return zstandard.ZstdDecompressor(dict_data=d, max_window_size=1 << 31).decompress(blob[4:], max_output_size=1 << 31)


def make_delta(src, dst):
    if len(src) == len(dst):
        r = runs_delta(src, dst)
        if sum(len(d) for _, d in r) < len(dst) // 4:
            return pack_runs(r)
    return zstd_delta(src, dst)


def apply_delta(src, blob):
    return apply_runs(src, blob) if blob[:4] == b"SKR1" else apply_zstd(src, blob)


# ------------------------------------------------------------------ source discovery
class Index:
    """Hash index of one Apple tree, and a search for the file a patched copy came from."""

    def __init__(self, root, label):
        self.root, self.label = root, label
        self.hashes = {}
        self.files = []
        self.blocks = {}
        self.big = {}   # shared cache -> {block: offset}
        for dp, dn, fn in os.walk(root):
            for n in fn:
                p = os.path.join(dp, n)
                try:
                    if os.path.islink(p) or not os.path.isfile(p):
                        continue
                    b = read(p)
                except OSError:
                    continue
                rel = os.path.relpath(p, root)
                if rel.endswith(".gz") and b[:2] == b"\x1f\x8b":
                    b = gzip.decompress(b)
                self.hashes.setdefault(sha1(b), rel)
                self.files.append((rel, len(b)))
                big = len(b) >= 1 << 26
                for i, h in self.parts(b):
                    self.big.setdefault(rel, {}).setdefault(h, i) if big else self.blocks.setdefault(h, rel)

    @staticmethod
    def parts(b):
        return ((i, hash(x)) for i, x in ((i, b[i:i + 1024]) for i in range(0, len(b) - 1023, 1024)) if len(set(x)) > 32)

    def find_source(self, data, name):
        """The file a patched copy came from: the same path, or the one that shares most of its 1 KB blocks"""
        name = SAME_AS.get(name, name)
        if any(rel == name for rel, size in self.files):
            return name
        mine = [h for i, h in self.parts(data)]
        hits = collections.Counter(self.blocks[h] for h in mine if h in self.blocks).most_common(1)
        return hits[0][0] if hits and hits[0][1] * 5 >= len(mine) else None

    def find_ranges(self, data):
        """The parts of a shared cache a framework was taken out of: (cache, [[offset, length]])"""
        mine = list(self.parts(data))
        rel, at = max(((rel, [(i, c[h]) for i, h in mine if h in c]) for rel, c in self.big.items()), key=lambda x: len(x[1]), default=("", []))
        if not at or len(at) * 10 < len(data) // 1024:
            return None
        out = []
        for i, o in at:
            if out and out[-1][2] == o - i:   # the same stretch goes on, with patched places in it
                out[-1][1] = i + 1024 - out[-1][0]
            else:
                out.append([i, 1024, o - i])
        return rel, [[i + d, n] for i, n, d in out]


# ------------------------------------------------------------------ make
# Only what is named here goes into the overlay. The phone it comes from is somebody's own: everything else on it is theirs.
KEEP_PKGS = frozenset("""apt7-key apt7-lib base bash bzip2 com.doublesix.appsize com.saurik.substrate.safemode com.victorlobe.veteris com.victorlobe.veterishelper coreutils-bin cydia cydia-lproj
    darwintools debianutils diffutils dpkg findutils firmware-sbin gnupg grep gzip lzma mobilesubstrate ncurses openssh openssl org.thebigboss.repo.icons pam
    pam-modules preferenceloader readline sed shell-cmds system-cmds tar uikittools""".split())
OURS = re.compile("(" + "|".join((
    r"\.cydia_no_stash", r"Library/Audio/Tunings/N61", r"Library/Wallpaper/iPhone/default-667h-375w@2x\.png",
    r"System/Library/CoreServices/SpringBoard\.app/([^/]*-667h-375w@2x(~iphone)?\.png|N61(AP|DEV)\.plist|default~(iphone|n)\.plist|iPhone7,2\.plist)",
    r"System/Library/DoubleSixGL(/.*)?", r"System/Library/Extensions/(AGXMetalA8|AppleMetalGLRenderer)\.bundle(/.*)?",
    r"System/Library/Frameworks/(Metal|OpenGLE1)\.framework(/.*)?", r"System/Library/Frameworks/(MediaToolbox|OpenGLES)\.framework/.*",
    r"System/Library/LaunchDaemons/com\.(doublesix\.oscar|saurik\.Cydia\.Startup|skeuse\.(mtlcd|substrate|vtd))\.plist",
    r"System/Library/MediaCapture/H6ISP(/.*|\.mediacapture)?", r"System/Library/PrivateFrameworks/(AGXCompilerCore|GPUCompiler|IOAccelerat10)\.framework(/.*)?",
    r"private/etc/apt/apt\.conf\.d/99skeuse-substrate", r"private/etc/bluetool(/.*)?", r"sbin/launchd\.real",
    r"usr/lib/(doublesix_(appport|ble)|libSkeuSE(BTFix|Compat)|libgmalloc|libgpsbridge|skeuse_(cfgdbg|geod|pdfix|sbstack|tweaks|vsyncfill))\.dylib|usr/lib/dyld64",
    r"usr/libexec/(doublesix_(fbhold|oscar)|skeuse_(mtlcd|vtd|wifiloader))", r"usr/sbin/skeuse_patch_substrate",
    r"usr/share/firmware/(multitouch|wifi)(/.*)?", r"usr/standalone/firmware(/oscar(/.*)?)?")) + ")")
# made on the user's own Mac (n61.py linen), or left as Apple ships it
SKIP = re.compile(r".*/(BulletinListLinen|FolderSwitcherBG)-667h[^/]*|.*/Assistant\.uibundle/[^/]*-667h@2x~iphone\.png|private/etc/hosts|.*\.bak")
# straight from iOS 10. Not read from the phone: a running phone shows its own changes in memory as if they were in this file
FROM10 = {"System/Library/Caches/com.apple.dyld/dyld_shared_cache_arm64": (0, 80, 0o644)}
# Apple's libraries that were changed too much to be recognised: where their parts are in the iOS 10 cache
CACHED = {"System/Library/PrivateFrameworks/" + n: r for n, r in (
    ("IOAccelerat10.framework/IOAccelerat10", [[50606080, 20480], [492261376, 12], [506858944, 248], [450764800, 772]]),
    ("GPUCompiler.framework/libmetal_timestamp.dylib", [[50966528, 4096]]))}
SAME_AS = {"System/Library/CoreServices/SpringBoard.app/%s.plist" % n: "System/Library/CoreServices/SpringBoard.app/N41AP.plist" for n in ("N61AP", "default~iphone", "default~n")}
PLISTS = {   # settings iOS 6 needs on this phone: no Setup, tweaks in backboardd, no software update
    "private/var/mobile/Library/Preferences/com.apple.purplebuddy.plist": (501, {"AssistantPresented": True, "SetupDone": True, "SetupFinishedAllSteps": True, "SetupVersion": 3}),
    "private/var/mobile/Library/Preferences/com.apple.backboardd.plist": (501, {"BKGuardMallocAlways": True}),
    "private/var/db/launchd.db/com.apple.launchd/overrides.plist": (0, {"com.apple." + j: {"Disabled": True} for j in (
        "mobile.softwareupdated", "softwareupdateservicesd", "OTATaskingAgent", "OTACrashCopier")}),
}
DPKG = "private/var/lib/dpkg/"
SSHD = "Library/LaunchDaemons/com.openssh.sshd.plist"


def canon(p):
    p = norm(p.strip())
    return "private/" + p if p.startswith(("etc/", "var/", "tmp/")) else p   # not the links /etc, /var and /tmp themselves


def apple_built(b):
    """A program made by Apple's build system: it carries its source version, ours have none"""
    if b[:4] not in (b"\xce\xfa\xed\xfe", b"\xcf\xfa\xed\xfe"):
        return False
    o = 28 if b[0] == 0xce else 32
    for _ in range(struct.unpack_from("<I", b, 16)[0]):
        cmd, size = struct.unpack_from("<II", b, o)
        if cmd == 0x2a and any(b[o + 8:o + 16]):
            return True
        o += size
    return False


def make(a):
    ios6 = a["ios6"]   # mounted with owners on
    trees = [("ios10", Index(a["ios10"], "ios10")), ("ios6", Index(ios6, "ios6"))]
    print("indexed Apple's files", flush=True)
    theirs_too, at = packages(a["packages"])
    roots = {"ios10": a["ios10"], "ios6": ios6, "package": theirs_too}
    t = tarfile.open(a["root-tar"], ignore_zeros=True)   # two archives in a row
    members = {}
    for m in t:
        if norm(m.name):
            members.setdefault(canon(m.name), m)
    keep, theirs = set(), set()
    for n, m in members.items():
        if n.startswith(DPKG + "info/") and n.endswith(".list"):
            names = {canon(l) for l in t.extractfile(m).read().decode().splitlines()}
            (keep if n[len(DPKG + "info/"):-5] in KEEP_PKGS else theirs).update(names)
    in_stock = lambda n: os.path.lexists(os.path.join(ios6, n))

    def wanted(n):
        if n.startswith(DPKG + "info/"):
            return n[len(DPKG + "info/"):].rsplit(".", 1)[0] in KEEP_PKGS
        if n.startswith("private/var/"):
            return n in keep or n in ("private/var/lib", "private/var/cache", DPKG + "status", DPKG + "available")
        if SKIP.fullmatch(n):
            return False
        return n in keep or bool(OURS.fullmatch(n)) or (in_stock(n) and n not in theirs)

    entries, blobs, whole, kept, stats = [], [], [], set(), {}

    def classify(n, data, e):
        h = e["h"] = sha1(data)
        e["s"] = len(data)
        sp = os.path.join(ios6, n)
        if os.path.isfile(sp) and not os.path.islink(sp):
            try:
                b = read(sp)
            except OSError:   # root's own file: apply checks it
                b = data if os.path.getsize(sp) == len(data) else b""
            if sha1(b) == h:
                e["how"] = "same"
                return "same"
        if h in theirs_too:   # other people's programs are not shipped: every Mac downloads them where they come from
            e["how"], e["src"] = "copy", "package:" + h
            return "copy"
        if n in at and n != SSHD:
            blobs.append(make_delta(theirs_too[at[n]], data))
            e["how"], e["src"], e["blob"] = "delta", "package:" + at[n], len(blobs) - 1
            return "delta"
        if os.path.isfile(sp) and not os.path.islink(sp):
            if b and len(data) >= 512:
                blobs.append(make_delta(b, data))
                e["how"], e["src"], e["blob"] = "delta", "ios6:" + n, len(blobs) - 1
                return "delta6"
        for label, ix in trees:
            if h in ix.hashes:
                e["how"], e["src"] = "copy", label + ":" + ix.hashes[h]
                return "copy"
        if n in CACHED:
            e["src"], e["ranges"] = "ios10:System/Library/Caches/com.apple.dyld/dyld_shared_cache_armv7s", CACHED[n]
            blobs.append(make_delta(read_src(roots, e["src"], e["ranges"]), data))
            e["how"], e["blob"] = "delta", len(blobs) - 1
            return "delta"
        if len(data) >= 512:
            for label, ix in trees:
                r = ix.find_source(data, n)
                c = None if r else ix.find_ranges(data)
                if c:
                    e["src"], e["ranges"] = label + ":" + c[0], c[1]
                    blobs.append(make_delta(read_src(roots, e["src"], c[1]), data))
                    e["how"], e["blob"] = "delta", len(blobs) - 1
                    print("  derived", n, "<-", label, c[0], len(c[1]), "parts", len(blobs[-1]), flush=True)
                    return "delta"
                if r:
                    blobs.append(make_delta(read_src(roots, label + ":" + r), data))
                    e["how"], e["src"], e["blob"] = "delta", label + ":" + r, len(blobs) - 1
                    print("  derived", n, "<-", label, r, len(blobs[-1]), flush=True)
                    return "delta"
        if apple_built(data):
            raise SystemExit("%s is Apple's and would be shipped whole: add it to CACHED" % n)
        blobs.append(data)
        e["how"], e["blob"] = "whole", len(blobs) - 1
        whole.append((n, data, e))
        return "whole"

    def put(n, m, data=None):
        e = {"p": n, "u": m.uid, "g": m.gid, "m": m.mode, "mt": int(m.mtime), "t": "d" if m.isdir() else "l" if m.issym() else "h" if m.islnk() else "f"}
        if e["t"] == "l":
            e["l"] = m.linkname
        elif e["t"] == "h":
            e["l"] = canon(m.linkname)
        elif e["t"] == "f":
            how = classify(n, data, e)
            stats[how] = stats.get(how, 0) + 1
        entries.append(e)
        kept.add(n)

    left = []
    for n, (u, g, mode) in FROM10.items():
        b = read(os.path.join(a["ios10"], n))
        entries.append({"p": n, "u": u, "g": g, "m": mode, "t": "f", "how": "copy", "src": "ios10:" + n, "h": sha1(b), "s": len(b)})
        kept.add(n)
        members.pop(n, None)
    for n, m in members.items():
        if not wanted(n):
            left.append(n)
            continue
        if not (m.isreg() or m.isdir() or m.issym() or m.islnk()):
            continue
        data = t.extractfile(m).read() if m.isreg() else None
        if n == DPKG + "status":
            data = b"\n\n".join(s for s in data.strip().split(b"\n\n") if re.search(rb"^Package: (.*)$", s, re.M).group(1).decode() in KEEP_PKGS) + b"\n\n"
        if n == SSHD:   # only over USB: everyone knows the default password
            d = plistlib.loads(data)
            d["Sockets"]["Listeners"]["SockNodeName"] = "127.0.0.1"
            data = plistlib.dumps(d)
        put(n, m, data)
    if SSHD not in kept:
        raise SystemExit("OpenSSH is missing: install it on the phone from Cydia first")   # step 6 needs it
    for n, (u, d) in PLISTS.items():
        ti = tarfile.TarInfo(n)
        ti.uid = ti.gid = u
        ti.mode = 0o600
        put(n, ti, plistlib.dumps(d, fmt=plistlib.FMT_BINARY))
    for e in entries:
        if e["t"] == "h" and e["l"] not in kept:
            raise SystemExit("hard link to a file that is left out: %s -> %s" % (e["p"], e["l"]))

    # files Apple ships inside another file
    small = [w for w in whole if len(w[1]) >= 1024 and OURS.fullmatch(w[0]) and w[1][:4] not in (b"\xca\xfe\xba\xbe", b"\xce\xfa\xed\xfe", b"\xcf\xfa\xed\xfe")]   # programs are ours
    for label, ix in trees:
        for rel, size in ix.files:
            if not small or size > 1 << 26:
                continue
            b = None
            for w in list(small):
                if size > len(w[1]):
                    b = b or read_src(roots, label + ":" + rel)
                    o = b.find(w[1])
                    if o >= 0:
                        blobs[w[2]["blob"]] = b""
                        w[2].update(how="slice", src=label + ":" + rel, off=o)
                        whole.remove(w)
                        small.remove(w)

    # Apple's own files that stay as they are, and those the phone does not have any more
    deletes = []
    for dp, dn, fn in os.walk(ios6):
        rel = os.path.relpath(dp, ios6)
        for x in dn + fn:
            n = x if rel == "." else os.path.join(rel, x)
            if n in kept or n.split("/")[0] in STOCK_JUNK:
                continue
            p = os.path.join(ios6, n)
            st = os.lstat(p)
            if n.startswith("private/var/") or n in members:   # not taken from the phone: stays Apple's
                e = {"p": n, "u": st.st_uid, "g": st.st_gid, "m": stat.S_IMODE(st.st_mode)}
                if stat.S_ISDIR(st.st_mode):
                    e["t"] = "d"
                elif stat.S_ISLNK(st.st_mode):
                    e.update(t="l", l=os.readlink(p))
                else:
                    e.update(t="f", how="same", h=sha1(read(p)))
                entries.append(e)
            elif not stat.S_ISDIR(st.st_mode) and n != "System/Library/LaunchDaemons/com.apple.ubd.plist":   # build_flash_image.py parks it
                deletes.append(n)
    print("left out:", *sorted(n for n in left if n not in theirs and not n.startswith("private/var/")), sep="\n  ")
    print("deleted from Apple's:", *sorted(deletes), sep="\n  ")
    print("shipped whole:", *sorted("%d %s" % (len(d), n) for n, d, e in whole), sep="\n  ")
    mb = json.dumps({"version": 2, "base": {"ios6": "10B350", "ios10": "14D27"}, "entries": entries, "deletes": sorted(deletes)}).encode()
    with tarfile.open(a["out"], "w:gz", compresslevel=6) as o:
        for name, b in [("manifest.json", mb)] + [("blobs/%d" % i, b) for i, b in enumerate(blobs)]:
            ti = tarfile.TarInfo(name)
            ti.size = len(b)
            o.addfile(ti, io.BytesIO(b))
    print(json.dumps(stats), "entries", len(entries), "deletes", len(deletes), "overlay", os.path.getsize(a["out"]))


def load(path):
    """A finished overlay: its manifest, and its blobs by name. For the scripts in src/ that add to it"""
    with tarfile.open(path) as t:
        files = {m.name: t.extractfile(m).read() for m in t}
    return json.loads(files.pop("manifest.json")), files


def save(path, man, files):
    with open(path + ".new", "wb") as f, gzip.GzipFile("", "wb", 6, f, 0) as z, tarfile.open(fileobj=z, mode="w") as o:
        for name, b in [("manifest.json", json.dumps(man).encode()), *files.items()]:
            ti = tarfile.TarInfo(name)
            ti.size = len(b)
            o.addfile(ti, io.BytesIO(b))
    os.replace(path + ".new", path)


# ------------------------------------------------------------------ apply
def _copytree(src, dst):
    v = os.statvfs(src); size = (v.f_blocks - v.f_bfree) * v.f_frsize; have = shown = 0
    for dp, dn, fn in os.walk(src):
        rel = os.path.relpath(dp, src)
        d = dst if rel == "." else os.path.join(dst, rel)
        os.makedirs(d, exist_ok=True)
        for n in list(dn):
            p = os.path.join(dp, n)
            if os.path.islink(p):
                dn.remove(n)
                fn.append(n)
        for n in fn:
            s, t = os.path.join(dp, n), os.path.join(d, n)
            try:
                if os.path.islink(s):
                    os.symlink(os.readlink(s), t)
                elif stat.S_ISREG(os.lstat(s).st_mode):
                    shutil.copyfile(s, t)
                    os.chmod(t, stat.S_IMODE(os.lstat(s).st_mode) | 0o200)
                    have += os.path.getsize(t)
                    if have >> 20 > shown:
                        shown = have >> 20
                        print(f"\rcopying ios6_rootfs.dmg: {min(have, size) >> 20} of {size >> 20} MB", end="", flush=True)   # a disk image can hold a little less or more than its files
            except OSError:
                pass   # unreadable root-only file; the overlay carries its own copy
        try:
            os.chmod(d, 0o755)
        except OSError:
            pass


def apply(a):
    ios6, ios10, stage, owners_out = a["ios6"], a["ios10"], a["stage"], a["owners"]
    if os.path.exists(stage):
        shutil.rmtree(stage)
    _copytree(ios6, stage)
    print()
    t = tarfile.open(a["overlay"])
    man = json.load(t.extractfile("manifest.json"))
    roots = {"ios10": ios10, "ios6": ios6, "package": packages(a["packages"])[0]}
    blobs = {}
    for m in t:
        if m.name.startswith("blobs/"):
            blobs[int(m.name[6:])] = t.extractfile(m).read()
    for r in man["deletes"]:
        p = os.path.join(stage, r)
        if os.path.lexists(p):
            os.remove(p)
    owners = {}
    for i, e in enumerate(man["entries"], 1):
        if i % 500 == 0 or i == len(man["entries"]):
            print(f"\rapplying overlay.tar: {i} of {len(man['entries'])}", end="", flush=True)
        p = os.path.join(stage, e["p"])
        k = e["t"]
        if k == "d":
            os.makedirs(p, exist_ok=True)
            os.chmod(p, 0o755)
            fmt = stat.S_IFDIR
        elif k == "l":
            os.makedirs(os.path.dirname(p), exist_ok=True)
            if os.path.lexists(p):
                os.remove(p) if not os.path.isdir(p) or os.path.islink(p) else shutil.rmtree(p)
            os.symlink(e["l"], p)
            fmt = stat.S_IFLNK
        elif k == "h":
            os.makedirs(os.path.dirname(p), exist_ok=True)
            if os.path.lexists(p):
                os.remove(p)
            os.link(os.path.join(stage, e["l"]), p)
            fmt = stat.S_IFREG
        else:
            os.makedirs(os.path.dirname(p), exist_ok=True)
            how = e["how"]
            if how == "same":
                if not os.path.isfile(p) or sha1(read(p)) != e["h"]:
                    raise SystemExit("this file of Apple's iOS 6 is missing, unreadable or different: " + e["p"])
            else:
                if how == "whole":
                    data = blobs[e["blob"]]
                else:
                    src = read_src(roots, e["src"], e.get("ranges"))
                    data = src if how == "copy" else src[e["off"]:e["off"] + e["s"]] if how == "slice" else apply_delta(src, blobs[e["blob"]])
                if sha1(data) != e["h"]:
                    raise SystemExit("checksum mismatch rebuilding " + e["p"] + " (is this the right iOS firmware?)")
                if os.path.lexists(p):
                    os.remove(p)
                with open(p, "wb") as f:
                    f.write(data)
            os.chmod(p, (e["m"] & 0o7777) | 0o200)
            fmt = stat.S_IFREG
        owners[e["p"]] = [e["u"], e["g"], e["m"] & 0o7777, fmt]
    print()
    json.dump(owners, open(owners_out, "w"))
    print("overlay applied:", len(man["entries"]), "entries,", len(man["deletes"]), "removed")


def kernel_make(a):
    s, p = read(a["stock"]), read(a["patched"])
    assert len(s) == len(p), "kernel sizes differ"
    open(a["out"], "wb").write(pack_runs(runs_delta(s, p)) + b"")
    print("kernel delta", os.path.getsize(a["out"]))


def kernel_apply(a):
    out = apply_runs(read(a["stock"]), read(a["delta"]))
    open(a["out"], "wb").write(out)


def main():
    if len(sys.argv) < 2:
        raise SystemExit(__doc__)
    cmd = sys.argv[1]
    a = {}
    k = sys.argv[2:]
    for i in range(0, len(k), 2):
        a[k[i].lstrip("-")] = k[i + 1]
    {"make": make, "apply": apply, "kernel-make": kernel_make, "kernel-apply": kernel_apply}[cmd](a)


if __name__ == "__main__":
    main()
