#!/usr/bin/env python3
# DoubleSix. GPL-2.0-or-later, see LICENSE.
"""Self-test of src/patch_wifi.py. Run: python3 tools/test_wifi.py [WIFID]
Without WIFID: is the patch in release/overlay.tar, and does it change nothing else?
With Apple's /usr/sbin/wifid of iOS 6.1.4 and `pip install unicorn`: also runs the program's own code, before and after the patch, on the beacons of
made-up networks, up to the request it sends to the Wi-Fi driver. Only the system calls are faked."""
import hashlib, json, os, struct, sys, tarfile
D = os.path.dirname(os.path.abspath(__file__)); sys.path[:0] = [D, D + "/../src"]
import overlay, patch_wifi as P

# ------------------------------------------------------------------ the overlay
with tarfile.open(D + "/../release/overlay.tar") as t:
    e, = [x for x in json.load(t.extractfile("manifest.json"))["entries"] if x["p"] == P.PATH]
    assert (e["how"], e["src"], e["s"], e["m"], e["u"], e["g"]) == ("delta", "ios6:" + P.PATH, 645248, 0o755, 0, 0), e
    delta = t.extractfile("blobs/%d" % e["blob"]).read()
SIG = 640528                                                             # where the signature starts
blank = overlay.apply_delta(bytes(e["s"]), delta); at = [i for i, c in enumerate(blank) if c]
spans = [(0x4e158, 0x4e166), (0x4e500, 0x4e51e), (0x536c8, 0x536fa)]       # a difference also carries the few bytes between two changes
assert at and all(i >= SIG or any(a <= i < b for a, b in spans) for i in at), "the patch touches something else"
for va, old, new in P.PATCHES:                                           # every changed byte is there
    for i, (a, b) in enumerate(zip(bytes.fromhex(old), bytes.fromhex(new))): assert a == b or blank[va - 0x1000 + i] == b, hex(va + i)
assert len(delta) < 1000
try: P.patch(b"not wifid"); raise AssertionError
except SystemExit: pass
print("the overlay has the Wi-Fi patch")
if len(sys.argv) < 2: raise SystemExit

# ------------------------------------------------------------------ the program
from unicorn import *
from unicorn.arm_const import *
stock = open(sys.argv[1], "rb").read(); new = P.patch(stock)
assert overlay.apply_delta(stock, delta) == new and hashlib.sha1(new).hexdigest() == e["h"]
R = [UC_ARM_REG_R0, UC_ARM_REG_R1, UC_ARM_REG_R2, UC_ARM_REG_R3]
GOT = {0x8660c: "guard", 0x86610: "alloc", 0x86644: True, 0x86664: "kcb", 0x86668: "vcb", 0x8664c: "acb", 0x86670: False}


class Wifid:
    """CoreFoundation objects are numbers here; what they stand for is in self.obj."""
    def __init__(s, image):
        s.u = u = Uc(UC_ARCH_ARM, UC_MODE_THUMB); s.b = image; s.obj = {}; s.sent = None
        n, q = struct.unpack_from("<I", image, 16)[0], 28
        for _ in range(n):
            c, z = struct.unpack_from("<II", image, q)
            if c == 1:
                va, vs, fo, fs = struct.unpack_from("<4I", image, q + 24)
                if va: u.mem_map(va, vs + 4095 & ~4095); u.mem_write(va, image[fo:fo + fs])
            q += z
        u.mem_map(0x10000000, 0x100000); u.mem_map(0x20000000, 0x10000); u.mem_map(0x30000000, 0x1000)
        u.reg_write(UC_ARM_REG_C1_C0_2, 0xf << 20); u.reg_write(UC_ARM_REG_FPEXC, 1 << 30)   # vector instructions on
        s.true, s.false = s.new(True), s.new(False)
        for i, (p, v) in enumerate(GOT.items()):
            u.mem_write(p, struct.pack("<I", 0x20000000 + 4 * i)); u.mem_write(0x20000000 + 4 * i, struct.pack("<I", s.true if v is True else s.false if v is False else 0x1234))
        u.hook_add(UC_HOOK_CODE, s.stub, begin=0x85a00, end=0x86600)
    def new(s, v): h = 0x40000000 + 16 * len(s.obj); s.obj[h] = v; return h
    def cf(s, v):
        if isinstance(v, bool): return s.true if v else s.false
        if isinstance(v, dict): v = {k: s.cf(x) for k, x in v.items()}
        if isinstance(v, list): v = [s.cf(x) for x in v]
        return s.new(v)
    def key(s, p):
        at, = struct.unpack("<I", s.u.mem_read(p + 8, 4)); r = bytes(s.u.mem_read(at, 64)); return r[:r.index(0)].decode()
    def stub(s, u, pc, size, _):
        a = [u.reg_read(r) for r in R]; r = 0; O = s.obj; f = CALLS[pc]
        if f == "get": r = O[a[0]].get(s.key(a[1]), 0)
        elif f == "set": O[a[0]][s.key(a[1])] = a[2]
        elif f == "dict": r = s.new({})
        elif f == "array": r = s.new([])
        elif f == "append": O[a[0]].append(a[1])
        elif f == "count": r = len(O[a[0]])
        elif f == "at": r = O[a[0]][a[1]]
        elif f == "num":
            w = 2 if a[1] == 2 else 4; u.mem_write(a[2], O[a[0]].to_bytes(w, "little")); r = 1
        elif f == "mknum": r = s.new(int.from_bytes(u.mem_read(a[2], 2 if a[1] == 2 else 4), "little"))
        elif f == "bool": r = int(O[a[0]])
        elif f == "len": r = len(O[a[0]])
        elif f == "bytes": u.mem_write(a[3], O[a[0]][a[1]:a[1] + a[2]])
        elif f == "memset": u.mem_write(a[0], bytes([a[1] & 255]) * a[2]); r = a[0]
        elif f == "ioctl":
            assert a[1] == 0x802069c8; cmd, _, n, p = struct.unpack("<4I", u.mem_read(a[2] + 16, 16)); assert (cmd, n) == (20, 0x1a0)
            s.sent = bytes(u.mem_read(p, n)); u.emu_stop(); return
        else: assert f == "nop", f
        u.reg_write(UC_ARM_REG_R0, r); lr = u.reg_read(UC_ARM_REG_LR); u.reg_write(UC_ARM_REG_PC, lr)
        u.reg_write(UC_ARM_REG_CPSR, u.reg_read(UC_ARM_REG_CPSR) & ~32 | (lr & 1) << 5)
    def call(s, f, *a):
        for r, v in zip(R, (*a, 0, 0, 0, 0)): s.u.reg_write(r, v)
        s.u.reg_write(UC_ARM_REG_SP, 0x100f0000); s.u.reg_write(UC_ARM_REG_LR, 0x30000001); s.u.emu_start(f | 1, 0x30000000, count=200000)
        r = s.u.reg_read(UC_ARM_REG_R0); return r - (1 << 32) if r >> 31 else r
    def join(s, ie, ft):
        """What is sent to the driver for a network with this RSN element: (login, its number in our own element, our element), or the error."""
        net = {"SSID": b"home", **({} if ft is None else {"FT_ENABLED": ft})}; h = s.cf(net); s.u.mem_write(0x10001000, ie)
        assert s.call(0x54c04, 0x10001000, len(ie), h) == 0                # Apple's reader of beacons
        s.u.mem_write(0x10002000, struct.pack("<I", 3) + b"en0".ljust(16, b"\0") + b"\xff" * 0x40)   # the interface: it can do everything
        r = s.call(0x4e7d0, 0x10002000, h); known = s.known(h)
        if s.sent is None: return r, known
        lower, upper = struct.unpack_from("<HH", s.sent, 6); n = struct.unpack_from("<H", s.sent, 0x9c)[0]; own = s.sent[0x9e:0x9e + n]
        assert lower == 1 and own[:2] == bytes([0x30, n - 2]) and n == 22 and own[14:16] == b"\1\0" and own[2:14] == ie[2:14] and own[20:] == b"\0\0", own.hex()
        return (upper, own[19]), known
    def known(s, h): s.call(0x54624, h, 0x10003000); return struct.unpack("<H", s.u.mem_read(0x10003028, 2))[0]


