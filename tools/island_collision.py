#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""从 5 个区域地形 GLB 生成碰撞数据 colliders.json（障碍矩形 + 岸线围墙）。

关卡里的地形（assets/models/island/regions/*.glb）是整座岛按区域切出来的「视觉模型」，
原本没有碰撞。本工具把模型栅格化成 1m 网格，输出两类轴对齐碰撞盒（世界坐标，场地中心为
原点，地面 y=0）：

  · obstacles —— 高出地面的几何（建筑 / 平台 / 太阳能板 / 岩石 / 陡坡），合并成矩形，
                 高度取矩形内最高点；玩家 / 敌人会被挡住。
  · shore     —— 陆地边缘一圈矮墙（厚 SHORE_THICKNESS、高 SHORE_HEIGHT），
                 挡住玩家走进海里。

输出：assets/models/island/regions/colliders.json
用法：python tools/island_collision.py [--check]
      依赖 numpy（仅生成时用；游戏运行不需要）。--check 只打印统计、不写文件。
"""
import json
import os
import struct
import sys

import numpy as np

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
META_PATH = os.path.join(ROOT, "assets", "models", "island", "regions", "regions_meta.json")
OUT_PATH = os.path.join(ROOT, "assets", "models", "island", "regions", "colliders.json")
CLEANUP_PATH = os.path.join(ROOT, "assets", "models", "island", "regions", "cleanup_report.json")
WORLD_K = 3.0               # 与 LevelBase.WORLD_K 一致：人工补建的检修设施 / 风机剪影按此放大
REGIONS = ["dock", "solar_array", "wind_slope", "storage_core", "nest"]

# 与 tools/island_meta.py 保持一致：全岛统一缩放（0.09566 × 3.0）+ 陆地判定
SCALE = 0.28698
LAND_MIN_Y = 9.5
FLAT_WATER_MAX_THICKNESS = 2.0

CELL = 0.5                  # 栅格边长（米）：2026-12-25 从 1m 加密到 0.5m，避免建筑碰撞盒缩进墙体
OBSTACLE_MARGIN = 0.25      # 障碍盒四周外扩（米）：= CELL/2，保证碰撞盒边界永远不缩进建筑内部（不穿模）
OBSTACLE_HEIGHT = 0.7       # 高出地面超过此值视为障碍（角色 2.7m，抬腿过不去）
LAND_SURFACE_MIN = -0.25    # 陆地表面低于此值的格子算海（岸坡不算陆地）
SHORE_THICKNESS = 1.0       # 岸线围墙厚度（米，中心压在陆地边缘上；1.0m 防止冲刺时从转角缝隙挤出去）
SHORE_HEIGHT = 3.0          # 岸线围墙高度（米）
ARENA_HALF = 72.0           # 场地半宽（= LevelBase.ARENA）：超出部分玩家到不了，岸线墙不再生成

CT = {5120: ("i1", 1), 5121: ("u1", 1), 5122: ("i2", 2), 5123: ("u2", 2), 5125: ("u4", 4), 5126: ("f4", 4)}
NC = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4}


def load_glb(path):
    data = open(path, "rb").read()
    off = 12
    clen, _ctype = struct.unpack_from("<I4s", data, off)
    off += 8
    j = json.loads(data[off:off + clen].decode("utf-8"))
    off += clen
    blen, _btype = struct.unpack_from("<I4s", data, off)
    off += 8
    return j, data[off:off + blen]


def accessor(j, binc, ai):
    a = j["accessors"][ai]
    bv = j["bufferViews"][a["bufferView"]]
    dt, _sz = CT[a["componentType"]]
    nc = NC[a["type"]]
    cnt = a["count"]
    base = bv.get("byteOffset", 0) + a.get("byteOffset", 0)
    return np.frombuffer(binc, dtype="<" + dt, count=cnt * nc, offset=base).reshape(cnt, nc)


def region_tris(rid, meta):
    """返回该区全部非海底三角形的世界坐标 (N,3,3)、是否陆地 / 是否平铺水面 掩码，
    以及平铺水面用到的材质名（关卡里会把这些材质换成动态海水着色器）。"""
    m = meta[rid]
    cx, cz, gy = m["center_x"], m["center_z"], m["ground_y"]
    j, binc = load_glb(os.path.join(ROOT, "assets", "models", "island", "regions", rid + ".glb"))
    node = j["nodes"][0]
    mesh = j["meshes"][node["mesh"]]
    mats = j.get("materials", [])
    out_tris, out_land, out_water = [], [], []
    water_mats = []
    for pr in mesh["primitives"]:
        pos = accessor(j, binc, pr["attributes"]["POSITION"]).astype(np.float64)
        if "indices" in pr:
            idx = accessor(j, binc, pr["indices"]).astype(np.int64).reshape(-1)
        else:
            idx = np.arange(len(pos), dtype=np.int64)
        tri = idx.reshape(-1, 3)
        if len(tri) == 0:
            continue
        py_min = float(pos[:, 1].min())
        py_max = float(pos[:, 1].max())
        if py_max < LAND_MIN_Y:          # 海底：不算陆地
            continue
        is_flat_water = (py_max - py_min) <= FLAT_WATER_MAX_THICKNESS and py_min >= LAND_MIN_Y
        # 整片海面：又平又薄、高度在水位带内（模型 y 10.0–11.2）、且水平方向铺得很开（≥ 30m）
        span_x = (float(pos[:, 0].max()) - float(pos[:, 0].min())) * SCALE
        span_z = (float(pos[:, 2].max()) - float(pos[:, 2].min())) * SCALE
        if is_flat_water and py_min >= 9.8 and py_max <= 11.6 and max(span_x, span_z) >= 30.0:
            mi = pr.get("material")
            if mi is not None and mats[mi].get("name"):
                water_mats.append(mats[mi]["name"])
        w = np.stack([(pos[:, 0] - cx) * SCALE, (pos[:, 1] - gy) * SCALE, (pos[:, 2] - cz) * SCALE], axis=1)
        t = w[tri]
        out_tris.append(t)
        out_land.append(np.full(len(tri), not is_flat_water, dtype=bool))
        out_water.append(np.full(len(tri), is_flat_water, dtype=bool))
    return np.concatenate(out_tris), np.concatenate(out_land), np.concatenate(out_water), sorted(set(water_mats))


def rasterize(tris, cell=CELL, mode="max"):
    """把三角形按 XZ 投影栅格化：对每个覆盖到的格子用重心插值取高度。

    mode='max' 取最高表面（地面 / 屋顶 / 障碍）；mode='min' 取最低表面。
    返回 {(i, j): y}，格子 (i,j) 覆盖 x∈[i*cell,(i+1)*cell)、z∈[j*cell,(j+1)*cell)。
    """
    res = {}
    if len(tris) == 0:
        return res
    x = tris[:, :, 0]
    y = tris[:, :, 1]
    z = tris[:, :, 2]
    xmin = np.floor(x.min(axis=1) / cell).astype(np.int64)
    xmax = np.floor(x.max(axis=1) / cell).astype(np.int64)
    zmin = np.floor(z.min(axis=1) / cell).astype(np.int64)
    zmax = np.floor(z.max(axis=1) / cell).astype(np.int64)
    ax, az = x[:, 0], z[:, 0]
    bx, bz = x[:, 1], z[:, 1]
    cx, cz = x[:, 2], z[:, 2]
    ay, by, cy = y[:, 0], y[:, 1], y[:, 2]
    den = (bz - cz) * (ax - cx) + (cx - bx) * (az - cz)
    for k in range(len(tris)):
        d = den[k]
        if abs(d) < 1e-12:
            # 垂直墙面在 XZ 上的投影退化成线：只标顶点所在格
            for v in range(3):
                i = int(np.floor(x[k, v] / cell))
                jj = int(np.floor(z[k, v] / cell))
                yy = float(y[k, v])
                cur = res.get((i, jj))
                if cur is None or (mode == "max" and yy > cur) or (mode == "min" and yy < cur):
                    res[(i, jj)] = yy
            continue
        for i in range(int(xmin[k]), int(xmax[k]) + 1):
            px = (i + 0.5) * cell
            for jj in range(int(zmin[k]), int(zmax[k]) + 1):
                pz = (jj + 0.5) * cell
                w0 = ((bz[k] - cz[k]) * (px - cx[k]) + (cx[k] - bx[k]) * (pz - cz[k])) / d
                w1 = ((cz[k] - az[k]) * (px - cx[k]) + (ax[k] - cx[k]) * (pz - cz[k])) / d
                w2 = 1.0 - w0 - w1
                if w0 >= -1e-9 and w1 >= -1e-9 and w2 >= -1e-9:
                    yy = float(w0 * ay[k] + w1 * by[k] + w2 * cy[k])
                    cur = res.get((i, jj))
                    if cur is None or (mode == "max" and yy > cur) or (mode == "min" and yy < cur):
                        res[(i, jj)] = yy
    return res


def rect_decompose(cells):
    """把 1m 格集合拆成尽量大的轴对齐矩形（贪心：先向右扩，再整行向下扩）。
    返回 [(i, j, w, d)]（格坐标）。"""
    cells = set(cells)
    rects = []
    for (i, j) in sorted(cells, key=lambda c: (c[1], c[0])):
        if (i, j) not in cells:
            continue
        w = 1
        while (i + w, j) in cells:
            w += 1
        d = 1
        while all((i + k, j + d) in cells for k in range(w)):
            d += 1
        for dj in range(d):
            for di in range(w):
                cells.discard((i + di, j + dj))
        rects.append((i, j, w, d))
    return rects


def shore_boxes(land, cell=CELL):
    """岸线围墙：返回世界坐标矩形 (cx, cz, w, d)。
    · 北 / 南边：沿 x 合并成整段；· 东 / 西边：沿 z 合并成整段。
    只生成 |中心| ≤ ARENA_HALF + 0.5 范围内的（场地外有场地边界墙兜底）。"""
    boxes = []
    rows = {}
    for (i, j) in land:
        rows.setdefault(j, set()).add(i)
    # 北边 / 南边
    for j, cols in rows.items():
        for side, dz in ((-1, -1), (1, 1)):
            runs = []
            start = None
            prev = None
            for i in sorted(cols):
                if (i, j + dz) in land:
                    # 遇到内侧格：先把已经连续的一段边界收尾（此前直接置空会丢掉整段围墙）
                    if start is not None:
                        runs.append((start, prev))
                        start = None
                        prev = None
                    continue
                if start is None:
                    start = i
                elif i != prev + 1:
                    runs.append((start, prev))
                    start = i
                prev = i
            if start is not None:
                runs.append((start, prev))
            for (a, b) in runs:
                cx = (a + b + 1) * cell * 0.5
                cz = (j + 1) * cell if dz > 0 else j * cell
                if abs(cx) <= ARENA_HALF + 0.5 and abs(cz) <= ARENA_HALF + 0.5:
                    boxes.append((round(cx, 2), round(cz, 2), round((b - a + 1) * cell, 2), SHORE_THICKNESS))
    # 东边 / 西边
    cols_map = {}
    for (i, j) in land:
        cols_map.setdefault(i, set()).add(j)
    for i, rows_ in cols_map.items():
        for side, dx in ((-1, -1), (1, 1)):
            runs = []
            start = None
            prev = None
            for j in sorted(rows_):
                if (i + dx, j) in land:
                    if start is not None:
                        runs.append((start, prev))
                        start = None
                        prev = None
                    continue
                if start is None:
                    start = j
                elif j != prev + 1:
                    runs.append((start, prev))
                    start = j
                prev = j
            if start is not None:
                runs.append((start, prev))
            for (a, b) in runs:
                cx = (i + 1) * cell if dx > 0 else i * cell
                cz = (a + b + 1) * cell * 0.5
                if abs(cx) <= ARENA_HALF + 0.5 and abs(cz) <= ARENA_HALF + 0.5:
                    boxes.append((round(cx, 2), round(cz, 2), SHORE_THICKNESS, round((b - a + 1) * cell, 2)))
    return boxes


def build_region(rid, meta):
    tris, is_land, is_water, water_mats = region_tris(rid, meta)
    land_tris = tris[is_land]
    surf = rasterize(land_tris, CELL, "max")
    land = {k: v for k, v in surf.items() if v >= LAND_SURFACE_MIN}
    hi_mask = (tris[:, :, 1].max(axis=1) > OBSTACLE_HEIGHT) & (~is_water)
    # 只保留格心高度真的高出地面一个台阶的格子（贴地的坡脚 / 边角插值 < 0.7m 的不算障碍，
    # 也避免出现高度 ≤0 的无效碰撞盒）
    occ = {k: v for k, v in rasterize(tris[hi_mask], CELL, "max").items() if v > OBSTACLE_HEIGHT}
    # 障碍矩形：高度取矩形内最高格
    obstacles = []
    for (i, j, w, d) in rect_decompose(occ.keys()):
        h = max(occ[(i + di, j + dj)] for dj in range(d) for di in range(w))
        cx = (i + w * 0.5) * CELL
        cz = (j + d * 0.5) * CELL
        # 外扩 OBSTACLE_MARGIN：栅格中心采样最多会缩进建筑 0.5 格，外扩半个格距后碰撞盒
        # 一定落在墙体外侧（最多多出 0.5m 的缓冲），机甲（胶囊半径 0.6m）贴墙也不会穿模
        obstacles.append([round(cx, 2), round(cz, 2), round(w * CELL + OBSTACLE_MARGIN * 2, 2),
                          round(d * CELL + OBSTACLE_MARGIN * 2, 2), round(h, 2)])
    obstacles.sort(key=lambda r: (-r[2] * r[3], r[1], r[0]))
    # 人工补建的实体设施（检修平台上的检修柜、风电远景风机的塔筒）也是硬碰撞，
    # 否则机体会直接穿过它们（穿模）；尺寸与 LevelBase._build_replacement_props / _build_region_flavor 一致
    prop_obs = prop_obstacles(rid)
    obstacles.extend(prop_obs)
    obstacles.sort(key=lambda r: (-r[2] * r[3], r[1], r[0]))
    shore = shore_boxes(land, CELL)
    # 1m 可行走格（格心落在 0.5m 陆地格上）：关卡运行时判断「机甲是否在水上」的兜底依据
    walk = sorted({(int(np.floor((i * CELL) / 1.0)), int(np.floor((j * CELL) / 1.0)))
                   for (i, j) in land if (2 * int(np.floor((i * CELL) / 1.0)) + 1,
                                          2 * int(np.floor((j * CELL) / 1.0)) + 1) in land})
    return {
        "land_cells": len(land),
        "obstacle_cells": len(occ),
        "obstacles": obstacles,
        "shore": [list(b) for b in shore],
        "walk": [[int(i), int(j)] for (i, j) in walk],
        "prop_obstacles": len(prop_obs),
        "water_materials": water_mats,
    }


def prop_obstacles(rid):
    """检修平台上的检修柜 + 风电坡地的远景风机塔筒 → 轴对齐障碍盒 [cx, cz, w, d, h]。"""
    out = []
    try:
        rep = json.load(open(CLEANUP_PATH, encoding="utf-8"))
    except Exception:
        rep = {}
    k = WORLD_K
    for c in rep.get("regions", {}).get(rid, {}).get("clusters", []):
        center = c.get("center", [])
        if len(center) < 2:
            continue
        sz = c.get("size_m", [2.0 * k, 2.0 * k])
        w = min(max(float(sz[0]), 1.4 * k), 4.2 * k)
        bw = min(w * 0.52, 1.15 * k)
        out.append([round(float(center[0]), 2), round(float(center[1]), 2),
                    round(bw, 2), round(0.58 * k, 2), round(1.06 * k, 2)])
    if rid == "wind_slope":
        for sx in (-18.0 * k, 17.0 * k):
            out.append([round(sx, 2), round(-14.0 * k, 2), 1.4, 1.4, round(6.4 * k, 2)])
    return out


def main():
    check_only = "--check" in sys.argv
    meta = json.load(open(META_PATH, encoding="utf-8"))["regions"]
    out = {
        "meta": {
            "cell": CELL,
            "obstacle_margin": OBSTACLE_MARGIN,
            "obstacle_height": OBSTACLE_HEIGHT,
            "shore_thickness": SHORE_THICKNESS,
            "shore_height": SHORE_HEIGHT,
            "land_surface_min": LAND_SURFACE_MIN,
            "walk_cell": 1.0,
            "note": "世界坐标（场地中心为原点、地面 y=0，与 LevelBase._build_island_terrain 放置一致）。"
                    "obstacles: [cx, cz, w(x), d(z), h]（地形建筑 + 检修柜 / 风机塔筒等实体设施）；"
                    "shore: [cx, cz, w, d]（高 shore_height）；"
                    "walk: 1m 可行走格 [i,j]（x∈[i,i+1)、z∈[j,j+1)），关卡用来防止机甲走进海里；"
                    "water_materials: 模型里平铺水面的材质名（关卡用动态海水着色器替换）。"
                    "由 tools/island_collision.py 从区域 GLB 栅格化生成，切区后重跑。",
        },
        "regions": {},
    }
    for rid in REGIONS:
        r = build_region(rid, meta)
        out["regions"][rid] = r
        print("%-12s 陆地 %4d 格  障碍 %3d 格 → %2d 个矩形（含设施 %d）  岸线 %3d 段  可行走 %4d 格  最高 %.1fm" % (
            rid, r["land_cells"], r["obstacle_cells"], len(r["obstacles"]), r["prop_obstacles"],
            len(r["shore"]), len(r["walk"]), max([o[4] for o in r["obstacles"]] or [0.0])))
    if not check_only:
        with open(OUT_PATH, "w", encoding="utf-8", newline="\n") as f:
            json.dump(out, f, ensure_ascii=False, indent=1)
            f.write("\n")
        print("written", os.path.relpath(OUT_PATH, ROOT))


if __name__ == "__main__":
    main()
