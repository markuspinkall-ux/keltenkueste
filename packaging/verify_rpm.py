#!/usr/bin/env python3
"""Prüft ein RPM strukturell (ohne rpm-Werkzeuge): Lead, Header-Regionen,
Signatur-Prüfsummen, Payload-Digest und cpio-Inhalt gegen die Dateiliste."""
import gzip, hashlib, struct, sys

TYPES = {0: "NULL", 1: "CHAR", 2: "INT8", 3: "INT16", 4: "INT32", 5: "INT64", 6: "STRING", 7: "BIN", 8: "STRING_ARRAY", 9: "I18NSTRING"}
ok = True


def fail(msg):
    global ok
    ok = False
    print("FEHLER:", msg)


def read_header(d, pos, region_tag):
    assert d[pos:pos + 4] == b"\x8e\xad\xe8\x01", "Header-Magic"
    il, dl = struct.unpack(">II", d[pos + 8:pos + 16])
    idx = pos + 16
    store = idx + il * 16
    entries = {}
    prev = -1
    for i in range(il):
        tag, typ, off, cnt = struct.unpack(">IIiI", d[idx + i * 16:idx + i * 16 + 16])
        if i > 0 and tag <= prev:
            fail("Tags nicht sortiert: %d nach %d" % (tag, prev))
        prev = tag
        if off < 0 or off >= dl:
            fail("Offset außerhalb: tag %d" % tag)
        align = {3: 2, 4: 4, 5: 8}.get(typ, 1)
        if off % align:
            fail("Ausrichtung falsch: tag %d" % tag)
        base = store + off
        if typ in (6, 9):
            end = d.index(b"\0", base)
            val = d[base:end].decode()
        elif typ == 8:
            val, p = [], base
            for _ in range(cnt):
                e = d.index(b"\0", p)
                val.append(d[p:e].decode())
                p = e + 1
        elif typ == 7:
            val = d[base:base + cnt]
        elif typ == 3:
            val = list(struct.unpack(">%dH" % cnt, d[base:base + 2 * cnt]))
        elif typ == 4:
            val = list(struct.unpack(">%dI" % cnt, d[base:base + 4 * cnt]))
        else:
            val = None
        entries[tag] = (typ, cnt, val, off)
    # Region prüfen
    first_tag = struct.unpack(">I", d[idx:idx + 4])[0]
    if first_tag != region_tag:
        fail("Erster Eintrag ist kein Regions-Tag %d" % region_tag)
    else:
        _, _, trailer, off = entries[region_tag]
        rt, rty, roff, rcnt = struct.unpack(">IIiI", trailer)
        if (rt, rty, roff, rcnt) != (region_tag, 7, -il * 16, 16):
            fail("Regions-Trailer falsch: %r" % ((rt, rty, roff, rcnt),))
        if off + 16 != dl:
            fail("Regions-Trailer nicht am Ende")
    return entries, store + dl


def main(path):
    d = open(path, "rb").read()
    if d[:4] != b"\xed\xab\xee\xdb":
        fail("Lead-Magic")
    print("Lead:", d[10:76].split(b"\0")[0].decode(), "Version %d.%d" % (d[4], d[5]))
    sig, end = read_header(d, 96, 62)
    pad = (8 - (end - 96) % 8) % 8
    hpos = end + pad
    hdr, hend = read_header(d, hpos, 63)
    header = d[hpos:hend]
    payload = d[hend:]
    if sig[1000][2][0] != len(header) + len(payload):
        fail("SIZE stimmt nicht")
    if sig[1004][2] != hashlib.md5(header + payload).digest():
        fail("MD5 stimmt nicht")
    if sig[269][2] != hashlib.sha1(header).hexdigest():
        fail("SHA1 stimmt nicht")
    if sig[273][2] != hashlib.sha256(header).hexdigest():
        fail("SHA256 stimmt nicht")
    if hdr[5092][2][0] != hashlib.sha256(payload).hexdigest():
        fail("Payload-Digest stimmt nicht")
    raw = gzip.decompress(payload)
    if sig[1007][2][0] != len(raw):
        fail("PAYLOADSIZE stimmt nicht")
    names = ["." + hdr[1118][2][di] + bn for di, bn in zip(hdr[1116][2], hdr[1117][2])]
    sizes, modes, digests = hdr[1028][2], hdr[1030][2], hdr[1035][2]
    p = 0
    i = 0
    while True:
        h = raw[p:p + 110]
        assert h[:6] == b"070701", "cpio-Magic"
        f = [int(h[6 + k * 8:14 + k * 8], 16) for k in range(13)]
        nsz, fsz, mode = f[11], f[6], f[1]
        name = raw[p + 110:p + 110 + nsz - 1].decode()
        p += 110 + nsz
        p += (4 - p % 4) % 4
        data = raw[p:p + fsz]
        p += fsz
        p += (4 - p % 4) % 4
        if name == "TRAILER!!!":
            break
        if name != names[i]:
            fail("Reihenfolge: %s != %s" % (name, names[i]))
        if mode != modes[i]:
            fail("Modus %s" % name)
        if mode & 0o170000 == 0o100000:
            if fsz != sizes[i] or hashlib.sha256(data).hexdigest() != digests[i]:
                fail("Inhalt/Prüfsumme %s" % name)
        print("  %s %7.1f MB  %s" % (oct(mode)[-6:], fsz / 1e6, name))
        i += 1
    if i != len(names):
        fail("Anzahl Dateien %d != %d" % (i, len(names)))
    print("Name/Version:", hdr[1000][2], hdr[1001][2], hdr[1002][2], hdr[1022][2])
    print("Requires:", list(zip(hdr[1049][2], hdr[1050][2])))
    print("ERGEBNIS:", "OK" if ok else "FEHLERHAFT")


if __name__ == "__main__":
    main(sys.argv[1])
