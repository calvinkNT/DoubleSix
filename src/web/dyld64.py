import struct, sys     # iOS 10's dyld is /usr/lib/dyld64 on this phone
p = sys.argv[1]; b = bytearray(open(p, "rb").read()); o = 32; n = 0
for _ in range(struct.unpack_from("<I", b, 16)[0]):
    c, z = struct.unpack_from("<II", b, o)
    if c == 0xe:
        q = o + struct.unpack_from("<I", b, o + 8)[0]; assert b[q:q + 14] == b"/usr/lib/dyld\0"; b[q:o + z] = b"/usr/lib/dyld64\0".ljust(o + z - q, b"\0"); n += 1
    o += z
assert n == 1; open(p, "wb").write(b)
