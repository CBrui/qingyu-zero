#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
《青屿·归零》大地图切区工具

把 qingyu_island_full.glb（整座岛，881MB）按「最近区域中心」切成 5 个区域 GLB，
供五个关卡场景各自加载（全岛当大地图，按地形分区）。

做法：
  1. 读 GLB（JSON + BIN）
  2. 计算每个节点的世界矩阵（TRS，逐层累乘）
  3. 剔除与故事背景冲突的军机素材（名单见 tools/island_assets.py）
  4. 对每个 primitive 的每个三角形，用世界坐标三角心判断归属区域（Voronoi）
  5. 重建顶点（只保留被引用的顶点）、重建索引、丢弃未用的贴图/材质
  6. 把顶点变换烘焙到世界坐标，节点不再带变换（平铺输出）

用法：
    python tools/slice_island.py --src assets/models/island/qingyu_island_full.glb \
        --out-dir assets/models/island/regions
"""
from __future__ import annotations

import argparse
import io
import json
import struct
from pathlib import Path

import numpy as np

from island_assets import AIRCRAFT_MATERIALS

try:
    from PIL import Image as _PILImage
except Exception:  # 没装 Pillow 时退化为原图直出
    _PILImage = None

# 贴图最大边长（像素）：原图多为 2K/4K，110 张合计约 590MB；缩到 512 后每张几十 KB
MAX_TEX = 512
_TEX_CACHE: dict = {}

# glTF componentType -> (numpy dtype, 字节数)
CT = {
    5120: ("i1", 1),
    5121: ("u1", 1),
    5122: ("i2", 2),
    5123: ("u2", 2),
    5125: ("u4", 4),
    5126: ("f4", 4),
}
NC = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4}

# 五个区域中心（世界 XZ，单位与模型一致）
# 岛屿本体（白色基地）约在 X[-100,1180] Z[-280,480] 内；
# 把 5 个中心都放在岛内，按 Voronoi 把岛切成 5 块，每块带一小片近海。
REGION_CENTERS = {
    "dock": (540.0, 440.0),         # 岛南
    "solar_array": (140.0, 260.0),  # 岛西南
    "wind_slope": (180.0, -100.0),  # 岛西北
    "storage_core": (920.0, 180.0), # 岛东
    "nest": (540.0, 100.0),         # 岛心
}
REGION_ORDER = list(REGION_CENTERS.keys())

# 只保留「岛 + 少量近海」的范围（超出部分丢弃，避免每区背着一整片远海）
CLIP = {"xmin": -400.0, "xmax": 1480.0, "zmin": -580.0, "zmax": 780.0}

# 全岛统一缩放（原始 1 单位 → 米）：同一座岛同一比例，五个区的建筑/地形大小一致。
# 取 dock 陆地长边 501.8 单位 → 48.0m（= 关卡场地宽度）。meta 里的 center / ground_y
# 都按「陆地」（去掉海面与海底）计算，详见 tools/island_meta.py。
LAND_SCALE = 0.09566
LAND_MIN_Y = 9.5                 # 模型单位下的水位（海面平面 y≈10.0–11.2）
FLAT_WATER_MAX_THICKNESS = 2.0   # 厚度 ≤2 且整片在水位附近 → 视为平铺海面


# ----------------------------------------------------------------------------
# 读取
# ----------------------------------------------------------------------------
def load_glb(path: str):
    data = Path(path).read_bytes()
    magic, ver, total = struct.unpack_from("<4sII", data, 0)
    if magic != b"glTF":
        raise ValueError("不是 GLB 文件")
    off = 12
    clen, ctype = struct.unpack_from("<I4s", data, off)
    off += 8
    j = json.loads(data[off : off + clen].decode("utf-8"))
    off += clen
    blen, btype = struct.unpack_from("<I4s", data, off)
    off += 8
    binc = data[off : off + blen]
    return j, binc


def read_accessor(j, binc, ai):
    """按 accessor 读成 numpy 数组 (count, ncomp)。只处理紧凑布局。"""
    a = j["accessors"][ai]
    bv = j["bufferViews"][a["bufferView"]]
    dt, sz = CT[a["componentType"]]
    nc = NC[a["type"]]
    cnt = a["count"]
    stride = bv.get("byteStride") or (sz * nc)
    base = bv.get("byteOffset", 0) + a.get("byteOffset", 0)
    if stride == sz * nc:
        arr = np.frombuffer(binc, dtype=f"<{dt}", count=cnt * nc, offset=base).reshape(cnt, nc)
    else:
        raw = np.frombuffer(binc, dtype=np.uint8, count=stride * cnt, offset=base).reshape(cnt, stride)
        arr = raw[:, : sz * nc].copy().view(f"<{dt}").reshape(cnt, nc)
    return arr


def quat_to_rot(q):
    x, y, z, w = q
    return np.array(
        [
            [1 - 2 * (y * y + z * z), 2 * (x * y - z * w), 2 * (x * z + y * w)],
            [2 * (x * y + z * w), 1 - 2 * (x * x + z * z), 2 * (y * z - x * w)],
            [2 * (x * z - y * w), 2 * (y * z + x * w), 1 - 2 * (x * x + y * y)],
        ],
        dtype=np.float64,
    )


def world_matrices(j):
    """遍历节点树算世界矩阵（4x4）。"""
    nodes = j["nodes"]
    out = np.zeros((len(nodes), 4, 4), dtype=np.float64)
    done = np.zeros(len(nodes), dtype=bool)

    def local(n):
        m = np.eye(4, dtype=np.float64)
        if "translation" in n:
            t = np.eye(4, dtype=np.float64)
            t[:3, 3] = n["translation"]
            m = m @ t
        if "rotation" in n:
            r = np.eye(4, dtype=np.float64)
            r[:3, :3] = quat_to_rot(n["rotation"])
            m = m @ r
        if "scale" in n:
            s = np.eye(4, dtype=np.float64)
            s[0, 0], s[1, 1], s[2, 2] = n["scale"]
            m = m @ s
        return m

    def rec(i, parent, lm_cache={}):
        if i not in lm_cache:
            lm_cache[i] = local(nodes[i])
        w = parent @ lm_cache[i]
        out[i] = w
        done[i] = True
        for c in nodes[i].get("children", []):
            rec(c, w, lm_cache)

    for r in j["scenes"][j.get("scene", 0)]["nodes"]:
        rec(r, np.eye(4, dtype=np.float64), {})
    return out


# ----------------------------------------------------------------------------
# 区域判定
# ----------------------------------------------------------------------------
def make_centers():
    ids = REGION_ORDER
    c = np.array([REGION_CENTERS[k] for k in ids], dtype=np.float64)
    return ids, c


def assign_region(xz, centers):
    """xz: (N,2) 世界 XZ -> 区域下标数组 (N,)，-1 表示被裁剪掉（不在 CLIP 范围内）"""
    d = ((xz[:, None, :] - centers[None, :, :]) ** 2).sum(axis=2)
    idx = d.argmin(axis=1).astype(np.int32)
    keep = (
        (xz[:, 0] >= CLIP["xmin"])
        & (xz[:, 0] <= CLIP["xmax"])
        & (xz[:, 1] >= CLIP["zmin"])
        & (xz[:, 1] <= CLIP["zmax"])
    )
    idx[~keep] = -1
    return idx


# ----------------------------------------------------------------------------
# 写 GLB
# ----------------------------------------------------------------------------
class RegionBuilder:
    def __init__(self, j, binc, rid):
        self.src = j
        self.binc = binc
        self.rid = rid
        self.buf = bytearray()
        self.out = {
            "asset": {"version": "2.0", "generator": "qingyu-slice-island"},
            "scene": 0,
            "scenes": [{"nodes": []}],
            "nodes": [],
            "meshes": [],
            "materials": [],
            "textures": [],
            "images": [],
            "accessors": [],
            "bufferViews": [],
            "buffers": [{"byteLength": 0}],
        }
        self.mat_map = {}
        self.tex_map = {}
        self.img_map = {}
        self.parts = []
        self.stats = {"tris": 0, "verts": 0, "prims": 0}

    # -- 底层缓冲 ---------------------------------------------------------
    def add_view(self, data: bytes) -> int:
        while len(self.buf) % 4:
            self.buf.append(0)
        off = len(self.buf)
        self.buf.extend(data)
        self.out["bufferViews"].append(
            {"buffer": 0, "byteOffset": off, "byteLength": len(data), "target": 34962}
        )
        return len(self.out["bufferViews"]) - 1

    def add_acc(self, arr: np.ndarray, ctype: int, atype: str, minmax: bool = False) -> int:
        arr = np.ascontiguousarray(arr)
        vi = self.add_view(arr.tobytes())
        acc = {
            "bufferView": vi,
            "byteOffset": 0,
            "componentType": ctype,
            "count": int(arr.shape[0]),
            "type": atype,
        }
        if minmax:
            acc["min"] = [float(x) for x in arr.min(axis=0)]
            acc["max"] = [float(x) for x in arr.max(axis=0)]
        self.out["accessors"].append(acc)
        return len(self.out["accessors"]) - 1

    # -- 材质 / 贴图重映射 -------------------------------------------------
    def _encode_image(self, ii):
        if ii in _TEX_CACHE:
            return _TEX_CACHE[ii]
        img = self.src["images"][ii]
        bv = self.src["bufferViews"][img["bufferView"]]
        off = bv.get("byteOffset", 0)
        raw = self.binc[off : off + bv["byteLength"]]
        mime = img.get("mimeType", "image/jpeg")
        data, out_mime = raw, mime
        if _PILImage is not None and MAX_TEX > 0:
            try:
                im = _PILImage.open(io.BytesIO(raw))
                w, h = im.size
                if max(w, h) > MAX_TEX:
                    s = MAX_TEX / float(max(w, h))
                    im2 = im.resize((max(1, int(w * s)), max(1, int(h * s))), _PILImage.LANCZOS)
                    buf = io.BytesIO()
                    if mime == "image/png" and im.mode in ("RGBA", "LA"):
                        im2.save(buf, format="PNG")
                        out_mime = "image/png"
                    else:
                        im2.convert("RGB").save(buf, format="JPEG", quality=86)
                        out_mime = "image/jpeg"
                    data = buf.getvalue()
            except Exception:
                pass
        _TEX_CACHE[ii] = (data, out_mime)
        return _TEX_CACHE[ii]

    def _img(self, ii):
        if ii in self.img_map:
            return self.img_map[ii]
        data, mime = self._encode_image(ii)
        vi = self.add_view(data)
        self.out["images"].append({"bufferView": vi, "mimeType": mime})
        self.img_map[ii] = len(self.out["images"]) - 1
        return self.img_map[ii]

    def _tex(self, ti):
        if ti in self.tex_map:
            return self.tex_map[ti]
        t = self.src["textures"][ti]
        nt = {}
        if "sampler" in t:
            nt["sampler"] = t["sampler"]
        if "source" in t:
            nt["source"] = self._img(t["source"])
        elif "extensions" in t:
            nt["extensions"] = t["extensions"]
        self.out["textures"].append(nt)
        self.tex_map[ti] = len(self.out["textures"]) - 1
        return self.tex_map[ti]

    def _mat(self, mi):
        if mi is None:
            return None
        if mi in self.mat_map:
            return self.mat_map[mi]
        m = json.loads(json.dumps(self.src["materials"][mi]))

        def remap_tex(t):
            if not isinstance(t, dict) or "index" not in t:
                return t
            nt = dict(t)
            nt["index"] = self._tex(t["index"])
            return nt

        pbr = m.get("pbrMetallicRoughness", {})
        for k in ("baseColorTexture", "metallicRoughnessTexture"):
            if k in pbr:
                pbr[k] = remap_tex(pbr[k])
        for k in ("normalTexture", "occlusionTexture", "emissiveTexture"):
            if k in m:
                m[k] = remap_tex(m[k])
        self.out["materials"].append(m)
        self.mat_map[mi] = len(self.out["materials"]) - 1
        return self.mat_map[mi]

    # -- 收集 primitive（最后按材质合并成一个 mesh 的多个 surface）----------
    def add_primitive(self, name, material, pos, nrm, uv, tris):
        """pos/nrm/uv 已是世界坐标(只留被引用顶点)，tris 是 (m,3) 新索引。"""
        self.parts.append(
            (
                material,
                np.ascontiguousarray(pos, dtype=np.float32),
                np.ascontiguousarray(nrm, dtype=np.float32) if nrm is not None else None,
                np.ascontiguousarray(uv, dtype=np.float32) if uv is not None else None,
                np.ascontiguousarray(tris, dtype=np.uint32),
            )
        )
        self.stats["tris"] += int(len(tris))
        self.stats["verts"] += int(len(pos))
        self.stats["prims"] += 1

    def finalize(self):
        """同一区同材质的 primitive 合并到一个 mesh 下（多 surface），大幅减少节点数。"""
        groups: dict = {}
        for material, pos, nrm, uv, tris in self.parts:
            groups.setdefault(material, []).append((pos, nrm, uv, tris))
        prims = []
        for material, items in groups.items():
            off = 0
            pl, nl, ul, tl = [], [], [], []
            for pos, nrm, uv, tris in items:
                pl.append(pos)
                nl.append(nrm if nrm is not None else np.zeros_like(pos))
                ul.append(uv if uv is not None else np.zeros((len(pos), 2), dtype=np.float32))
                tl.append(tris + off)
                off += len(pos)
            pos_a = np.concatenate(pl)
            nrm_a = np.concatenate(nl)
            uv_a = np.concatenate(ul)
            tris_a = np.concatenate(tl).astype(np.uint32)
            attrs = {"POSITION": self.add_acc(pos_a, 5126, "VEC3", minmax=True)}
            attrs["NORMAL"] = self.add_acc(nrm_a, 5126, "VEC3")
            attrs["TEXCOORD_0"] = self.add_acc(uv_a, 5126, "VEC2")
            flat = tris_a.reshape(-1, 1)
            if int(flat.max()) > 65535:
                idx_acc = self.add_acc(flat, 5125, "SCALAR")
            else:
                idx_acc = self.add_acc(flat.astype(np.uint16), 5123, "SCALAR")
            prim = {"attributes": attrs, "indices": idx_acc, "mode": 4}
            mat = self._mat(material)
            if mat is not None:
                prim["material"] = mat
            prims.append(prim)
        self.out["meshes"].append({"name": self.rid + "_terrain", "primitives": prims})
        self.out["nodes"].append({"mesh": 0, "name": self.rid + "_terrain"})
        self.out["scenes"][0]["nodes"].append(0)
        self.parts = []

    # -- 保存 --------------------------------------------------------------
    def save(self, path: Path):
        if self.parts:
            self.finalize()
        while len(self.buf) % 4:
            self.buf.append(0)
        self.out["buffers"][0]["byteLength"] = len(self.buf)
        if self.src.get("samplers"):
            self.out["samplers"] = self.src["samplers"]
        # 只保留真实用到的段
        for k in ("materials", "textures", "images"):
            if not self.out[k]:
                self.out.pop(k)
        jb = json.dumps(self.out, separators=(",", ":"), ensure_ascii=False).encode("utf-8")
        while len(jb) % 4:
            jb += b" "
        binb = bytes(self.buf)
        total = 12 + 8 + len(jb) + 8 + len(binb)
        with open(path, "wb") as f:
            f.write(struct.pack("<4sII", b"glTF", 2, total))
            f.write(struct.pack("<I4s", len(jb), b"JSON"))
            f.write(jb)
            f.write(struct.pack("<I4s", len(binb), b"BIN\x00"))
            f.write(binb)


# ----------------------------------------------------------------------------
# 主流程
# ----------------------------------------------------------------------------
def simplify_primitive(pos, nrm, uv, tris, cell):
    """顶点聚类简化：按 cell 大小把顶点合并，丢弃退化三角形。

    只用于「小体积、超高面数」的装饰物件（建筑设备等），地形大网格不动。
    """
    key = np.floor(pos / cell).astype(np.int64)
    uniq, inv = np.unique(key, axis=0, return_inverse=True)
    nn = len(uniq)
    cnt = np.bincount(inv, minlength=nn).astype(np.float64)
    cnt = np.maximum(cnt, 1.0)
    new_pos = np.stack(
        [np.bincount(inv, weights=pos[:, k], minlength=nn) / cnt for k in range(3)], axis=1
    )
    new_nrm = None
    if nrm is not None:
        new_nrm = np.stack(
            [np.bincount(inv, weights=nrm[:, k], minlength=nn) / cnt for k in range(3)], axis=1
        )
        ln = np.linalg.norm(new_nrm, axis=1, keepdims=True)
        new_nrm = new_nrm / np.maximum(ln, 1e-9)
    new_uv = None
    if uv is not None:
        new_uv = np.stack(
            [np.bincount(inv, weights=uv[:, k], minlength=nn) / cnt for k in range(2)], axis=1
        )
    nt = inv[tris]
    ok = (nt[:, 0] != nt[:, 1]) & (nt[:, 1] != nt[:, 2]) & (nt[:, 0] != nt[:, 2])
    nt = nt[ok]
    return new_pos, new_nrm, new_uv, nt


# 触发简化的阈值：三角形数 > 该值 且 物件水平跨度 < SIMPLIFY_MAX_EXT
SIMPLIFY_MIN_TRIS = 4000
SIMPLIFY_MAX_EXT = 200.0
SIMPLIFY_RES = 48.0  # 每物件按最长边分成多少格


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--src", default="assets/models/island/qingyu_island_full.glb")
    ap.add_argument("--out-dir", default="assets/models/island/regions")
    args = ap.parse_args()

    j, binc = load_glb(args.src)
    wm = world_matrices(j)
    nodes = j["nodes"]
    meshes = j["meshes"]
    ids, centers = make_centers()

    builders = {rid: RegionBuilder(j, binc, rid) for rid in ids}
    # 每区顶点 Y/XZ 范围统计（用于关卡摆放）
    bounds = {rid: {"xmin": 1e18, "xmax": -1e18, "ymin": 1e18, "ymax": -1e18, "zmin": 1e18, "zmax": -1e18} for rid in ids}
    land_bounds = {rid: {"xmin": 1e18, "xmax": -1e18, "zmin": 1e18, "zmax": 1e18} for rid in ids}
    land_pts = {rid: [] for rid in ids}
    y_samples = {rid: [] for rid in ids}

    total_tris = 0
    skipped_aircraft = {"prims": 0, "tris": 0}
    for ni, n in enumerate(nodes):
        if "mesh" not in n:
            continue
        M = wm[ni]
        R = M[:3, :3]
        t = M[:3, 3]
        # 法线变换：旋转部分归一化（忽略非均匀缩放误差）
        Rn = R / np.maximum(np.linalg.norm(R, axis=0, keepdims=True), 1e-9)
        mesh = meshes[n["mesh"]]
        nm = n.get("name", f"node{ni}")
        for pi, pr in enumerate(mesh["primitives"]):
            # 与故事背景冲突的军机素材（3d66 素材包夹带的战斗机 / 运输机编队），
            # 名单见 tools/island_assets.py；与 tools/island_cleanup.py 保持一致，
            # 保证「重切整岛」和「就地清理 region GLB」两种入口结果相同。
            mi = pr.get("material")
            if mi is not None and j["materials"][mi].get("name", "") in AIRCRAFT_MATERIALS:
                skipped_aircraft["prims"] += 1
                skipped_aircraft["tris"] += int(j["accessors"][pr["indices"]]["count"] // 3)
                continue
            pos = read_accessor(j, binc, pr["attributes"]["POSITION"]).astype(np.float64)
            wpos = pos @ R.T + t
            idx = read_accessor(j, binc, pr["indices"]).reshape(-1).astype(np.int64)
            tris_all = idx.reshape(-1, 3)
            total_tris += len(tris_all)
            centers_t = wpos[tris_all].mean(axis=1)
            reg = assign_region(centers_t[:, [0, 2]], centers)

            nrm = uv = None
            if "NORMAL" in pr["attributes"]:
                nrm = read_accessor(j, binc, pr["attributes"]["NORMAL"]).astype(np.float64) @ Rn.T
            if "TEXCOORD_0" in pr["attributes"]:
                uv = read_accessor(j, binc, pr["attributes"]["TEXCOORD_0"])

            for ri, rid in enumerate(ids):
                sel = reg == ri
                if not sel.any():
                    continue
                tris_keep = tris_all[sel]
                used, inv = np.unique(tris_keep, return_inverse=True)
                new_tris = inv.reshape(-1, 3)
                new_pos = wpos[used]
                new_nrm = nrm[used] if nrm is not None else None
                new_uv = uv[used] if uv is not None else None
                # 高面数小物件做顶点聚类简化（地形/海面不动）
                ext = float(
                    max(
                        new_pos[:, 0].max() - new_pos[:, 0].min(),
                        new_pos[:, 2].max() - new_pos[:, 2].min(),
                    )
                )
                if len(new_tris) > SIMPLIFY_MIN_TRIS and ext < SIMPLIFY_MAX_EXT:
                    cell = max(ext / SIMPLIFY_RES, 0.25)
                    new_pos, new_nrm, new_uv, new_tris = simplify_primitive(
                        new_pos, new_nrm, new_uv, new_tris, cell
                    )
                    if len(new_tris) == 0:
                        continue
                builders[rid].add_primitive(
                    f"{nm}_{pi}" if len(mesh["primitives"]) > 1 else nm,
                    pr.get("material"),
                    new_pos,
                    new_nrm,
                    new_uv,
                    new_tris,
                )
                b = bounds[rid]
                b["xmin"] = min(b["xmin"], float(new_pos[:, 0].min()))
                b["xmax"] = max(b["xmax"], float(new_pos[:, 0].max()))
                b["ymin"] = min(b["ymin"], float(new_pos[:, 1].min()))
                b["ymax"] = max(b["ymax"], float(new_pos[:, 1].max()))
                b["zmin"] = min(b["zmin"], float(new_pos[:, 2].min()))
                b["zmax"] = max(b["zmax"], float(new_pos[:, 2].max()))
                if len(new_pos) > 0:
                    step = max(1, len(new_pos) // 2000)
                    y_samples[rid].append(new_pos[::step, 1])
                    # 陆地判定：去掉海底（最高点低于水位）与平铺海面（薄片且在水位附近）
                    py_min = float(new_pos[:, 1].min())
                    py_max = float(new_pos[:, 1].max())
                    is_seafloor = py_max < LAND_MIN_Y
                    is_flat_water = (py_max - py_min) <= FLAT_WATER_MAX_THICKNESS and py_min >= LAND_MIN_Y
                    if not is_seafloor and not is_flat_water:
                        lp = new_pos[new_pos[:, 1] >= LAND_MIN_Y]
                        if len(lp):
                            land_pts[rid].append(lp)
                            lb = land_bounds[rid]
                            lb["xmin"] = min(lb["xmin"], float(lp[:, 0].min()))
                            lb["xmax"] = max(lb["xmax"], float(lp[:, 0].max()))
                            lb["zmin"] = min(lb["zmin"], float(lp[:, 2].min()))
                            lb["zmax"] = max(lb["zmax"], float(lp[:, 2].max()))

    out_dir = Path(args.out_dir)
    out_dir.mkdir(parents=True, exist_ok=True)
    meta = {}
    for rid in ids:
        p = out_dir / f"{rid}.glb"
        builders[rid].save(p)
        st = dict(builders[rid].stats)
        st.update({k: round(v, 1) for k, v in bounds[rid].items()})
        st["size_mb"] = round(p.stat().st_size / 1024 / 1024, 1)
        b = bounds[rid]
        span_x = b["xmax"] - b["xmin"]
        span_z = b["zmax"] - b["zmin"]
        ys = np.concatenate(y_samples[rid]) if y_samples[rid] else np.array([0.0])
        lb = land_bounds[rid]
        land_cx = (lb["xmin"] + lb["xmax"]) * 0.5
        land_cz = (lb["zmin"] + lb["zmax"]) * 0.5
        # 陆地面高度：2m 网格（按 LAND_SCALE 换算成米）每格取最低顶点，再取中位数
        if land_pts[rid]:
            L = np.concatenate(land_pts[rid], axis=0)
            gx = np.floor((L[:, 0] - land_cx) * LAND_SCALE / 2.0).astype(np.int64)
            gz = np.floor((L[:, 2] - land_cz) * LAND_SCALE / 2.0).astype(np.int64)
            ground = {}
            for cx_, cy_, cz_ in zip(gx, L[:, 1], gz):
                k = (int(cx_), int(cz_))
                if k not in ground or cy_ < ground[k]:
                    ground[k] = float(cy_)
            ground_y = float(np.median(list(ground.values())))
        else:
            ground_y = float(np.median(ys))
        st["scale"] = LAND_SCALE                         # 全岛统一缩放（关卡里直接乘）
        st["center_x"] = round(float(land_cx), 1)        # 陆地包围盒中心
        st["center_z"] = round(float(land_cz), 1)
        st["ground_y"] = round(ground_y, 2)              # 陆地面高度（模型单位，关卡贴到 y=0）
        st["y_median"] = round(float(np.median(ys)), 1)  # 全部顶点中位数（参考）
        st["span_x"] = round(span_x, 1)
        st["span_z"] = round(span_z, 1)
        st["land_span_x"] = round(lb["xmax"] - lb["xmin"], 1)
        st["land_span_z"] = round(lb["zmax"] - lb["zmin"], 1)
        meta[rid] = st
        print(f"[{rid:13s}] tris={st['tris']:>7} verts={st['verts']:>8} prims={st['prims']:>4} "
              f"size={st['size_mb']:>6}MB  X[{st['xmin']:.0f},{st['xmax']:.0f}] "
              f"Y[{st['ymin']:.0f},{st['ymax']:.0f}] Z[{st['zmin']:.0f},{st['zmax']:.0f}]")

    (out_dir / "regions_meta.json").write_text(
        json.dumps({"source": args.src, "total_tris": total_tris, "regions": meta}, ensure_ascii=False, indent=2),
        encoding="utf-8",
    )
    print(f"\n总三角形 {total_tris}，输出 {len(ids)} 个区域 GLB 到 {out_dir}")
    print(f"已剔除军机素材 {skipped_aircraft['prims']} 个 primitive / "
          f"{skipped_aircraft['tris']} 三角形（名单：tools/island_assets.py）")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
