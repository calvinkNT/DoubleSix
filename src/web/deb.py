#!/usr/bin/env python3
"""deb.py FOLDER OUT.deb: makes a Debian package of a folder with DEBIAN in it, everything owned by root. Used instead of dpkg-deb, which a Mac does not have."""
import gzip, io, os, sys, tarfile
src, out = sys.argv[1:3]


def pack(top, skip=None):
    b = io.BytesIO()
    with tarfile.open(fileobj=b, mode="w", format=tarfile.GNU_FORMAT) as t:
        for d, ds, fs in os.walk(top):
            ds.sort(); ds[:] = [x for x in ds if os.path.join(d, x) != skip]
            for n in [d] + [os.path.join(d, x) for x in sorted(fs)]:
                i = t.gettarinfo(n, "./" + os.path.relpath(n, top).replace("./", "") if n != top else "."); i.uid = i.gid = 0; i.uname = "root"; i.gname = "wheel"; i.mtime = 1798761600
                if i.isfile():
                    with open(n, "rb") as f: t.addfile(i, f)
                else: t.addfile(i)
    return gzip.compress(b.getvalue(), 9, mtime=0)


with open(out, "wb") as f:
    f.write(b"!<arch>\n")
    for n, b in (("debian-binary", b"2.0\n"), ("control.tar.gz", pack(os.path.join(src, "DEBIAN"))), ("data.tar.gz", pack(src, os.path.join(src, "DEBIAN")))):
        f.write(b"%-16s%-12d%-6d%-6d%-8s%-10d`\n" % (n.encode(), 1798761600, 0, 0, b"100644", len(b)) + b + b"\n" * (len(b) % 2))