CALLS = {0x85b38: "get", 0x85b10: "set", 0x85b44: "set", 0x85b24: "dict", 0x85a80: "array", 0x85a6c: "append", 0x85a88: "count", 0x85a98: "at", 0x85b88: "num", 0x85b80: "mknum",
         0x85ab8: "bool", 0x85aec: "len", 0x85ae8: "bytes", 0x85e78: "memset", 0x85e38: "ioctl", 0x85bb4: "nop", 0x85da8: "nop"}
def rsn(akms, caps=0, tail=b""):
    b = b"\1\0\0\x0f\xac\4\1\0\0\x0f\xac\4" + struct.pack("<H", len(akms)) + b"".join(b"\0\x0f\xac" + bytes([a]) for a in akms) + struct.pack("<H", caps) + tail
    return bytes([0x30, len(b)]) + b
UPPER = {1: 4, 2: 8, 3: 0x80, 4: 0x10}   # the driver's word for each login
NONE, UNKNOWN = -3900, 0xffff
fixed = 0
for name, akms, caps, ft, want in (
        ("WPA2", [2], 0, None, 2), ("WPA2, optional PMF", [2], 0x80, None, 2), ("WPA2/WPA3", [2, 8], 0x80, None, 2), ("WPA3/WPA2", [8, 2], 0x80, None, 2),
        ("WPA2/SHA-256/WPA3", [2, 6, 8], 0x80, None, 2), ("WPA2/WPA3, 802.11r", [2, 4, 8, 9], 0x80, True, 4), ("the same, 802.11r off", [2, 4, 8, 9], 0x80, False, 2),
        ("WPA2/WPA3 with the new WPA3", [2, 8, 24], 0x80, None, 2), ("WPA2, 802.11r", [2, 4], 0, True, 4), ("the same, 802.11r off", [2, 4], 0, None, 2),
        ("Enterprise", [1], 0, None, 1), ("Enterprise, SHA-256", [1, 5], 0x80, None, 1), ("Enterprise, 802.11r", [1, 3], 0, True, 3), ("the same, 802.11r off", [1, 3], 0, False, 1),
        ("WPA3 only", [8], 0xc0, None, None), ("WPA3 only, 802.11r", [8, 9], 0xc0, True, None), ("SHA-256 only", [6], 0xc0, None, None)):
    ie = rsn(akms, caps); (a, ka), (b, kb) = Wifid(stock).join(ie, ft), Wifid(new).join(ie, ft); good = (UPPER[want], want) if want else NONE
    top = max([x for x in akms if x < 5], default=0); assert kb == UPPER.get(top, UNKNOWN), (name, kb)
    assert b == good, (name, b, good); assert a != b or max(akms) < 5 or not want, (name, a)
    if max(akms) < 5: assert ka == kb and (a == b or ft is not True), (name, a, b)       # older networks: as before
    fixed += a != b; show = lambda v: "error %d" % v if isinstance(v, int) else "driver %#x, network %d" % v
    print("%-30s %-14s before: %-24s now: %s" % (name, akms, show(a), show(b)))
print("Wi-Fi patch ok, %d kinds of network changed" % fixed)
