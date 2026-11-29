#!/usr/bin/env python3
"""Polygon-Reduktion für die KI-generierten GLB-Modelle (Vertex-Clustering).

- Position: Mittelwert aller Vertices einer Gitterzelle -> keine Risse an UV-Nähten
- UV/Normale: Mittelwert je (Zelle, UV-Bereich) -> Texturen bleiben an Nähten korrekt
- Gittergröße wird per Bisektion auf die Ziel-Dreieckszahl eingestellt.

Aufruf: decimate_glb.py quelle.glb ziel.glb ziel_dreiecke
"""
import json, struct, sys
import numpy as np

CT = {5120: np.int8, 5121: np.uint8, 5122: np.int16, 5123: np.uint16, 5125: np.uint32, 5126: np.float32}
NC = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4}


def read_glb(path):
    d = open(path, "rb").read()
    jl = struct.unpack("<I", d[12:16])[0]
    j = json.loads(d[20:20 + jl])
    bl = struct.unpack("<I", d[20 + jl:24 + jl])[0]
    b = d[28 + jl:28 + jl + bl]
    return j, b


def accessor(j, b, idx):
    a = j["accessors"][idx]
    bv = j["bufferViews"][a["bufferView"]]
    dt = np.dtype(CT[a["componentType"]])
    n = NC[a["type"]]
    off = bv.get("byteOffset", 0) + a.get("byteOffset", 0)
    stride = bv.get("byteStride", 0)
    if stride and stride != dt.itemsize * n:
        raw = np.frombuffer(b, dtype=np.uint8, count=stride * a["count"], offset=off).reshape(a["count"], stride)
        arr = raw[:, :dt.itemsize * n].copy().view(dt).reshape(a["count"], n)
    else:
        arr = np.frombuffer(b, dtype=dt, count=a["count"] * n, offset=off).reshape(a["count"], n)
    return arr.copy()


def charts(nv, T):
    """UV-Inseln = zusammenhängende Komponenten über gemeinsame Vertex-Indizes."""
    from scipy.sparse import coo_matrix
    from scipy.sparse.csgraph import connected_components
    r = np.concatenate([T[:, 0], T[:, 1], T[:, 2]])
    c = np.concatenate([T[:, 1], T[:, 2], T[:, 0]])
    g = coo_matrix((np.ones(len(r), dtype=np.int8), (r, c)), shape=(nv, nv))
    return connected_components(g, directed=False)[1]


def cluster(P, N, UV, T, cell, chart):
    pk = np.floor(P / cell).astype(np.int64)
    _, pid = np.unique(pk, axis=0, return_inverse=True)
    pid = pid.ravel()
    key = np.stack([pid, chart], axis=1)
    _, gid = np.unique(key, axis=0, return_inverse=True)
    gid = gid.ravel()
    ng = gid.max() + 1
    npid = pid.max() + 1
    # Position je Positionszelle
    cnt_p = np.bincount(pid, minlength=npid).astype(np.float64)
    pos_p = np.stack([np.bincount(pid, P[:, k], npid) for k in range(3)], 1) / cnt_p[:, None]
    g_pid = np.zeros(ng, dtype=np.int64)
    g_pid[gid] = pid
    cnt_g = np.bincount(gid, minlength=ng).astype(np.float64)
    uv_g = np.stack([np.bincount(gid, UV[:, k], ng) for k in range(2)], 1) / cnt_g[:, None]
    n_g = np.stack([np.bincount(gid, N[:, k], ng) for k in range(3)], 1)
    n_g /= np.maximum(np.linalg.norm(n_g, axis=1, keepdims=True), 1e-9)
    T2 = gid[T]
    keep = (T2[:, 0] != T2[:, 1]) & (T2[:, 1] != T2[:, 2]) & (T2[:, 0] != T2[:, 2])
    # auch über Positionen entartete Dreiecke entfernen
    TP = pid[T]
    keep &= (TP[:, 0] != TP[:, 1]) & (TP[:, 1] != TP[:, 2]) & (TP[:, 0] != TP[:, 2])
    T2 = T2[keep]
    # doppelte Dreiecke entfernen
    srt = np.sort(T2, axis=1)
    _, uniq = np.unique(srt, axis=0, return_index=True)
    T2 = T2[np.sort(uniq)]
    used = np.unique(T2)
    remap = -np.ones(ng, dtype=np.int64)
    remap[used] = np.arange(len(used))
    return (pos_p[g_pid[used]].astype(np.float32), n_g[used].astype(np.float32),
            uv_g[used].astype(np.float32), remap[T2].astype(np.uint32))


