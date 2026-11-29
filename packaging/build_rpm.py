#!/usr/bin/env python3
"""Baut ein binäres RPM (Format v3 Lead / v4 Header) ohne rpmbuild.

Aufruf:  build_rpm.py <staging-root> <ausgabe.rpm> --name N --version V --release R
Alle Dateien unter <staging-root> werden mit gleichem Pfad installiert.
Verzeichnisse, die dem Paket gehören sollen, über --own-dir angeben.

Auf einem Fedora/openSUSE-System kann alternativ packaging/keltenkueste.spec
mit rpmbuild verwendet werden.
"""
import argparse, gzip, hashlib, io, os, stat, struct, time

# Tag-Typen
NULL, CHAR, INT8, INT16, INT32, INT64, STRING, BIN, STRING_ARRAY, I18NSTRING = range(10)

RPMSENSE_LESS, RPMSENSE_GREATER, RPMSENSE_EQUAL, RPMSENSE_RPMLIB = 0x02, 0x04, 0x08, 0x01000000
RPMFILE_DOC, RPMFILE_LICENSE = 0x02, 0x80


class Header:
    def __init__(self, region_tag):
        self.region_tag = region_tag
        self.entries = {}

    def add(self, tag, typ, value):
        self.entries[tag] = (typ, value)

    def _encode(self, typ, value):
        if typ == STRING:
            return value.encode() + b"\0", 1
        if typ == I18NSTRING:
            return value.encode() + b"\0", 1
        if typ == STRING_ARRAY:
            return b"".join(v.encode() + b"\0" for v in value), len(value)
        if typ == BIN:
            return bytes(value), len(value)
        if typ == INT16:
            return struct.pack(">%dH" % len(value), *value), len(value)
        if typ == INT32:
            return struct.pack(">%dI" % len(value), *value), len(value)
        if typ == INT64:
            return struct.pack(">%dQ" % len(value), *value), len(value)
        raise ValueError(typ)

    def serialize(self):
        align = {INT16: 2, INT32: 4, INT64: 8}
        tags = sorted(self.entries)
        il = len(tags) + 1  # + Regions-Eintrag
        store = bytearray()
        index = []
        for tag in tags:
            typ, value = self.entries[tag]
            data, count = self._encode(typ, value)
            a = align.get(typ, 1)
            while len(store) % a:
                store += b"\0"
            index.append(struct.pack(">IIII", tag, typ, len(store), count))
            store += data
        # Regions-Trailer am Ende des Datenbereichs
        region_off = len(store)
        store += struct.pack(">IIiI", self.region_tag, BIN, -il * 16, 16)
        index.insert(0, struct.pack(">IIII", self.region_tag, BIN, region_off, 16))
        head = b"\x8e\xad\xe8\x01" + b"\0" * 4 + struct.pack(">II", il, len(store))
        return head + b"".join(index) + bytes(store)


