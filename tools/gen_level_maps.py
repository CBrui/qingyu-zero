#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""生成每个区域的「全局地图」贴图 + 整岛缩略图（HUD 按 M 打开的地图界面用）。

输入（都是仓库里已有的数据，不依赖原始 881MB 整岛模型）：
  · assets/models/island/regions/land_grid.json   —— 1m 陆地格（每区）
  · assets/models/island/regions/colliders.json   —— 障碍矩形（建筑 / 平台 / 岩石）+ 高度
  · assets/models/island/regions/regions_meta.json —— 全岛统一缩放 / 区域中心（整岛缩略图换算）

输出：
  · assets/ui/maps/<rid>.png          720×720，覆盖场地 ±72m（5 px/m），海面 / 陆地 / 建筑障碍
  · assets/ui/maps/overview_<rid>.png 520×360，整岛 5 个区域拼在一起，当前区域高亮
用法：python tools/gen_level_maps.py
"""
import json
import os

import numpy as np
from PIL import Image, ImageDraw

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
REG_DIR = os.path.join(ROOT, "assets", "models", "island", "regions")
OUT_DIR = os.path.join(ROOT, "assets", "ui", "maps")
REGIONS = ["dock", "solar_array", "wind_slope", "storage_core", "nest"]

ARENA = 72.0
MAP_PX = 720
PPM = MAP_PX / (ARENA * 2.0)  # px per meter = 5

SEA = (16, 36, 50)
LAND = (176, 165, 141)
LAND_HI = (180, 169, 145)
BUILD_HI = (70, 78, 92)      # h >= 3m 的高大建筑
BUILD_MID = (92, 100, 114)   # 1.2m ~ 3m 的设施 / 集装箱
LOW_OBST = (132, 136, 140)   # < 1.2m 的平台 / 岩石


def load(name):
    with open(os.path.join(REG_DIR, name), encoding="utf-8") as f:
        return json.load(f)


def build_region_map(rid, grid_cells, obstacles):
    img = np.zeros((MAP_PX, MAP_PX, 3), dtype=np.uint8)
    img[:, :] = SEA
    # 陆地格：1m 格 → 5×5 像素；按格坐标生成轻微明暗变化，避免一整块死色
    mask = np.zeros((MAP_PX, MAP_PX), dtype=bool)
    tone = np.zeros((MAP_PX, MAP_PX), dtype=np.int8)
    for i, j in grid_cells:
        x0 = int(round((i + ARENA) * PPM))
        y0 = int(round((j + ARENA) * PPM))
        x1 = x0 + int(PPM)
        y1 = y0 + int(PPM)
        if x1 <= 0 or y1 <= 0 or x0 >= MAP_PX or y0 >= MAP_PX:
            continue
        x0c, y0c = max(0, x0), max(0, y0)
        x1c, y1c = min(MAP_PX, x1), min(MAP_PX, y1)
        mask[y0c:y1c, x0c:x1c] = True
        tone[y0c:y1c, x0c:x1c] = ((i * 7 + j * 13) % 3) - 1
    img[mask] = np.array(LAND, dtype=np.int16)
    hi = mask & (tone > 0)
    img[hi] = LAND_HI
    lo = mask & (tone < 0)
    img[lo] = (171, 160, 136)

    pil = Image.fromarray(img, "RGB")
    draw = ImageDraw.Draw(pil, "RGBA")

    # 12m 参考网格（只在海面上淡淡画一下，方便估距离）
    for k in range(int(-ARENA), int(ARENA) + 1, 12):
        p = int(round((k + ARENA) * PPM))
        draw.line([(p, 0), (p, MAP_PX)], fill=(255, 255, 255, 16), width=1)
        draw.line([(0, p), (MAP_PX, p)], fill=(255, 255, 255, 16), width=1)

    # 障碍矩形（建筑 / 设施 / 岩石）：先低后高，高建筑盖在上面更醒目
    for cx, cz, w, d, h in sorted(obstacles, key=lambda o: o[4]):
        x0 = (cx - w / 2 + ARENA) * PPM
        y0 = (cz - d / 2 + ARENA) * PPM
        x1 = (cx + w / 2 + ARENA) * PPM
        y1 = (cz + d / 2 + ARENA) * PPM
        if h >= 3.0:
            col, edge = BUILD_HI + (255,), (128, 140, 156, 220)
        elif h >= 1.2:
            col, edge = BUILD_MID + (255,), (140, 150, 164, 200)
        else:
            col, edge = LOW_OBST + (235,), (156, 160, 164, 160)
        draw.rectangle([x0, y0, x1, y1], fill=col, outline=edge, width=2 if h >= 3.0 else 1)

    # 场地边界框 ±72m
    draw.rectangle([0, 0, MAP_PX - 1, MAP_PX - 1], outline=(110, 190, 220, 200), width=3)
    return pil


def build_overview(rid, grids, meta):
    """整岛 5 区缩略图：用区域中心 + 全岛统一缩放把各区陆地格拼回整岛坐标。"""
    pts_by_region = {}
    all_x, all_z = [], []
    for r in REGIONS:
        m = meta[r]
        s, cx, cz = m["scale"], m["center_x"], m["center_z"]
        cells = grids[r]
        arr = np.array(cells, dtype=np.float64).reshape(-1, 2)
        # 1m 陆地格 → 该格中心的世界坐标 → 整岛模型坐标
        ix = (arr[:, 0] + 0.5) / s + cx
        iz = (arr[:, 1] + 0.5) / s + cz
        pts_by_region[r] = (ix, iz)
        all_x.append(ix)
        all_z.append(iz)
    xs = np.concatenate(all_x)
    zs = np.concatenate(all_z)
    min_x, max_x, min_z, max_z = xs.min(), xs.max(), zs.min(), zs.max()
    W, H = 520, 360
    pad = 14
    sc = min((W - pad * 2) / (max_x - min_x), (H - pad * 2) / (max_z - min_z))
    ox = (W - (max_x - min_x) * sc) * 0.5
    oz = (H - (max_z - min_z) * sc) * 0.5

    img = Image.new("RGB", (W, H), SEA)
    draw = ImageDraw.Draw(img, "RGBA")
    for r in REGIONS:
        ix, iz = pts_by_region[r]
        px = (ix - min_x) * sc + ox
        pz = (iz - min_z) * sc + oz
        dot = max(2, int(round(sc * 1.15)))
        if r == rid:
            col = (236, 198, 112)
        else:
            col = (72, 104, 122)
        for x, z in zip(px, pz):
            draw.rectangle([x - dot / 2, z - dot / 2, x + dot / 2, z + dot / 2], fill=col)
    draw.rectangle([0, 0, W - 1, H - 1], outline=(110, 190, 220, 180), width=2)
    return img


def main():
    os.makedirs(OUT_DIR, exist_ok=True)
    grids = load("land_grid.json")["regions"]
    colliders = load("colliders.json")["regions"]
    meta = load("regions_meta.json")["regions"]
    for rid in REGIONS:
        pil = build_region_map(rid, grids[rid], colliders[rid]["obstacles"])
        path = os.path.join(OUT_DIR, rid + ".png")
        pil.save(path, optimize=True)
        ov = build_overview(rid, grids, meta)
        ov_path = os.path.join(OUT_DIR, "overview_" + rid + ".png")
        ov.save(ov_path, optimize=True)
        print("%-12s 地图 %s  (%d 陆地格 / %d 障碍矩形)  缩略图 %s" % (
            rid, os.path.basename(path), len(grids[rid]), len(colliders[rid]["obstacles"]),
            os.path.basename(ov_path)))
    print("written to", os.path.relpath(OUT_DIR, ROOT))


if __name__ == "__main__":
    main()
