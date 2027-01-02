#!/usr/bin/env python3
# DoubleSix. GPL-2.0-or-later, see LICENSE.
"""Puts Veteris, a community app store for old versions of iOS, and its helper into release/overlay.tar, as installed Cydia packages.
add_veteris.py PACKAGES overlay.tar    PACKAGES: a folder with the two .deb files from files/packages.txt. Can be run again, also with newer versions
Only names and checksums go into the overlay: every Mac downloads the packages from their maker (files/packages.txt), like Cydia's."""
import hashlib, io, os, re, sys, tarfile
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "tools"))
import overlay
NAMES = ("com.victorlobe.veterishelper", "com.victorlobe.veteris")
INFO, STATUS, APP = overlay.DPKG + "info/", overlay.DPKG + "status", "Applications/Veteris.app"
# what the package's own postinst does on iOS 6: these pictures get the old look, and all of the app belongs to root:mobile with mode 755
ICONS = {"Icon%s%s.png" % (n, x): "VeterisIconClassic%s%s.png" % (n.replace("-Small", "Small"), x) for n in ("", "-Small", "-Small-50", "-72") for x in ("", "@2x")}


def deb(path):
    """(files of the package's control part, members of its data part)"""
    b, o, out = open(path, "rb").read(), 8, {}
    while o < len(b):
        name, size = b[o:o + 16].decode().strip(" /"), int(b[o + 48:o + 58])
        if ".tar" in name:
            with tarfile.open(fileobj=io.BytesIO(b[o + 60:o + 60 + size])) as t: out[name.split(".")[0]] = [(m, t.extractfile(m).read() if m.isreg() else None) for m in t]
        o += 60 + size + size % 2
    return {overlay.norm(m.name): (m, d) for m, d in out["control"] if d is not None}, out["data"]


def add(folder, path):
    man, files = overlay.load(path); E = man["entries"]; old = {x for e in E if e["p"] in [INFO + n + ".list" for n in NAMES] for x in files["blobs/%d" % e["blob"]].decode().split("\n")}
    others = {l for e in E if e["p"].startswith(INFO) and e["p"].endswith(".list") and e["p"][len(INFO):-5] not in NAMES for l in files["blobs/%d" % e["blob"]].decode().split("\n")}
    ours = lambda p: p.startswith(INFO) and p[len(INFO):].rsplit(".", 1)[0] in NAMES or "/" + p in old and "/" + p not in others and ("eteris" in p)
    E[:] = [e for e in E if not ours(e["p"])]; have = {e["p"] for e in E}
    def blob(p, b):   # a file of our own making; its place in the overlay is kept when this is run again
        used = {e["blob"] for e in E if "blob" in e}; k = next(i for i in range(len(files) + 1) if i not in used); files["blobs/%d" % k] = b
        return {"how": "whole", "h": overlay.sha1(b), "s": len(b), "blob": k}
    def put(p, m, mode, gid=0, **k):
        assert p not in have, p; have.add(p); E.append({"p": p, "u": 0, "g": gid, "m": mode, "mt": int(m.mtime), **k})
    copy = lambda d: {"t": "f", "how": "copy", "src": "package:" + overlay.sha1(d), "h": overlay.sha1(d), "s": len(d)}
    status = next(e for e in E if e["p"] == STATUS)
    text = [s for s in files["blobs/%d" % status["blob"]].decode().strip().split("\n\n") if re.search("^Package: (.*)$", s, re.M)[1] not in NAMES]
    for name in NAMES:
        f, = [x for x in os.listdir(folder) if x.split("_")[0] == name and x.endswith(".deb")]; control, data = deb(os.path.join(folder, f)); listed = ["/."]
        inside = {overlay.canon(m.name): d for m, d in data}
        for m, d in data:
            p = overlay.canon(m.name)
            if p in ("", "."): continue
            assert m.isreg() or m.isdir(), p
            listed.append("/" + p); app = p == APP or p.startswith(APP + "/"); mode, gid = (0o755, 501) if app else (m.mode, 0)
            if m.isdir():
                if p not in have: put(p, m, mode, gid, t="d")
            else: put(p, m, mode, gid, **copy(inside.get(APP + "/" + ICONS.get(p[len(APP) + 1:], "-"), d) if app else d))
        for n, (m, d) in sorted(control.items()):
            if n != "control": put(INFO + name + "." + n, m, 0o755, **copy(d))
        put(INFO + name + ".list", data[0][0], 0o644, t="f", **blob(INFO, ("\n".join(listed) + "\n").encode()))
        c = control["control"][1].decode().strip(); text.append(c.replace("\n", "\nStatus: install ok installed\n", 1)); print(name, re.search("^Version: (.*)$", c, re.M)[1], len(listed), "files and folders")
    b = ("\n\n".join(text) + "\n\n").encode(); files["blobs/%d" % status["blob"]] = b; status.update(h=overlay.sha1(b), s=len(b))
    overlay.save(path, man, files)


if __name__ == "__main__":
    if len(sys.argv) != 3: raise SystemExit(__doc__)
    add(*sys.argv[1:])