def cpio_entry(name, mode, size, mtime, ino, nlink=1):
    nb = name.encode() + b"\0"
    hdr = "070701" + "".join("%08X" % v for v in (ino, mode, 0, 0, nlink, mtime, size, 0, 0, 0, 0, len(nb), 0))
    out = hdr.encode() + nb
    out += b"\0" * ((4 - len(out) % 4) % 4)
    return out


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("root")
    ap.add_argument("out")
    ap.add_argument("--name", required=True)
    ap.add_argument("--version", required=True)
    ap.add_argument("--release", default="1")
    ap.add_argument("--summary", default="")
    ap.add_argument("--description", default="")
    ap.add_argument("--license", default="Proprietary")
    ap.add_argument("--url", default="")
    ap.add_argument("--group", default="Amusements/Games")
    ap.add_argument("--own-dir", action="append", default=[])
    ap.add_argument("--license-file", action="append", default=[])
    ap.add_argument("--requires", action="append", default=[])
    args = ap.parse_args()

    root = os.path.abspath(args.root)
    now = int(time.time())
    files = []  # (pfad, abs, ist_verzeichnis)
    for d in args.own_dir:
        files.append((d, os.path.join(root, d.lstrip("/")), True))
    for dp, dns, fns in os.walk(root):
        for fn in fns:
            ap_ = os.path.join(dp, fn)
            files.append(("/" + os.path.relpath(ap_, root), ap_, False))
    files.sort(key=lambda f: f[0])

    # --- Payload (cpio newc, gzip)
    raw = io.BytesIO()
    gz_buf = io.BytesIO()
    payload_size = 0
    gz = gzip.GzipFile(fileobj=gz_buf, mode="wb", compresslevel=6, mtime=now)

    def write(b):
        nonlocal payload_size
        gz.write(b)
        payload_size += len(b)

    sizes, modes, mtimes, digests, flags, inodes = [], [], [], [], [], []
    basenames, dirindexes, dirnames = [], [], []
    total = 0
    for i, (path, abs_, is_dir) in enumerate(files, start=1):
        st = os.stat(abs_)
        if is_dir:
            mode = stat.S_IFDIR | 0o755
            write(cpio_entry("." + path, mode, 0, now, i, 2))
            sizes.append(4096)
            digests.append("")
        else:
            perm = 0o755 if st.st_mode & 0o111 else 0o644
            mode = stat.S_IFREG | perm
            write(cpio_entry("." + path, mode, st.st_size, now, i))
            h = hashlib.sha256()
            with open(abs_, "rb") as f:
                while True:
                    chunk = f.read(1 << 20)
                    if not chunk:
                        break
                    h.update(chunk)
                    write(chunk)
            pad = (4 - st.st_size % 4) % 4
            if pad:
                write(b"\0" * pad)
            sizes.append(st.st_size)
            digests.append(h.hexdigest())
            total += st.st_size
        modes.append(mode)
        mtimes.append(now)
        flags.append(RPMFILE_LICENSE if path in args.license_file else 0)
        inodes.append(i)
        d, b = os.path.split(path)
        d = d.rstrip("/") + "/"
        if d not in dirnames:
            dirnames.append(d)
        dirindexes.append(dirnames.index(d))
        basenames.append(b)
    write(cpio_entry("TRAILER!!!", 0, 0, 0, 0, 1))
    gz.close()
    payload = gz_buf.getvalue()

    n = len(files)
    nvr = "%s-%s-%s" % (args.name, args.version, args.release)

    h = Header(63)
    h.add(100, STRING_ARRAY, ["C"])
    h.add(1000, STRING, args.name)
    h.add(1001, STRING, args.version)
    h.add(1002, STRING, args.release)
    h.add(1004, I18NSTRING, args.summary)
    h.add(1005, I18NSTRING, args.description)
    h.add(1006, INT32, [now])
    h.add(1007, STRING, "localhost")
    h.add(1009, INT32, [total])
    h.add(1014, STRING, args.license)
    h.add(1016, I18NSTRING, args.group)
    if args.url:
        h.add(1020, STRING, args.url)
    h.add(1021, STRING, "linux")
    h.add(1022, STRING, "x86_64")
    h.add(1028, INT32, sizes)
    h.add(1030, INT16, modes)
    h.add(1033, INT16, [0] * n)
    h.add(1034, INT32, mtimes)
    h.add(1035, STRING_ARRAY, digests)
    h.add(1036, STRING_ARRAY, [""] * n)
    h.add(1037, INT32, flags)
    h.add(1039, STRING_ARRAY, ["root"] * n)
    h.add(1040, STRING_ARRAY, ["root"] * n)
    h.add(1044, STRING, nvr + ".src.rpm")
    h.add(1047, STRING_ARRAY, [args.name, args.name + "(x86-64)"])
    req = [
        ("rpmlib(CompressedFileNames)", "3.0.4-1", RPMSENSE_LESS | RPMSENSE_EQUAL | RPMSENSE_RPMLIB),
        ("rpmlib(FileDigests)", "4.6.0-1", RPMSENSE_LESS | RPMSENSE_EQUAL | RPMSENSE_RPMLIB),
        ("rpmlib(PayloadFilesHavePrefix)", "4.0-1", RPMSENSE_LESS | RPMSENSE_EQUAL | RPMSENSE_RPMLIB),
    ] + [(r, "", 0) for r in args.requires]
    req.sort(key=lambda r: r[0])
    h.add(1048, INT32, [r[2] for r in req])
    h.add(1049, STRING_ARRAY, [r[0] for r in req])
    h.add(1050, STRING_ARRAY, [r[1] for r in req])
    h.add(1064, STRING, "4.18.2")
    h.add(1095, INT32, [1] * n)
    h.add(1096, INT32, inodes)
    h.add(1097, STRING_ARRAY, [""] * n)
    h.add(1112, INT32, [RPMSENSE_EQUAL, RPMSENSE_EQUAL])
    h.add(1113, STRING_ARRAY, [args.version + "-" + args.release] * 2)
    h.add(1116, INT32, dirindexes)
    h.add(1117, STRING_ARRAY, basenames)
    h.add(1118, STRING_ARRAY, dirnames)
    h.add(1124, STRING, "cpio")
    h.add(1125, STRING, "gzip")
    h.add(1126, STRING, "6")
    h.add(1132, STRING, "x86_64-redhat-linux-gnu")
    h.add(5011, INT32, [8])  # Datei-Prüfsummen: SHA256
    h.add(5092, STRING_ARRAY, [hashlib.sha256(payload).hexdigest()])
    h.add(5093, INT32, [8])
    header = h.serialize()

    sig = Header(62)
    sig.add(269, STRING, hashlib.sha1(header).hexdigest())
    sig.add(273, STRING, hashlib.sha256(header).hexdigest())
    sig.add(1000, INT32, [len(header) + len(payload)])
    sig.add(1004, BIN, hashlib.md5(header + payload).digest())
    sig.add(1007, INT32, [payload_size])
    sigb = sig.serialize()
    sigb += b"\0" * ((8 - len(sigb) % 8) % 8)

    lead = struct.pack(">4sBBhh66shh16s", b"\xed\xab\xee\xdb", 3, 0, 0, 1,
                       nvr.encode()[:65], 1, 5, b"\0" * 16)
    with open(args.out, "wb") as f:
        f.write(lead)
        f.write(sigb)
        f.write(header)
        f.write(payload)
    print("RPM geschrieben:", args.out, "Dateien:", n, "Installiert: %.1f MB" % (total / 1e6),
          "Paket: %.1f MB" % (os.path.getsize(args.out) / 1e6))


if __name__ == "__main__":
    main()
