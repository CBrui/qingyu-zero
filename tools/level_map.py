#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""新关卡地图工具（替代旧整岛 slice / collision / mission_map / gen_level_maps）。

四个关卡场景是独立的 96×96m 小岛 GLB（assets/models/levels/level_s*.glb），
本工具直接从 GLB 网格计算：
  · 地形高度栅格（1m，来自 Terrain 网格 97×97 顶点，x/z ∈ [-48, 48]）
  · 建筑障碍格（Static_* 建筑网格三角形投影：顶点高于地面 0.45m 且低于 3m 的部分）
  · 可行走格（地形高度 0.25–3.5m 且不贴建筑，取最大连通块）
并导出：
  · assets/models/levels/level_grid.json   —— 每关 walk / blocked 栅格（LevelBase.is_walkable 与测试用）
  · assets/ui/maps/<rid>.png               —— 720×720 全局地图底图（±30m，12 px/m）
  · assets/ui/maps/overview_<rid>.png      —— 四关 2×2 缩略总览（当前关高亮）

用法（需要 numpy + PIL）：
  python tools/level_map.py                 # grids + check + maps
  python tools/level_map.py --grids         # 只生成 level_grid.json
  python tools/level_map.py --check         # 只校验 data/missions.json 点位
  python tools/level_map.py --maps          # 只生成地图贴图
  python tools/level_map.py --show dock     # 打印某关 ASCII 俯视图（选点用）
