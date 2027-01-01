#!/usr/bin/env python3
# DoubleSix. GPL-2.0-or-later, see LICENSE.
"""Lets iOS 6's wifid join networks that also offer newer kinds of login (WPA2/WPA3 mixed mode and the like).
patch_wifi.py WIFID OUT            patch Apple's /usr/sbin/wifid of iOS 6.1.4 (iPhone5,1)
patch_wifi.py WIFID overlay.tar    put the patch into release/overlay.tar, as a difference: the installer applies it like the others

A network lists the logins ("AKMs") it takes: 1 = 802.1X, 2 = password (WPA2), 3 and 4 = the same with 802.11r, 5 and 6 = with SHA-256, 8 = WPA3.
iOS 6 knows 1 to 4, but where it picks one, the highest number wins. A WPA2/WPA3 network says {2, 8}: it picks 8, does not know it, and gives up
before anything is sent. Now it picks among those it knows. A network with none of them (WPA3 only) is refused as before: the iPhone 6's
Wi-Fi chip has no WPA3 either, with any iOS."""
import hashlib, os, struct, sys, tarfile

STOCK = "b8df50954dd5fa367eec86aea1997004b36c6619"
PATH = "usr/sbin/wifid"
# address, Apple's bytes, ours. File offset = address - 0x1000
PATCHES = [
    # _performAssociation, the login the driver is told: skip numbers over 4, and over 2 without 802.11r
    #   cmp r0,#4; bhi next; cmp r0,#2; bls take; cmp.w fp,#0; bne next
    (0x4f158, "0021022888bf01211bea010f03d1", "042808d8022802d9bbf1000f03d1"),
    # _performAssociation, the login the network is told: skip numbers over 2 that are over the one picked above, so that both are the same family
    #   ldr r1,[best]; ldr r0,[this]; ldr r2,[sp,#0x28]; cmp r0,#2; bls 1f; cmp r0,r2; bhi next; 1: compare Apple's ranks of the two, keep the better
    (0x4f500, "85998398042998bf042805d8615c225c8a4288bf859002e0814200d28590", "859983980a9a022801d9904207d8615c225c8a4288bf859000bf00bf00bf"),
    # the same choice for the list of known networks: skip numbers over 4. The room comes from a test for 0 that the next line does again
    (0x546c8, "14db", "16db"), (0x546d8, "48b1", "58b1"),
    (0x546e2, "20b102980199814238bf01900134a642edd101980028cdd0", "30b10298042803d80199814238bf01900134a642ebd10198"),
]


def rehash(b):
    """Write the checksums of the changed 4 KB pages into the program's (ad hoc) signature."""
    q = 28
    for _ in range(struct.unpack_from("<I", b, 16)[0]):
        cmd, size = struct.unpack_from("<II", b, q)
        if cmd == 0x1d: break
        q += size
    else: raise SystemExit("no signature")
    sig = struct.unpack_from("<I", b, q + 8)[0]; n = 0
    for i in range(struct.unpack_from(">I", b, sig + 8)[0]):
        cd = sig + struct.unpack_from(">I", b, sig + 16 + 8 * i)[0]
        if struct.unpack_from(">I", b, cd)[0] != 0xfade0c02: continue
        hashes, _, _, count, limit, size, kind, _, page = struct.unpack_from(">5I4B", b, cd + 16)
        assert (size, kind, page) == (20, 1, 12), "not a SHA-1 signature"
        for k in range(count):
            h = hashlib.sha1(b[k << 12:min(limit, (k + 1) << 12)]).digest(); at = cd + hashes + 20 * k
            if b[at:at + 20] != h: b[at:at + 20] = h; n += 1
    return n


def patch(b):
    if hashlib.sha1(b).hexdigest() != STOCK: raise SystemExit("this is not the wifid of iOS 6.1.4 (iPhone5,1), or it is patched already")
    b = bytearray(b)
    for va, old, new in PATCHES:
        o, old, new = va - 0x1000, bytes.fromhex(old), bytes.fromhex(new)
        assert len(old) == len(new) and b[o:o + len(old)] == old, hex(va)
        b[o:o + len(old)] = new
    rehash(b)
    return bytes(b)


def into_overlay(stock, new, path):
    sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "tools"))
    import overlay
    man, files = overlay.load(path); e, = [x for x in man["entries"] if x["p"] == PATH]
    k = e.get("blob", len(files)); d = overlay.make_delta(stock, new); assert overlay.apply_delta(stock, d) == new
    e.update(how="delta", src="ios6:" + PATH, h=hashlib.sha1(new).hexdigest(), s=len(new), blob=k); files["blobs/%d" % k] = d
    overlay.save(path, man, files); print("%s: a difference of %d bytes" % (PATH, len(d)))


if __name__ == "__main__":
    if len(sys.argv) != 3: raise SystemExit(__doc__)
    stock = open(sys.argv[1], "rb").read(); new = patch(stock)
    if tarfile.is_tarfile(sys.argv[2]) if os.path.exists(sys.argv[2]) else False: into_overlay(stock, new, sys.argv[2])
    else: open(sys.argv[2], "wb").write(new)
