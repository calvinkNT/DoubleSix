#!/usr/bin/env python3
# From DoubleSix. GPL-2.0-or-later, see LICENSE.
"""Runs the finished tweak inside Apple's own Wi-Fi service, in an emulator: python3 tests/test_wifid.py WiFiFix.dylib WIFID [WIFID ...]
Needs `pip install unicorn capstone`. WIFID is /usr/sbin/wifid from Apple's firmware of iOS 6 or 7, 32-bit or 64-bit; it is not in this repository.
The tweak finds its way into the program by itself; then the program reads the beacons of made-up networks and asks the Wi-Fi driver to join. Only system calls are faked."""
import struct, sys
from capstone import CS_ARCH_ARM, CS_ARCH_ARM64, CS_MODE_ARM, CS_MODE_THUMB, Cs
from unicorn import *
from unicorn.arm64_const import *
from unicorn.arm_const import *
TWEAK, FN, CELL, HEAP, STACK, STOP = 0x50000000, 0x60000000, 0x61000000, 0x62000000, 0x63000000, 0x64000000


class Image:
    """What the test needs of a Mach-O file."""
    def __init__(s, b, arm64=None):
        if b[:4] == b"\xca\xfe\xba\xbe":      # both kinds in one file
            f = [struct.unpack_from(">5I", b, 8 + 20 * k) for k in range(struct.unpack_from(">I", b, 4)[0])]; _, _, o, n, _ = next(x for x in f if (x[0] >> 24 == 1) == arm64); b = b[o:o + n]
        s.b = b; s.w = w = struct.unpack_from("<I", b)[0] == 0xfeedfacf; s.segs, s.sects, s.starts, s.rebases, s.binds = [], [], [], [], []; n, q = struct.unpack_from("<I", b, 16)[0], 32 if w else 28
        for _ in range(n):
            c, z = struct.unpack_from("<II", b, q)
            if c == (0x19 if w else 1):
                s.segs.append(struct.unpack_from("<4Q" if w else "<4I", b, q + 24)); h, step = (q + 72, 80) if w else (q + 56, 68)
                for k in range(struct.unpack_from("<I", b, q + (64 if w else 48))[0]):
                    x = h + step * k; v = struct.unpack_from("<QQ8I" if w else "<9I", b, x + 32); s.sects.append((b[x:x + 16].rstrip(b"\0").decode(), v[0], v[1], v[2], v[6] & 255, v[7]))   # name, address, size, offset, kind, first indirect symbol
            if c == 2: sy = struct.unpack_from("<4I", b, q + 8)
            if c == 0xb: ind = struct.unpack_from("<I", b, q + 56)[0]
            if c == 0x26:
                p, e = struct.unpack_from("<II", b, q + 8); a = next(x[0] for x in s.segs if x[2] == 0 and x[3])
                for d in s.ulebs(p, p + e):
                    if not d: break
                    a += d; s.starts.append(a & ~1)
            if c in (0x22, 0x80000022): info = struct.unpack_from("<10I", b, q + 8)
            q += z
        def name(i): o = sy[2] + struct.unpack_from("<I", b, sy[0] + (16 if w else 12) * i)[0]; return b[o:b.index(0, o)].decode()
        s.size = 8 if w else 4; s.pointers = {}
        for _, a, z, _, t, first in s.sects:
            if t in (6, 7):
                for k in range(z // s.size):
                    i = struct.unpack_from("<I", b, ind + 4 * (first + k))[0]
                    if i < sy[1]: s.pointers[a + k * s.size] = name(i)
        s.slides = list(s.rebase(info[0], info[0] + info[1]))
    def ulebs(s, p, e):
        while p < e:
            v = k = 0
            while True:
                c = s.b[p]; p += 1; v |= (c & 127) << k; k += 7
                if c < 128: break
            yield v
    def rebase(s, p, e):
        def u():
            nonlocal p; v = k = 0
            while True:
                c = s.b[p]; p += 1; v |= (c & 127) << k; k += 7
                if c < 128: return v
        a = 0
        while p < e:
            o, i = s.b[p] & 0xf0, s.b[p] & 15; p += 1
            if o == 0: break
            elif o == 0x20: a = s.segs[i][0] + u()
            elif o == 0x30: a += u()
            elif o == 0x40: a += i * s.size
            elif o >= 0x50:
                n, skip = (i, 0) if o == 0x50 else (u(), 0) if o == 0x60 else (1, u()) if o == 0x70 else (u(), u())
                for _ in range(n): yield a; a += s.size + skip
    def constants(s):      # the program's constant strings: address -> text
        _, a, z, o, _, _ = next(x for x in s.sects if x[0] == "__cfstring"); r = {}
        for k in range(0, z, 4 * s.size):
            p, n = struct.unpack_from("<2Q" if s.w else "<2I", s.b, o + k + 2 * s.size); _, x, _, f, _, _ = next(x for x in s.sects if x[1] <= p < x[1] + x[2]); r[a + k] = s.b[p - x + f:p - x + f + n].decode("latin1")
        return r
    def users(s):          # function -> the constant strings that it names
        _, a, z, o, _, _ = next(x for x in s.sects if x[0] == "__text"); md = Cs(CS_ARCH_ARM64, CS_MODE_ARM) if s.w else Cs(CS_ARCH_ARM, CS_MODE_THUMB); md.skipdata = True; const = s.constants(); reg = {}; r = {}; starts = iter(s.starts + [1 << 62]); cur, nxt = None, next(starts)
        num = lambda t: int(t.lstrip("#"), 0)
        for i in md.disasm_lite(s.b[o:o + z], a):
            at, _, m, ops = i
            while at >= nxt: cur, nxt = nxt, next(starts); r[cur] = set()
            if m not in ("movw", "mov.w", "movt", "add", "adrp", "adr"): continue
            p = ops.replace(" ", "").split(","); v = None
            try:
                if m in ("movw", "mov.w"): reg[p[0]] = num(p[1])
                elif m == "movt": reg[p[0]] = reg.get(p[0], 0) & 0xffff | num(p[1]) << 16
                elif m in ("adrp", "adr"): v = reg[p[0]] = num(p[1])
                elif p[-1] == "pc": v = reg[p[0]] = reg.get(p[0], 0) + at + 4 & 0xffffffff
                elif s.w and len(p) == 3: v = reg[p[0]] = reg.get(p[1], 0) + num(p[2])
            except ValueError: reg.pop(p[0], None)
            if v in const and cur is not None: r[cur].add(const[v])
        return r


class Phone:
    """The service with or without the tweak. CoreFoundation's objects are numbers here; what they stand for is in self.obj."""
    def __init__(s, im, tweak=None, name=b"/usr/sbin/wifid"):
        s.im = im; s.w = im.w; s.size = im.size; s.obj = {}; s.sent = None; s.names = []; s.me = name; s.mark = None
        s.u = u = Uc(UC_ARCH_ARM64, UC_MODE_ARM) if s.w else Uc(UC_ARCH_ARM, UC_MODE_THUMB)
        s.R = [UC_ARM64_REG_X0 + k for k in range(4)] if s.w else [UC_ARM_REG_R0 + k for k in range(4)]
        if s.w: u.reg_write(UC_ARM64_REG_CPACR_EL1, 3 << 20)
        else: u.reg_write(UC_ARM_REG_C1_C0_2, 0xf << 20); u.reg_write(UC_ARM_REG_FPEXC, 1 << 30)      # vector instructions on
        for a, z in ((FN, 0x10000), (CELL, 0x10000), (HEAP, 0x10000), (STACK, 0x100000), (STOP, 0x1000)): u.mem_map(a, z)
        u.mem_write(FN, (b"\xc0\x03\x5f\xd6" if s.w else b"\x1e\xff\x2f\xe1") * 0x4000); u.mem_write(HEAP, name + b"\0"); s.true, s.false = s.new(True), s.new(False); s.load(im, 0)
        s.head = next(x[0] for x in im.segs if x[2] == 0 and x[3]); u.hook_add(UC_HOOK_CODE, s.system, begin=FN, end=FN + 0xffff); s.on = False
        if tweak:
            s.load(tweak, TWEAK); before = [s.word(a) for a in im.pointers]; _, a, z, _, _, _ = next(x for x in tweak.sects if x[0] == "__mod_init_func"); assert z == s.size
            s.call(s.word(TWEAK + a)); s.on = before != [s.word(a) for a in im.pointers]
    def word(s, a): return int.from_bytes(s.u.mem_read(a, s.size), "little")
    def put(s, a, v): s.u.mem_write(a, v.to_bytes(s.size, "little"))
    def load(s, im, slide):
        for va, vs, fo, fs in im.segs:
            if va + slide and (fs or va): s.u.mem_map(va + slide, vs + 4095 & ~4095); s.u.mem_write(va + slide, im.b[fo:fo + fs])
        if slide:
            for a in im.slides: s.put(a + slide, s.word(a + slide) + slide)
        for a, n in im.pointers.items():
            if n not in s.names: s.names.append(n)
            i = s.names.index(n); data = n.startswith("_k") or "guard" in n; s.put(a + slide, (CELL if data else FN) + 16 * i)
            if data: s.put(CELL + 16 * i, s.true if n.endswith("True") else s.false if n.endswith("False") else 0x1234)
    def new(s, v): h = 0x40000000 + 16 * len(s.obj); s.obj[h] = v; return h
    def text(s, p): r = bytes(s.u.mem_read(p, 256)); return r[:r.index(0)]
    def key(s, p): return s.text(s.word(p + 2 * s.size)).decode("latin1")
    def system(s, u, pc, size, _):
        a = [u.reg_read(r) for r in s.R]; O = s.obj; f = s.names[(pc - FN) // 16][1:]; r = 0; i32 = a[1] & 0xffffffff
        if f in ("CFDictionarySetValue", "CFDictionaryAddValue"):
            k = s.key(a[1]); 
            if f[12] == "S" or k not in O[a[0]]: O[a[0]][k] = a[2]
        elif f == "CFDictionaryGetValue": r = O[a[0]].get(s.key(a[1]), 0)
        elif f == "CFDictionaryCreateMutable": r = s.new({})
        elif f == "CFDictionaryCreateMutableCopy": r = s.new(dict(O[a[2]]))
        elif f == "CFArrayCreateMutable": r = s.new([])
        elif f == "CFArrayAppendValue": O[a[0]].append(a[1])
        elif f in ("CFArrayGetCount", "CFDataGetLength"): r = len(O[a[0]])
        elif f == "CFArrayGetValueAtIndex": r = O[a[0]][a[1]]
        elif f == "CFNumberGetValue": n = {2: 2, 3: 4, 9: 4}[i32]; u.mem_write(a[2], (O[a[0]] & (1 << 8 * n) - 1).to_bytes(n, "little")); r = 1
        elif f == "CFNumberCreate": r = s.new(int.from_bytes(u.mem_read(a[2], {2: 2, 3: 4, 9: 4}[i32]), "little"))
        elif f == "CFBooleanGetValue": r = int(O[a[0]])
        elif f == "CFDataGetBytes": u.mem_write(a[3], O[a[0]][a[1]:a[1] + a[2]])
        elif f == "CFGetTypeID": r = {dict: 1, list: 2, int: 3, bool: 4, bytes: 5}[type(O[a[0]])]
        elif f in ("CFDictionaryGetTypeID", "CFArrayGetTypeID", "CFNumberGetTypeID"): r = {"D": 1, "A": 2, "N": 3}[f[2]]
        elif f == "CFEqual": r = int(a[0] == a[1] or a[0] not in O and a[1] not in O and s.key(a[0]) == s.key(a[1]))
        elif f == "memset": u.mem_write(a[0], bytes([a[1] & 255]) * a[2]); r = a[0]
        elif f == "bzero": u.mem_write(a[0], bytes(a[1]))
        elif f == "ioctl":       # 64-bit: its last argument is on the stack
            q = s.word(u.reg_read(UC_ARM64_REG_SP)) if s.w else a[2]; t, _, n = struct.unpack("<3I", u.mem_read(q + 16, 12)); p = s.word(q + (32 if s.w else 28)); assert t == 20, t; s.sent = bytes(u.mem_read(p, n)); u.emu_stop(); return
        elif f == "_dyld_get_image_header": r = s.head
        elif f == "_dyld_get_image_name": r = HEAP
        elif f == "strrchr": t = s.text(a[0]).rfind(bytes([i32])); r = a[0] + t if t >= 0 else 0
        elif f == "strcmp": r = int(s.text(a[0]) != s.text(a[1]))
        elif f == "strncmp": r = int(s.text(a[0])[:a[2]] != s.text(a[1])[:a[2]])
        elif f == "open": s.mark = s.text(a[0]); r = 3
        elif f == "write": r = a[2]
        elif f == "snprintf": r = 2
        elif f == "getpid": r = 42
        else: assert f in ("CFRelease", "CFRetain", "close", "_dyld_get_image_vmaddr_slide", "__strcpy_chk", "__strlcpy_chk", "strlcpy"), f
        u.reg_write(s.R[0], r)
    def call(s, f, *a):
        for r, v in zip(s.R, (*a, 0, 0, 0, 0)): s.u.reg_write(r, v)
        s.u.reg_write(UC_ARM64_REG_SP if s.w else UC_ARM_REG_SP, STACK + 0xf0000); s.u.reg_write(UC_ARM64_REG_LR if s.w else UC_ARM_REG_LR, STOP | (not s.w)); s.u.emu_start(f, STOP, count=400000)
        r = s.u.reg_read(s.R[0]) & 0xffffffff; return r - (1 << 32) if r >> 31 else r
    def join(s, where, ie, ft):
        """What is sent to the driver for a network with this security element: (login, its number in our own element), or the error."""
        reader, joiner, FT = where; thumb = not s.w; net = s.new({"SSID": s.new(b"home")}); s.u.mem_write(HEAP + 0x1000, ie); assert s.call(reader | thumb, HEAP + 0x1000, len(ie), net) == 0
        if ft is not None:      # as the service does just before it joins: note whether this phone does 802.11r, through its own pointer
            s.call(s.word(next(a for a, n in s.im.pointers.items() if n == "_CFDictionarySetValue")), net, FT, s.true if ft else s.false)
        s.u.mem_write(HEAP + 0x2000, struct.pack("<I", 3) + b"en0".ljust(16, b"\0") + b"\xff" * 0x100); r = s.call(joiner | thumb, HEAP + 0x2000, net)
        if s.sent is None: return r
        lower, upper = struct.unpack_from("<HH", s.sent, 6); k = s.sent.index(b"\x30\x14\x01\x00\x00\x0f\xac"); own = s.sent[k:k + 22]; assert lower == 1 and own[14:16] == b"\1\0" and own[2:14] == b"\1\0\0\x0f\xac\4\1\0\0\x0f\xac\4", own.hex()
        return upper, own[19]


def rsn(akms, caps, ciphers=(4,)):
    suites = lambda l: struct.pack("<H", len(l)) + b"".join(b"\0\x0f\xac" + bytes([x]) for x in l); b = b"\1\0\0\x0f\xac\4" + suites(ciphers) + suites(akms) + struct.pack("<H", caps); return bytes([0x30, len(b)]) + b
UPPER = {1: 4, 2: 8, 3: 0x80, 4: 0x10}      # the driver's word for each login
raw = open(sys.argv[1], "rb").read(); assert sys.argv[2:], __doc__
for path in sys.argv[2:]:
    im = Image(open(path, "rb").read()); tweak = Image(raw, im.w); use = im.users(); const = {v: k for k, v in im.constants().items()}; L = "IE_KEY_RSN_AUTHSELS"
    joiner, = [f for f, t in use.items() if {L, "FT_ENABLED"} <= t]; reader, = [f for f, t in use.items() if {L, "IE_KEY_RSN_UCIPHERS", "IE_KEY_RSN_MCIPHER"} <= t and not t & {"FT_ENABLED", "IE_KEY_WPA_AUTHSELS"}]; where = reader, joiner, const["FT_ENABLED"]
    assert not Phone(im, tweak, b"/usr/sbin/other").on, "it changed another program"
    n = joined = fixed = 0
    for akms in ([2], [2, 8], [8, 2], [2, 6, 8], [2, 4], [2, 4, 8, 9], [8, 9, 2, 4], [2, 8, 24], [1], [1, 5], [1, 3], [1, 3, 5], [8], [8, 9], [6], [18]):
        for caps, ciphers in ((0, (4,)), (0x80, (4,)), (0xc0, (4,)), (0x80, (4, 9)), (0x80, (9, 8, 4))):
            for ft in (True, False):
                ie = rsn(akms, caps, ciphers); p = Phone(im, tweak); assert p.on and p.mark == b"/var/run/wififix.pid"; a = p.join(where, ie, ft); old = Phone(im).join(where, ie, ft); same = lambda v: "refused" if isinstance(v, int) else v      # which error is no matter
                known = [x for x in akms if x < (5 if ft else 3)]; want = (UPPER[max(known)], max(known)) if known else "refused"      # the newest login that iOS 6 and 7 know
                assert same(a) == want, (path, akms, caps, ft, a, want, old); n += 1; fixed += same(old) != same(a); joined += same(a) != "refused"
    print("%s, %d-bit: %d networks as they should be; %d joined; %d go otherwise than without the tweak" % (path, 64 if im.w else 32, n, joined, fixed))