def main():
    src, dst, target = sys.argv[1], sys.argv[2], int(sys.argv[3])
    j, b = read_glb(src)
    prim = j["meshes"][0]["primitives"][0]
    at = prim["attributes"]
    P = accessor(j, b, at["POSITION"]).astype(np.float64)
    N = accessor(j, b, at["NORMAL"]).astype(np.float64)
    UV = accessor(j, b, at["TEXCOORD_0"]).astype(np.float64)
    T = accessor(j, b, prim["indices"]).reshape(-1, 3).astype(np.int64)
    ext = (P.max(0) - P.min(0)).max()
    if len(T) <= target:
        lo_res = None
        res = (P.astype(np.float32), N.astype(np.float32), UV.astype(np.float32), T.astype(np.uint32))
    else:
        lo, hi = ext / 2000.0, ext / 12.0
        ch = charts(len(P), T)
        print("  UV-Inseln:", ch.max() + 1)
        res = None
        for _ in range(18):
            mid = (lo * hi) ** 0.5
            r = cluster(P, N, UV, T, mid, ch)
            if len(r[3]) > target:
                lo = mid
            else:
                hi = mid
                res = r
            if res is not None and abs(len(res[3]) - target) < target * 0.05:
                break
        if res is None:
            res = cluster(P, N, UV, T, hi, ch)
    Pn, Nn, UVn, Tn = res

    # Neuen Puffer aufbauen: Geometrie + vorhandene Bilder
    out = bytearray()
    views, accs = [], []

    def add_view(data, target_kind=None):
        while len(out) % 4:
            out.append(0)
        v = {"buffer": 0, "byteOffset": len(out), "byteLength": len(data)}
        if target_kind:
            v["target"] = target_kind
        out.extend(data)
        views.append(v)
        return len(views) - 1

    def add_acc(arr, ctype, typ, kind, minmax=False):
        vi = add_view(arr.tobytes(), kind)
        a = {"bufferView": vi, "componentType": ctype, "count": int(arr.shape[0]), "type": typ}
        if minmax:
            a["min"] = arr.min(0).tolist()
            a["max"] = arr.max(0).tolist()
        accs.append(a)
        return len(accs) - 1

    a_pos = add_acc(Pn, 5126, "VEC3", 34962, True)
    a_nrm = add_acc(Nn, 5126, "VEC3", 34962)
    a_uv = add_acc(UVn, 5126, "VEC2", 34962)
    a_idx = add_acc(Tn.reshape(-1), 5125, "SCALAR", 34963)
    for img in j.get("images", []):
        bv = j["bufferViews"][img["bufferView"]]
        o = bv.get("byteOffset", 0)
        img["bufferView"] = add_view(b[o:o + bv["byteLength"]])
    while len(out) % 4:
        out.append(0)
    j["bufferViews"] = views
    j["accessors"] = accs
    j["buffers"] = [{"byteLength": len(out)}]
    prim["attributes"] = {"POSITION": a_pos, "NORMAL": a_nrm, "TEXCOORD_0": a_uv}
    prim["indices"] = a_idx
    j["meshes"] = [{"primitives": [prim], "name": j["meshes"][0].get("name", "mesh")}]
    js = json.dumps(j, separators=(",", ":")).encode()
    while len(js) % 4:
        js += b" "
    with open(dst, "wb") as f:
        f.write(struct.pack("<III", 0x46546C67, 2, 12 + 8 + len(js) + 8 + len(out)))
        f.write(struct.pack("<I", len(js)) + b"JSON" + js)
        f.write(struct.pack("<I", len(out)) + b"BIN\0" + bytes(out))
    print("%s: %d -> %d Dreiecke, %d Vertices" % (src.split("/")[-1], len(T), len(Tn), len(Pn)))


if __name__ == "__main__":
    main()
