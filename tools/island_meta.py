#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
《青屿·归零》岛屿区域元数据计算（land-based）

切分工具 tools/slice_island.py 产出的 5 个区域 GLB 里既有陆地，也有海面、海底。
旧版按「整块包围盒最长边 = 46m」逐区缩放，结果：
  · 陆地只占场地一小块（岛心 16.8m、风电 9m 深），四周露出大片空地面；
  · 各区缩放系数不同（0.030–0.057），同一座岛上的建筑大小不一致、整体偏小。

本脚本改为按「陆地」（去掉海面与海底的顶点）计算：
  · 全岛统一缩放 LAND_SCALE（= 0.09566 × 3.0 = 0.28698）：同一座岛同一比例，建筑大小各区一致；
  · center_x / center_z：陆地包围盒中心（关卡把陆地中心对到场地中央）；
  · ground_y：陆地面高度（2m 网格取每格最低顶点再取中位数）——陆地是平的，
    关卡用它把地面贴到 y=0，与玩家平地碰撞面一致。

用法（切完区之后运行一次，原地更新 regions_meta.json）：
    python tools/island_meta.py
"""
from __future__ import annotations

import json
import struct
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parent.parent
REGIONS_DIR = ROOT / "assets" / "models" / "island" / "regions"

# 全岛统一缩放：原始 1 单位 → 米。
# 2026-12-25 比例修正：旧版 0.09566 把 dock 陆地长边压到 48m，仓库建筑只有 2m 高，
# 1.75m 的机甲站在旁边跟仓库差不多高——明显失真。现整体放大 3 倍（WORLD_K = 3.0）：
# 全岛 549×398m、dock 陆地 144×67m、调度大厅 ~6.3m 高、储能主厂房 ~9m 高，
# 机甲身高 1.9m（人类 1.75m 略高一点），人与仓库的比例恢复正常。
WORLD_K = 3.0
LAND_SCALE = 0.09566 * WORLD_K

# 模型单位下的水位（海面平面 y≈10.0–11.2）与陆地判定阈值
WATER_TOP = 11.5
LAND_MIN_Y = 9.5
FLAT_WATER_MAX_THICKNESS = 2.0

CT = {5120: ("i1", 1), 5121: ("u1", 1), 5122: ("i2", 2), 5123: ("u2", 2), 5125: ("u4", 4), 5126: ("f4", 4)}
NC = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4}


def load_glb(path: Path):
    data = path.read_bytes()
    magic, _ver, _total = struct.unpack_from("<4sII", data, 0)
    if magic != b"glTF":
        raise ValueError("不是 GLB 文件: %s" % path)
    off = 12
    clen, _ctype = struct.unpack_from("<I4s", data, off)
    off += 8
    j = json.loads(data[off: off + clen].decode("utf-8"))
    off += clen
    blen, _btype = struct.unpack_from("<I4s", data, off)
    off += 8
    return j, data[off: off + blen]


def read_positions(j, binc, ai: int) -> np.ndarray:
    a = j["accessors"][ai]
    bv = j["bufferViews"][a["bufferView"]]
    dt, sz = CT[a["componentType"]]
    nc = NC[a["type"]]
    cnt = a["count"]
    base = bv.get("byteOffset", 0) + a.get("byteOffset", 0)
    return np.frombuffer(binc, dtype="<" + dt, count=cnt * nc, offset=base).reshape(cnt, nc)


def land_points(glb_path: Path) -> np.ndarray:
    """取出一个区域 GLB 里属于「陆地」的顶点（世界坐标，平铺输出无节点变换）。"""
    j, binc = load_glb(glb_path)
    chunks = []
    for n in j.get("nodes", []):
        if "mesh" not in n:
            continue
        for pr in j["meshes"][n["mesh"]]["primitives"]:
            pos = read_positions(j, binc, pr["attributes"]["POSITION"]).astype(np.float32)
            ymin = float(pos[:, 1].min())
            ymax = float(pos[:, 1].max())
            if ymax < LAND_MIN_Y:
                continue  # 海底 / 水下地形
            if ymax - ymin <= FLAT_WATER_MAX_THICKNESS and ymin >= LAND_MIN_Y:
                continue  # 平铺的海面
            lp = pos[pos[:, 1] >= LAND_MIN_Y]
            if len(lp):
                chunks.append(lp)
    if not chunks:
        raise RuntimeError("区域 GLB 里没有陆地顶点: %s" % glb_path)
    return np.concatenate(chunks, axis=0)


def compute_region(glb_path: Path) -> dict:
    L = land_points(glb_path)
    mn = L.min(axis=0)
    mx = L.max(axis=0)
    cx = float((mn[0] + mx[0]) * 0.5)
    cz = float((mn[2] + mx[2]) * 0.5)
    # 2m 网格（世界米）：每格取最低顶点作为地面高度，再取中位数当 ground_y
    gx = np.floor((L[:, 0] - cx) * LAND_SCALE / 2.0).astype(np.int64)
    gz = np.floor((L[:, 2] - cz) * LAND_SCALE / 2.0).astype(np.int64)
    ground: dict = {}
    for x, y, z in zip(gx, L[:, 1], gz):
        k = (int(x), int(z))
        if k not in ground or y < ground[k]:
            ground[k] = float(y)
    ground_y = float(np.median(list(ground.values())))
    return {
        "scale": LAND_SCALE,
        "center_x": round(cx, 1),
        "center_z": round(cz, 1),
        "ground_y": round(ground_y, 2),
        "land_xmin": round(float(mn[0]), 1),
        "land_xmax": round(float(mx[0]), 1),
        "land_zmin": round(float(mn[2]), 1),
        "land_zmax": round(float(mx[2]), 1),
        "land_span_x": round(float(mx[0] - mn[0]), 1),
        "land_span_z": round(float(mx[2] - mn[2]), 1),
    }


def main() -> int:
    meta_path = REGIONS_DIR / "regions_meta.json"
    meta = json.loads(meta_path.read_text(encoding="utf-8"))
    regions = meta.get("regions", {})
    meta["note"] = (
        "scale 为全岛统一缩放（同一座岛同一比例，建筑大小各区一致）；"
        "center_x / center_z 为陆地包围盒中心；ground_y 为陆地面高度（模型单位）——"
        "关卡用它把地面贴到 y=0。由 tools/island_meta.py 计算，切区后重跑。"
    )
    meta["land_scale"] = LAND_SCALE
    for rid in list(regions.keys()):
        glb = REGIONS_DIR / f"{rid}.glb"
        if not glb.exists():
            print("[skip] 缺少 %s" % glb)
            continue
        st = regions[rid]
        info = compute_region(glb)
        st.update(info)
        print(
            "[%-13s] scale=%.5f center=(%.1f, %.1f) ground_y=%.2f  land %.1f x %.1f m (世界)"
            % (
                rid,
                info["scale"],
                info["center_x"],
                info["center_z"],
                info["ground_y"],
                info["land_span_x"] * LAND_SCALE,
                info["land_span_z"] * LAND_SCALE,
            )
        )
    meta_path.write_text(json.dumps(meta, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print("已更新", meta_path)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
