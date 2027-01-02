#!/usr/bin/env python3
"""source.py FOLDER: makes a Cydia source of the packages in FOLDER/debs. Static files, for GitHub Pages."""
import bz2, glob, gzip, hashlib, io, os, sys, tarfile
top = sys.argv[1]; index = []
for p in sorted(glob.glob(os.path.join(top, "debs", "*.deb"))):
    b = open(p, "rb").read(); o = 8; control = None
    while o < len(b):   # a .deb is an ar archive; the control file is in control.tar.gz
        name = b[o:o + 16].decode().strip().rstrip("/"); n = int(b[o + 48:o + 58]); d = b[o + 60:o + 60 + n]; o += 60 + n + n % 2
        if name == "control.tar.gz": control = tarfile.open(fileobj=io.BytesIO(d)).extractfile("./control").read().decode().strip()
    index.append(f"{control}\nFilename: ./debs/{os.path.basename(p)}\nSize: {len(b)}\nMD5sum: {hashlib.md5(b).hexdigest()}\nSHA1: {hashlib.sha1(b).hexdigest()}\nSHA256: {hashlib.sha256(b).hexdigest()}\n")
packages = "\n".join(index).encode(); files = {"Packages": packages, "Packages.gz": gzip.compress(packages, 9, mtime=0), "Packages.bz2": bz2.compress(packages)}
sums = "".join(f"{k}:\n" + "".join(f" {hashlib.new(h, b).hexdigest()} {len(b)} {n}\n" for n, b in files.items()) for k, h in (("MD5Sum", "md5"), ("SHA256", "sha256")))
files["Release"] = f"Origin: DoubleSix tests\nLabel: DoubleSix tests\nSuite: stable\nVersion: 1.0\nCodename: ios\nArchitectures: iphoneos-arm\nComponents: main\nDescription: Test versions for DoubleSix, iOS 6 on the iPhone 6\n{sums}".encode(); files[".nojekyll"] = b""
for n, b in files.items():
    with open(os.path.join(top, n), "wb") as f: f.write(b)