"""
import json
import math
import os
import struct
import sys

import numpy as np
from PIL import Image, ImageDraw, ImageFont

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
LEVEL_DIR = os.path.join(ROOT, "assets", "models", "levels")
GRID_FILE = os.path.join(LEVEL_DIR, "level_grid.json")
MISSIONS_FILE = os.path.join(ROOT, "data", "missions.json")
MAP_DIR = os.path.join(ROOT, "assets", "ui", "maps")

# 区域 id → 关卡 GLB
LEVELS = [
    ("dock", "level_s1_dock.glb"),
    ("solar_array", "level_s2_solar.glb"),
    ("wind_slope", "level_s3_energy.glb"),
    ("nest", "level_s4_core.glb"),
]

HALF = 30                # 可玩场地半宽（m）：±30m
HEIGHT_RANGE = (-0.15, 3.5)  # 可站立地形高度范围（m）：中心平地 y=0，低于 -0.15 是海/低洼
BLOCK_ABOVE = 0.45       # 顶点高出地面多少算障碍（m）
BLOCK_BELOW = 3.0        # 悬空高于地面 3m 以上的部件（叶片 / 云 / 高架）不投影为障碍
# 纯装饰 / 低矮 / 水面类 Static_* 不生成障碍
NON_BLOCKING = {
    "Static_rock", "Static_foliage", "Static_cloud", "Static_bay",
    "Static_road", "Static_line", "Static_curb", "Static_bark",
}


# =====================================================================
# GLB 解析
# =====================================================================

def load_glb(path):
    b = open(path, "rb").read()
    clen, _ctype = struct.unpack_from("<II", b, 12)
    j = json.loads(b[20:20 + clen].decode("utf-8"))
    boff = 20 + clen
    blen, _btype = struct.unpack_from("<II", b, boff)
    return j, b[boff + 8:boff + 8 + blen]


def accessor(j, bin_, ai):
    a = j["accessors"][ai]
    bv = j["bufferViews"][a["bufferView"]]
    start = bv.get("byteOffset", 0) + a.get("byteOffset", 0)
    comps = {"VEC3": 3, "VEC2": 2, "SCALAR": 1, "VEC4": 4}[a["type"]]
    fmt = {5126: "f", 5123: "H", 5125: "I", 5121: "B"}[a["componentType"]]
    size = struct.calcsize(fmt)
    stride = bv.get("byteStride") or comps * size
    arr = np.frombuffer(bin_, dtype=np.dtype(fmt).newbyteorder("<"), count=a["count"] * comps, offset=start)
    if stride != comps * size:
        # 交错缓冲：逐元素读
        out = np.zeros((a["count"], comps), dtype=np.float64)
        for i in range(a["count"]):
            out[i] = struct.unpack_from("<" + fmt * comps, bin_, start + i * stride)
        return out
    return arr.reshape(a["count"], comps).astype(np.float64)


def node_tris(j, bin_, node):
    """返回节点世界坐标下的三角形数组 (N,3,3)（GLB 节点无嵌套变换，直接用顶点）。"""
    mesh = j["meshes"][node["mesh"]]
    tris = []
    for pr in mesh["primitives"]:
        pos = accessor(j, bin_, pr["attributes"]["POSITION"])
        if "indices" in pr:
            idx = accessor(j, bin_, pr["indices"]).astype(int).reshape(-1)
        else:
            idx = np.arange(len(pos))
        tris.append(pos[idx].reshape(-1, 3, 3))
    return np.concatenate(tris, axis=0)


# =====================================================================
# 地形高度
# =====================================================================

def load_level(glb_name):
    path = os.path.join(LEVEL_DIR, glb_name)
    j, bin_ = load_glb(path)
    nodes = {n.get("name", ""): n for n in j["nodes"] if "mesh" in n}
    terrain = node_tris(j, bin_, nodes["Terrain"])
    # 97×97 顶点网格：x/z 取整数 -48..48
    H = np.full((97, 97), np.nan, dtype=np.float64)
    for tri in terrain:
        for v in tri:
            ix = int(round(v[0])) + 48
            iz = int(round(v[2])) + 48
            if 0 <= ix < 97 and 0 <= iz < 97:
                H[iz, ix] = v[1]
    # 万一有缺格，用邻域均值补齐
    if np.isnan(H).any():
        for _ in range(4):
            for iz in range(97):
                for ix in range(97):
                    if np.isnan(H[iz, ix]):
                        nb = []
                        for dz, dx in ((0, 1), (0, -1), (1, 0), (-1, 0)):
                            z2, x2 = iz + dz, ix + dx
                            if 0 <= z2 < 97 and 0 <= x2 < 97 and not np.isnan(H[z2, x2]):
                                nb.append(H[z2, x2])
                        if nb:
                            H[iz, ix] = sum(nb) / len(nb)
    return j, bin_, nodes, H, terrain


def height_at(H, x, z):
    """双线性采样地形高度（网格点 x/z 为整数，索引 = 坐标 + 48）。"""
    fx = min(max(x + 48.0, 0.0), 96.0)
    fz = min(max(z + 48.0, 0.0), 96.0)
    x0, z0 = int(math.floor(fx)), int(math.floor(fz))
    x1, z1 = min(x0 + 1, 96), min(z0 + 1, 96)
    tx, tz = fx - x0, fz - z0
    h00, h10, h01, h11 = H[z0, x0], H[z0, x1], H[z1, x0], H[z1, x1]
    return float((h00 * (1 - tx) + h10 * tx) * (1 - tz) + (h01 * (1 - tx) + h11 * tx) * tz)


# =====================================================================
# 障碍格 / 可行走格
# =====================================================================

def compute_blocked(j, bin_, nodes, H):
    """建筑障碍格：对每个建筑网格三角形，若与「地面以上 0.45–3.0m」相交则投影到 1m 格。"""
    blocked = set()
    for name, node in nodes.items():
        if name in NON_BLOCKING or name == "Terrain" or name.startswith("DistantRim") or name == "SeaSurface":
            continue
        if not (name.startswith("Static_") or name == "Bobber_BoatHull"):
            continue
        tris = node_tris(j, bin_, node)
        for tri in tris:
            ys = tri[:, 1]
            cx, cz = float(tri[:, 0].mean()), float(tri[:, 2].mean())
            gy = height_at(H, cx, cz)
            if ys.max() <= gy + BLOCK_ABOVE:
                continue          # 贴地 / 低矮部件（路缘、地面装饰）
            if ys.min() >= gy + BLOCK_BELOW:
                continue          # 悬空部件（风机叶片、云、高架）
            # 2D 投影栅格化
            x0, x1 = tri[:, 0].min(), tri[:, 0].max()
            z0, z1 = tri[:, 2].min(), tri[:, 2].max()
            ax, az = tri[0, 0], tri[0, 2]
            bx, bz = tri[1, 0], tri[1, 2]
            cx2, cz2 = tri[2, 0], tri[2, 2]
            den = (bz - cz2) * (ax - cx2) + (cx2 - bx) * (az - cz2)
            if abs(den) < 1e-9:
                continue
            for gx in range(int(math.floor(x0)), int(math.floor(x1)) + 1):
                for gz in range(int(math.floor(z0)), int(math.floor(z1)) + 1):
                    px, pz = gx + 0.5, gz + 0.5
                    w0 = ((bz - cz2) * (px - cx2) + (cx2 - bx) * (pz - cz2)) / den
                    w1 = ((cz2 - az) * (px - cx2) + (ax - cx2) * (pz - cz2)) / den
                    w2 = 1.0 - w0 - w1
                    if w0 >= -0.001 and w1 >= -0.001 and w2 >= -0.001:
                        blocked.add((gx, gz))
    return blocked


def compute_walk(H, blocked):
    """可行走格：地形高度在范围内、不在建筑障碍格（物理碰撞负责挡人，这里不做外扩，
    否则玩家贴墙时中心落在膨胀格会被 is_walkable 误判拉回），取最大连通块。"""
    cells = set()
    for gx in range(-HALF, HALF):
        for gz in range(-HALF, HALF):
            if (gx, gz) in blocked:
                continue
            h = height_at(H, gx + 0.5, gz + 0.5)
            if HEIGHT_RANGE[0] <= h <= HEIGHT_RANGE[1]:
                cells.add((gx, gz))
    # 最大连通块（8 邻域，斜向要求两侧可走）
    best = set()
    seen = set()
    for c in cells:
        if c in seen:
            continue
        comp = set()
        stack = [c]
        seen.add(c)
        while stack:
            x, z = stack.pop()
            comp.add((x, z))
            for dx in (-1, 0, 1):
                for dz in (-1, 0, 1):
                    if dx == 0 and dz == 0:
                        continue
                    nb = (x + dx, z + dz)
                    if nb not in cells or nb in seen:
                        continue
                    if dx != 0 and dz != 0 and ((x + dx, z) not in cells or (x, z + dz) not in cells):
                        continue
                    seen.add(nb)
                    stack.append(nb)
        if len(comp) > len(best):
            best = comp
    return best


def build_grids():
    levels = {}
    for rid, glb in LEVELS:
        j, bin_, nodes, H, _terrain = load_level(glb)
        blocked = compute_blocked(j, bin_, nodes, H)
        walk = compute_walk(H, blocked)
        ys = [height_at(H, gx + 0.5, gz + 0.5) for gx, gz in walk]
        levels[rid] = {
            "glb": glb,
            "walk": sorted([list(c) for c in walk]),
            "blocked": sorted([list(c) for c in blocked]),
            "walk_height": [round(min(ys), 2), round(max(ys), 2)] if ys else [0, 0],
        }
        print("%-12s %-22s walk=%4d  blocked=%4d  height=%.2f..%.2f" % (
            rid, glb, len(walk), len(blocked), levels[rid]["walk_height"][0], levels[rid]["walk_height"][1]))
    out = {
        "_meta": {
            "owner": "design",
            "note": "由 tools/level_map.py 从 assets/models/levels/*.glb 生成：walk=可行走格(1m，最大连通块)，blocked=建筑障碍格(1m)；格 (i,j) 覆盖世界 x∈[i,i+1) z∈[j,j+1)",
            "half": HALF,
            "height_range": list(HEIGHT_RANGE),
        },
        "levels": levels,
    }
    os.makedirs(LEVEL_DIR, exist_ok=True)
    with open(GRID_FILE, "w", encoding="utf-8", newline="\n") as f:
        json.dump(out, f, ensure_ascii=False, indent=1)
    print("written", os.path.relpath(GRID_FILE, ROOT), "%.1f KB" % (os.path.getsize(GRID_FILE) / 1024))


# =====================================================================
# 校验 missions.json 点位
# =====================================================================

def check_missions():
    missions = json.load(open(MISSIONS_FILE, encoding="utf-8"))
    grid = json.load(open(GRID_FILE, encoding="utf-8"))["levels"]
    regions = missions.get("regions", {})
    ok = True
    total_pts = 0
    for rid, glb in LEVELS:
        if rid not in regions:
            print("[FAIL] missions.json 缺少区域", rid)
            ok = False
            continue
        R = regions[rid]
        j, bin_, nodes, H, _terrain = load_level(glb)
        walk = set((int(c[0]), int(c[1])) for c in grid[rid]["walk"])
        blocked = set((int(c[0]), int(c[1])) for c in grid[rid]["blocked"])

        def walkable_near(x, z, r=2.0):
            for dx in range(-int(r), int(r) + 1):
                for dz in range(-int(r), int(r) + 1):
                    if (int(math.floor(x)) + dx, int(math.floor(z)) + dz) in walk:
                        return True
            return False

        pts = []
        for key in ("spawn", "beacon", "checkpoint", "power_node"):
            if isinstance(R.get(key), dict):
                pts.append((key, R[key]["pos"], False))
        for key in ("enemies", "pickups", "sites"):
            for e in R.get(key, []):
                pts.append((key + ":" + str(e.get("id", e.get("enemy", ""))), e["pos"], False))
        if isinstance(R.get("gate"), dict):
            pts.append(("gate", R["gate"]["pos"], True))
        for name, pos, is_gate in pts:
            total_pts += 1
            if len(pos) != 3:
                print("[FAIL] %s %s pos 需要 [x, y, z]：%s" % (rid, name, pos))
                ok = False
                continue
            x, y, z = float(pos[0]), float(pos[1]), float(pos[2])
            h = height_at(H, x, z)
            cell = (int(math.floor(x)), int(math.floor(z)))
            problems = []
            if abs(x) > HALF - 0.5 or abs(z) > HALF - 0.5:
                problems.append("超出 ±%gm 场地" % HALF)
            if abs(y - h) > 0.4:
                problems.append("y=%.2f 与地形高度 %.2f 不符" % (y, h))
            if cell in blocked:
                problems.append("压在建筑障碍格")
            if is_gate:
                if not walkable_near(x, z, 2.0):
                    problems.append("门前 2m 无可走格")
            elif cell not in walk:
                problems.append("不在可行走格（或不可达）")
            if problems:
                ok = False
                print("[FAIL] %-12s %-26s (%.1f, %.1f) %s" % (rid, name, x, z, "；".join(problems)))
        print("%-12s 点位 %2d 个" % (rid, len(pts)))
    # 任务链类型覆盖
    types = set()
    for rid in regions:
        for c in regions[rid].get("chain", []):
            types.add(c.get("type"))
    for t in ("survey", "story", "restart", "clear", "recover", "boss"):
        if t not in types:
            print("[FAIL] 任务类型 %s 未使用" % t)
            ok = False
    print("check %s：%d 个点位" % ("PASS" if ok else "FAIL", total_pts))
    return ok


# =====================================================================
# 地图底图
# =====================================================================

PPM = 12.0
MAP_PX = int(HALF * 2 * PPM)  # 720

SEA_DEEP = (12, 32, 46)
SEA_SHALLOW = (26, 62, 78)
SAND = (176, 165, 141)
GRASS = (128, 148, 112)
ROCK = (120, 118, 112)
PEAK = (168, 172, 168)
BUILD = (84, 96, 112)
BUILD_EDGE = (150, 164, 180)
ROAD = (58, 66, 78)


def font_for(size):
    for p in ("C:/Windows/Fonts/msyh.ttc", "C:/Windows/Fonts/simhei.ttf", "C:/Windows/Fonts/arial.ttf"):
        if os.path.exists(p):
            try:
                return ImageFont.truetype(p, size)
            except Exception:
                pass
    return ImageFont.load_default()


def render_base(j, bin_, nodes, H, walk, blocked, rid):
    img = np.zeros((MAP_PX, MAP_PX, 3), dtype=np.float64)
    # 地形高度图 → 颜色（±HALF，12px/m）
    step = 2  # 每 2px 采样一次，够平滑
    ys = np.zeros((MAP_PX // step, MAP_PX // step))
    for py in range(0, MAP_PX, step):
        for px in range(0, MAP_PX, step):
            wx = px / PPM - HALF
            wz = py / PPM - HALF
            ys[py // step, px // step] = height_at(H, wx, wz)
    # 简单山体阴影
    gy, gx = np.gradient(ys)
    shade = np.clip(1.0 + (gx * 1.6 - gy * 1.6), 0.55, 1.35)
    def lerp(a, b, t):
        return np.array(a) * (1 - t[..., None]) + np.array(b) * t[..., None]
    t_sea = np.clip((ys - (-2.5)) / 2.35, 0, 1)
    t_land = np.clip((ys - (-0.15)) / 2.2, 0, 1)
    t_rock = np.clip((ys - 2.2) / 3.5, 0, 1)
    t_peak = np.clip((ys - 6.0) / 8.0, 0, 1)
    col = lerp(SEA_DEEP, SEA_SHALLOW, t_sea)
    land = lerp(SAND, GRASS, t_land)
    land = lerp(land, ROCK, t_rock)
    land = lerp(land, PEAK, t_peak)
    # 中心平地地形高度恰为 0（海面同高）：低于 -0.15m 才算海，其余都是陆地
    col = np.where((ys > -0.15)[..., None], land, col)
    col = np.clip(col * shade[..., None], 0, 255)
    big = np.repeat(np.repeat(col, step, axis=0), step, axis=1)[:MAP_PX, :MAP_PX]
    pil = Image.fromarray(big.astype(np.uint8), "RGB")
    draw = ImageDraw.Draw(pil, "RGBA")

    # 道路（Static_road 三角形投影）
    if "Static_road" in nodes:
        tris = node_tris(j, bin_, nodes["Static_road"])
        for tri in tris:
            pts = [((float(v[0]) + HALF) * PPM, (float(v[2]) + HALF) * PPM) for v in tri]
            draw.polygon(pts, fill=ROAD + (255,))

    # 建筑障碍格
    for gx, gz in blocked:
        if -HALF <= gx < HALF and -HALF <= gz < HALF:
            x0 = (gx + HALF) * PPM
            y0 = (gz + HALF) * PPM
            draw.rectangle([x0, y0, x0 + PPM, y0 + PPM], fill=BUILD + (228,))

    # 风机 / 转子位置
    for n in j["nodes"]:
        nm = n.get("name", "")
        if nm.startswith("Rotor_") and n.get("translation"):
            tx, _ty, tz = n["translation"]
            cx = (tx + HALF) * PPM
            cy = (tz + HALF) * PPM
            draw.ellipse([cx - 6, cy - 6, cx + 6, cy + 6], fill=(230, 240, 250, 240), outline=(40, 50, 60, 255))
            draw.line([cx - 10, cy, cx + 10, cy], fill=(230, 240, 250, 200), width=2)
            draw.line([cx, cy - 10, cx, cy + 10], fill=(230, 240, 250, 200), width=2)

    # 10m 参考网格 + 边界
    for k in range(-HALF, HALF + 1, 10):
        p = int(round((k + HALF) * PPM))
        draw.line([(p, 0), (p, MAP_PX)], fill=(255, 255, 255, 20), width=1)
        draw.line([(0, p), (MAP_PX, p)], fill=(255, 255, 255, 20), width=1)
    draw.rectangle([0, 0, MAP_PX - 1, MAP_PX - 1], outline=(110, 190, 220, 220), width=3)
    return pil


def build_maps():
    os.makedirs(MAP_DIR, exist_ok=True)
    grid = json.load(open(GRID_FILE, encoding="utf-8"))["levels"]
    thumbs = {}
    for rid, glb in LEVELS:
        j, bin_, nodes, H, _terrain = load_level(glb)
        blocked = set((int(c[0]), int(c[1])) for c in grid[rid]["blocked"])
        pil = render_base(j, bin_, nodes, H, grid[rid]["walk"], blocked, rid)
        pil.save(os.path.join(MAP_DIR, rid + ".png"), optimize=True)
        thumbs[rid] = pil.resize((300, 300), Image.LANCZOS)
        print("map", rid, "->", os.path.join("assets", "ui", "maps", rid + ".png"))
    # 四关 2×2 总览，每关一张（当前关高亮）
    names = {"dock": "码头登陆区", "solar_array": "光伏阵列区", "wind_slope": "风电坡地", "nest": "岛心·污染母巢"}
    for cur, _glb in LEVELS:
        W, Hh = 620, 660
        ov = Image.new("RGB", (W, Hh), (14, 32, 44))
        draw = ImageDraw.Draw(ov, "RGBA")
        f = font_for(22)
        for idx, (rid, _g) in enumerate(LEVELS):
            col, row = idx % 2, idx // 2
            ox, oy = 10 + col * 300, 10 + row * 310
            ov.paste(thumbs[rid], (ox, oy))
            if rid == cur:
                draw.rectangle([ox - 3, oy - 3, ox + 303, oy + 303], outline=(255, 208, 92, 255), width=5)
            draw.rectangle([ox, oy + 268, ox + 300, oy + 300], fill=(8, 18, 26, 190))
            draw.text((ox + 10, oy + 271), names[rid], font=f, fill=(255, 222, 130) if rid == cur else (190, 210, 224))
        draw.rectangle([0, 0, W - 1, Hh - 1], outline=(110, 190, 220, 200), width=2)
        ov.save(os.path.join(MAP_DIR, "overview_" + cur + ".png"), optimize=True)
    print("overview x4 written")


# =====================================================================
# ASCII 俯视图（选点辅助）
# =====================================================================

def show_level(rid):
    glb = dict(LEVELS)[rid]
    j, bin_, nodes, H, _terrain = load_level(glb)
    grid = json.load(open(GRID_FILE, encoding="utf-8"))["levels"][rid]
    walk = set((int(c[0]), int(c[1])) for c in grid["walk"])
    blocked = set((int(c[0]), int(c[1])) for c in grid["blocked"])
    print("== %s (%s)  图例: . 可走  # 建筑障碍  ~ 海/山  digit 可走格地形高度(0-3)  (x -30..29 左→右, z -30..29 上→下)" % (rid, glb))
    for gz in range(-HALF, HALF, 1):
        row = ""
        for gx in range(-HALF, HALF, 1):
            if (gx, gz) in walk:
                h = height_at(H, gx + 0.5, gz + 0.5)
                row += str(min(3, max(0, int(round(h)))))
            elif (gx, gz) in blocked:
                row += "#"
            else:
                row += "~"
        print("%4d %s" % (gz, row))
    print("     " + "".join(str((abs(x) // 10) % 10) if x % 10 == 0 else " " for x in range(-HALF, HALF)))


def main():
    args = sys.argv[1:]
    do_all = not args
    if do_all or "--grids" in args:
        build_grids()
    if do_all or "--check" in args:
        ok = check_missions()
        if not ok:
            sys.exit(1)
    if do_all or "--maps" in args:
        build_maps()
    if "--show" in args:
        show_level(args[args.index("--show") + 1])


if __name__ == "__main__":
    main()
