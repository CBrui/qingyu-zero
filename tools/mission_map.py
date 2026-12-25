#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""整岛地图 → 任务地点：坐标换算、陆地栅格、可达性复核、任务数据生成。

背景
----
用户提供的整岛模型 `qingyu_island_full.glb`（881MB / 336 万三角面）是全岛统一坐标系的
真实岛屿；为了能实时运行，tools/slice_island.py 把它按地形切成 5 个 region GLB 供关卡渲染。
本工具把「整张地图」重新作为任务点的真相源：所有地标同时记录

    · island_pos —— 整岛模型坐标（模型单位，源 GLB 的 POSITION 值）
    · pos        —— 关卡局部坐标（米，场地中心为原点、地面 y=0）

换算（与 tools/island_meta.py / LevelBase._build_island_terrain 完全一致）：

    pos.x = (island_x - center_x) * SCALE
    pos.z = (island_z - center_z) * SCALE
    island_x = pos.x / SCALE + center_x

其中 SCALE = 0.28698（全岛统一缩放 = 0.09566 × 3.0，2026-12-25 比例修正），center_x /
center_z 来自 regions_meta.json 的该区陆地包围盒中心。因此任务点可以画在同一张整岛图上
（--map），也可以逐区校核（--check）。

LAYOUT 里的坐标沿用「基准比例」（WORLD_K = 1 时代，场地 ±24m）的手工点位，脚本统一乘以
WORLD_SCALE = 3.0 换算到当前世界尺寸（场地 ±72m）；island_pos 仍是整岛模型坐标，不随缩放变化。

用法
----
    python tools/mission_map.py --grid       # 导出/打印五区陆地 ASCII 图（挑点用）
    python tools/mission_map.py --check      # 复核 data/missions.json 全部点位
    python tools/mission_map.py --map        # 整岛总览图（全部地标 + 五区范围）
    python tools/mission_map.py --generate   # 由 LAYOUT 生成 data/missions.json
依赖 numpy（仅生成陆地栅格时需要；游戏运行不需要）。
"""
import json
import os
import sys
from collections import deque

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
REG_DIR = os.path.join(ROOT, "assets", "models", "island", "regions")
META_PATH = os.path.join(REG_DIR, "regions_meta.json")
COLLIDERS_PATH = os.path.join(REG_DIR, "colliders.json")
LAND_GRID_PATH = os.path.join(REG_DIR, "land_grid.json")
MISSIONS_PATH = os.path.join(ROOT, "data", "missions.json")

WORLD_SCALE = 3.0          # 2026-12-25 比例修正：全岛与场地整体放大 3 倍（人类 / 机甲保持 1:1 米制）
SCALE = 0.09566 * WORLD_SCALE
REGIONS = ["dock", "solar_array", "wind_slope", "storage_core", "nest"]
ARENA_HALF = 23.3 * WORLD_SCALE   # 点位 / 门必须在此范围内（场地边界墙内侧 71.5）
PLAYER_RADIUS = 0.60       # 玩家胶囊半径（1.9m 机甲，肩宽 1.21m → 半径 0.6，贴墙不穿模）
SUBCELL = 0.5              # BFS 网格（米）

# ---------------------------------------------------------------------------
# 任务布局（关卡局部坐标，米）——按整岛真实地块的陆地 / 建筑分布挑选
# ---------------------------------------------------------------------------
# 每个区：spawn / beacon / checkpoint / gate / power_node / enemies / pickups /
#         sites（巡检-校准站点，任务链主体）/ story（剧情终端）
# sites 的 island 字段由脚本自动换算，不需要手填。
LAYOUT = {
    "dock": {
        "title": "登陆校验",
        "beacon_entity": True, "beacon_checkpoint": False,
        "brief": "在码头调度塔接下任务简报，重启码头配电节点，打开通往光伏阵列的闸门。",
        "geom": "岛屿南端码头地块（陆地 48×22m）：东侧调度大厅、西侧集装箱与信标、北缘闸门",
        "spawn": [2, 4],
        "beacon": [-15, 1.5],
        "checkpoint": [-15, 1.5],
        "gate": [0, -10.5],
        "gate_target": "solar_array",
        "power_node": [4, -2],
        "enemies": [],
        "pickups": [],
        "sites": [
            {"id": "dock_briefing", "name": "码头调度塔", "pos": [10, 6], "kind": "terminal",
             "detail": "读取归蓝者任务简报，校验登陆权限"},
        ],
        "story": [],
    },
    "solar_array": {
        "title": "光伏阵列巡检",
        "beacon_entity": False, "beacon_checkpoint": False,
        "brief": "沿西块 → 中部 → 东块依次校准三处汇流箱，清除漏电巡检无人机，回收绝缘护甲，重启光伏节点。",
        "geom": "岛屿西南光伏地块（陆地 63×30m）：西块阵列、中部连廊、东块平台，其余为海",
        "spawn": [-4, -2],
        "beacon": [-10, -3],
        "checkpoint": [-10, -3],
        "gate": [-14, -9],
        "gate_target": "wind_slope",
        "power_node": [19, -2],
        "enemies": [["drone", -3, -8], ["drone", 2, -3], ["drone", 18, 2]],
        "pickups": [["insulated_armor", 22, 9, "maintenance_tunnel"]],
        "sites": [
            {"id": "pv_west", "name": "西侧汇流箱", "pos": [-10, 1], "kind": "survey",
             "detail": "采样西侧阵列输出电压，记录绝缘失效点"},
            {"id": "pv_mid", "name": "中部连廊配电柜", "pos": [4.5, -6], "kind": "survey",
             "detail": "旁路中部连廊，防止短路扩散到东块"},
            {"id": "pv_east", "name": "东块汇流箱", "pos": [18, 6], "kind": "survey",
             "detail": "复核东块阵列并网相位"},
        ],
        "story": [],
    },
    "wind_slope": {
        "title": "风电坡地复核",
        "beacon_entity": True, "beacon_checkpoint": True,
        "brief": "沿风机巡检线校准两台风机基座，清除污染浮游体，在观测台取回净化重锤，重启风电节点。",
        "geom": "岛屿西北风电坡地（陆地 72×29m）：西段风机群、中段坡道、东端岬角",
        "spawn": [0, 2],
        "beacon": [-21, 3],
        "checkpoint": [-21, 3],
        "gate": [14, -10],
        "gate_target": "storage_core",
        "power_node": [-18, 4],
        "enemies": [["wisp", -10, 0], ["wisp", 8, -6], ["wisp", -20, -2]],
        "pickups": [["purify_hammer", -21, -1, "purification_deck"]],
        "sites": [
            {"id": "wt_north", "name": "北坡风机基座", "pos": [-12, -4], "kind": "survey",
             "detail": "读取偏航角与振动谱，解除超速保护锁定"},
            {"id": "wt_east", "name": "东端风机基座", "pos": [16, 2], "kind": "survey",
             "detail": "校准变桨距，恢复低风速启动"},
        ],
        "story": [],
    },
    "storage_core": {
        "title": "储能站核心溯源",
        "beacon_entity": False, "beacon_checkpoint": False,
        "brief": "读取「盖娅」运行日志，清除过载电容兽，校验储能舱并回收推进靴与过载电矛，最后重启核心节点。",
        "geom": "岛屿东北储能站区（陆地 69×65m）：北侧储能舱列阵、中央主厂房、南侧站前广场",
        "spawn": [8, 9],
        "beacon": [8, 9],
        "checkpoint": [8, 9],
        "gate": [-2, -21.5],
        "gate_target": "nest",
        "power_node": [6, 2],
        "enemies": [["capacitor_beast", -10, -2], ["capacitor_beast", 10, -7]],
        "pickups": [["storage_boots", 0, -16, "storage_core"],
                    ["overload_spear", -12, -16, "storage_core"]],
        "sites": [
            {"id": "gaia_log", "name": "「盖娅」日志终端", "pos": [12, 8], "kind": "story",
             "detail": "调取灾变前 72 小时的运行日志（剧情转折）"},
            {"id": "ess_bay", "name": "储能舱列阵", "pos": [-4, -13], "kind": "survey",
             "detail": "核对舱体温差与 SOC，写回安全冗余阈值"},
        ],
        "story": ["gaia_log_truth"],
    },
    "nest": {
        "title": "岛心 · 归零",
        "beacon_entity": True, "beacon_checkpoint": False,
        "brief": "在母巢外环登记信标，击破泄能节点护盾，击败污染母巢，改写「盖娅」的调度目标。",
        "geom": "岛心中央地块（陆地 48×48m）：外环岩脊、中央母巢、南侧登陆口",
        "spawn": [4, 14],
        "beacon": [-2, 14],
        "checkpoint": [-2, 14],
        "gate": [],
        "gate_target": "",
        "power_node": [],
        "enemies": [["nest_boss", 0, -4]],
        "pickups": [],
        "sites": [
            {"id": "nest_ring", "name": "母巢外环锚点", "pos": [-12, 5], "kind": "survey",
             "detail": "标记污染扩散边界，为三节点破盾提供坐标"},
        ],
        "story": ["ending_zero"],
    },
}


def _scale_layout(k: float) -> None:
    """把 LAYOUT 里按基准比例（场地 ±24m）手写的点位 / 尺寸统一乘 k，换算到当前世界尺寸。"""
    def s2(p):
        p[0] = round(p[0] * k, 2)
        p[1] = round(p[1] * k, 2)
    for L in LAYOUT.values():
        for key in ("spawn", "beacon", "checkpoint", "gate", "power_node"):
            if L.get(key):
                s2(L[key])
        for e in L.get("enemies", []):
            e[1] = round(e[1] * k, 2)
            e[2] = round(e[2] * k, 2)
        for p in L.get("pickups", []):
            p[1] = round(p[1] * k, 2)
            p[2] = round(p[2] * k, 2)
        for s in L.get("sites", []):
            s2(s["pos"])


_scale_layout(WORLD_SCALE)
# 地貌说明里的米数同步换算（原文按基准比例写）
_GEOM_M = {"48×22m": "144×66m", "63×30m": "189×90m", "72×29m": "216×87m",
           "69×65m": "207×195m", "48×48m": "144×144m"}
for _L in LAYOUT.values():
    for _a, _b in _GEOM_M.items():
        _L["geom"] = _L["geom"].replace(_a, _b)

# 每个区的任务链（顺序执行；type 决定完成条件）
#   survey / story —— 到地标按 E 交互（MissionSite）
#   restart  —— 重启能源节点（PowerNode）
#   clear    —— 击败本区所有怪物
#   recover  —— 拾取本区所有装备
#   boss     —— 击败 Boss
CHAINS = {
    "dock": [
        {"id": "dock_briefing", "type": "story", "site": "dock_briefing", "label": "在码头调度塔读取任务简报"},
        {"id": "node", "type": "restart", "label": "重启码头配电节点"},
    ],
    "solar_array": [
        {"id": "pv_west", "type": "survey", "site": "pv_west", "label": "校准西侧汇流箱"},
        {"id": "pv_mid", "type": "survey", "site": "pv_mid", "label": "校准中部连廊配电柜"},
        {"id": "pv_east", "type": "survey", "site": "pv_east", "label": "校准东块汇流箱"},
        {"id": "clear", "type": "clear", "label": "清除 3 只漏电巡检无人机"},
        {"id": "recover", "type": "recover", "label": "回收绝缘护甲（支线·维修通道）"},
        {"id": "node", "type": "restart", "label": "重启光伏清洁能源节点"},
    ],
    "wind_slope": [
        {"id": "wt_north", "type": "survey", "site": "wt_north", "label": "校准北坡风机基座"},
        {"id": "wt_east", "type": "survey", "site": "wt_east", "label": "校准东端风机基座"},
        {"id": "clear", "type": "clear", "label": "清除 3 只污染浮游体"},
        {"id": "recover", "type": "recover", "label": "取回净化重锤（支线·净化观测台）"},
        {"id": "node", "type": "restart", "label": "重启风电清洁能源节点"},
    ],
    "storage_core": [
        {"id": "gaia_log", "type": "story", "site": "gaia_log", "label": "读取「盖娅」运行日志"},
        {"id": "clear", "type": "clear", "label": "清除 2 只过载电容兽"},
        {"id": "recover", "type": "recover", "label": "回收储能推进靴与过载电矛"},
        {"id": "ess_bay", "type": "survey", "site": "ess_bay", "label": "校验储能舱列阵"},
        {"id": "node", "type": "restart", "label": "重启储能站核心节点"},
    ],
    "nest": [
        {"id": "nest_ring", "type": "survey", "site": "nest_ring", "label": "标记母巢外环锚点"},
        {"id": "boss", "type": "boss", "label": "击破护盾并击败污染母巢"},
    ],
}


def load_json(path):
    with open(path, encoding="utf-8") as f:
        return json.load(f)


def meta():
    return load_json(META_PATH)["regions"]


def to_island(rid, pos):
    """关卡局部坐标（米）→ 整岛模型坐标。"""
    m = meta()[rid]
    return [round(pos[0] / SCALE + m["center_x"], 1),
            round(pos[1] / SCALE + m["center_z"], 1)]


def to_local(rid, island_pos):
    """整岛模型坐标 → 关卡局部坐标（米）。"""
    m = meta()[rid]
    return [(island_pos[0] - m["center_x"]) * SCALE,
            (island_pos[1] - m["center_z"]) * SCALE]


# ---------------------------------------------------------------------------
# 陆地栅格（从区域 GLB 栅格化；结果缓存到 land_grid.json）
# ---------------------------------------------------------------------------

def build_land_grid():
    import numpy as np
    import island_collision as ic
    m = meta()
    out = {}
    for rid in REGIONS:
        tris, is_land, _is_water, _wm = ic.region_tris(rid, m)
        surf = ic.rasterize(tris[is_land], 1.0, "max")
        cells = sorted([i, j] for (i, j), y in surf.items() if y >= ic.LAND_SURFACE_MIN)
        out[rid] = cells
        print("%-12s 陆地 %4d 格" % (rid, len(cells)))
    return out


def land_grid(rebuild=False):
    if not rebuild and os.path.exists(LAND_GRID_PATH):
        return load_json(LAND_GRID_PATH)["regions"]
    grid = build_land_grid()
    with open(LAND_GRID_PATH, "w", encoding="utf-8", newline="\n") as f:
        json.dump({
            "meta": {"cell": 1.0, "note": "1m 陆地格坐标 [i,j]（世界 x∈[i,i+1)、z∈[j,j+1)，场地中心为原点、地面 y=0）。由 tools/mission_map.py 从区域 GLB 栅格化生成，供任务点 BFS 可达性校核。"},
            "regions": grid,
        }, f, ensure_ascii=False, indent=1)
        f.write("\n")
    print("written", os.path.relpath(LAND_GRID_PATH, ROOT))
    return grid


# ---------------------------------------------------------------------------
# 可达性 / 障碍 / 边界校核
# ---------------------------------------------------------------------------

def blocked_rects(rid):
    """障碍盒 + 岸线盒，外扩玩家半径，得到 (xmin,xmax,zmin,zmax)。"""
    d = load_json(COLLIDERS_PATH)["regions"][rid]
    rects = []
    for cx, cz, w, dd, _h in d["obstacles"]:
        rects.append((cx - w / 2 - PLAYER_RADIUS, cx + w / 2 + PLAYER_RADIUS,
                      cz - dd / 2 - PLAYER_RADIUS, cz + dd / 2 + PLAYER_RADIUS))
    shore_h = load_json(COLLIDERS_PATH)["meta"]["shore_height"]
    for cx, cz, w, dd in d["shore"]:
        rects.append((cx - w / 2 - PLAYER_RADIUS, cx + w / 2 + PLAYER_RADIUS,
                      cz - dd / 2 - PLAYER_RADIUS, cz + dd / 2 + PLAYER_RADIUS))
    return rects


def point_blocked(x, z, rects):
    for x0, x1, z0, z1 in rects:
        if x0 < x < x1 and z0 < z < z1:
            return True
    return False


def reachable(rid, spawn, grid, rects):
    """0.5m 网格 BFS：返回可达格集合 (i,j)（子格坐标，值 = 米/SUBCELL）。"""
    land = set((i, j) for i, j in grid[rid])
    def ok(si, sj):
        x, z = (si + 0.5) * SUBCELL, (sj + 0.5) * SUBCELL
        if abs(x) > ARENA_HALF or abs(z) > ARENA_HALF:
            return False
        if (int(x // 1.0), int(z // 1.0)) not in land:
            return False
        return not point_blocked(x, z, rects)
    start = (int(spawn[0] // SUBCELL), int(spawn[1] // SUBCELL))
    seen = {start}
    q = deque([start])
    while q:
        si, sj = q.popleft()
        for di, dj in ((1, 0), (-1, 0), (0, 1), (0, -1)):
            n = (si + di, sj + dj)
            if n in seen or not ok(*n):
                continue
            seen.add(n)
            q.append(n)
    return seen


def check_layout(grid, verbose=True):
    """校核 LAYOUT（或已生成的 missions.json）里的全部点位。返回问题列表。"""
    problems = []
    rects_cache = {}
    reach_cache = {}
    for rid, L in LAYOUT.items():
        rects = blocked_rects(rid)
        rects_cache[rid] = rects
        reach = reachable(rid, L["spawn"], grid, rects)
        reach_cache[rid] = reach
        pts = [("spawn", L["spawn"]), ("beacon", L["beacon"]), ("checkpoint", L["checkpoint"])]
        if L["gate"]:
            pts.append(("gate", L["gate"]))
        if L["power_node"]:
            pts.append(("power_node", L["power_node"]))
        for e in L["enemies"]:
            pts.append(("enemy:" + e[0], [e[1], e[2]]))
        for p in L["pickups"]:
            pts.append(("pickup:" + p[0], [p[1], p[2]]))
        for s in L["sites"]:
            pts.append(("site:" + s["id"], s["pos"]))
        for name, (x, z) in pts:
            if abs(x) > ARENA_HALF or abs(z) > ARENA_HALF:
                problems.append("%s %s @(%.1f,%.1f) 超出场地" % (rid, name, x, z))
                continue
            if point_blocked(x, z, rects):
                problems.append("%s %s @(%.1f,%.1f) 压在障碍/岸线上" % (rid, name, x, z))
                continue
            sub = (int(x // SUBCELL), int(z // SUBCELL))
            # 区域门立在陆缘（玩家只需走到门前 2m 内触发），按「邻近可达」判定
            tol = 4 if name == "gate" else 1
            if sub not in reach and all(abs(si - sub[0]) > tol or abs(sj - sub[1]) > tol for si, sj in reach):
                problems.append("%s %s @(%.1f,%.1f) 从出生点 BFS 不可达" % (rid, name, x, z))
        if verbose:
            print("%-12s 可达子格 %4d  检查点位 %2d  障碍/岸线 %2d" % (rid, len(reach), len(pts), len(rects)))
    return problems, reach_cache


# ---------------------------------------------------------------------------
# 输出
# ---------------------------------------------------------------------------

def make_missions():
    m = meta()
    out = {
        "_meta": {
            "owner": "design",
            "status": "v0.2-map-based",
            "source": "整岛模型 qingyu_island_full.glb（经 tools/slice_island.py 切区）+ regions_meta.json + colliders.json",
            "note": "全部任务点按整张岛屿地图的真实陆地/建筑分布重新分配；island_pos 是整岛模型坐标（同一张图），pos 是关卡局部坐标（米）。任务链 chain 顺序执行，全部完成才净化区域并开门。",
            "coord_note": "pos.x = (island_x - center_x) * scale；pos.z = (island_z - center_z) * scale；scale=%.5f（全岛统一缩放，整体放大 3 倍后的世界比例），center 见 regions_meta.json。由 tools/mission_map.py --generate 生成。" % SCALE,
            "type_note": "survey/story = 到地标按 E 交互；restart = 重启能源节点；clear = 击败本区所有怪物；recover = 拾取本区所有装备；boss = 击败 Boss",
            "validation": "tools/mission_map.py --check：全部点位不在障碍/岸线盒内、在 ±%.1f 内、0.5m 网格 BFS 从出生点可达；全岛↔局部坐标换算一致" % ARENA_HALF,
        },
        "island": {
            "source": "assets/models/island/qingyu_island_full.glb（用户提供，881MB；仓库内为切分后的 5 个 region GLB）",
            "scale": SCALE,
            "ground_y": 10.9,
            "island_x_range": [-413.4, 1500.1],
            "island_z_range": [-596.0, 790.3],
            "size_m": [round((1500.1 + 413.4) * SCALE, 1), round((790.3 + 596.0) * SCALE, 1)],
            "regions": {},
        },
        "regions": {},
    }
    for rid, L in LAYOUT.items():
        mi = m[rid]
        def pair(p):
            return {"pos": [round(p[0], 2), round(p[1], 2)], "island_pos": to_island(rid, p)}
        sites = []
        for s in L["sites"]:
            sites.append({
                "id": s["id"], "name": s["name"], "kind": s["kind"],
                "detail": s["detail"], **pair(s["pos"]),
            })
        chain = []
        for c in CHAINS[rid]:
            entry = dict(c)
            if "site" in c:
                site = next(s for s in sites if s["id"] == c["site"])
                entry["pos"] = site["pos"]
                entry["island_pos"] = site["island_pos"]
                entry["landmark"] = site["name"]
            elif c["type"] == "restart":
                entry["pos"] = pair(L["power_node"])["pos"]
                entry["island_pos"] = pair(L["power_node"])["island_pos"]
                entry["landmark"] = "能源节点"
            chain.append(entry)
        out["regions"][rid] = {
            "title": L["title"],
            "brief": L["brief"],
            "geom": L["geom"],
            "center": [mi["center_x"], mi["center_z"]],
            "land_bbox_island": [mi["land_xmin"], mi["land_xmax"], mi["land_zmin"], mi["land_zmax"]],
            "spawn": pair(L["spawn"]),
            "beacon": pair(L["beacon"]),
            "checkpoint": pair(L["checkpoint"]),
            "gate": pair(L["gate"]) if L["gate"] else None,
            "gate_target": L["gate_target"],
            "power_node": pair(L["power_node"]) if L["power_node"] else None,
            "needs_node": bool(L["power_node"]),
            "beacon_entity": bool(L["beacon_entity"]),
            "beacon_checkpoint": bool(L["beacon_checkpoint"]),
            "enemies": [{"id": e[0], **pair([e[1], e[2]])} for e in L["enemies"]],
            "pickups": [{"id": p[0], "region": p[3], **pair([p[1], p[2]])} for p in L["pickups"]],
            "sites": sites,
            "story": L["story"],
            "chain": chain,
        }
        out["island"]["regions"][rid] = {
            "center": [mi["center_x"], mi["center_z"]],
            "land_bbox_island": [mi["land_xmin"], mi["land_xmax"], mi["land_zmin"], mi["land_zmax"]],
            "land_span_m": [mi["land_span_x"], mi["land_span_z"]],
        }
    return out


def print_grid(rid, grid, rects, reach):
    """打印某区 1m 陆地 ASCII 图（挑点用）：# 平地、^ 隆起、X 障碍/岸线、. 海、S 出生、数字 任务点。"""
    land = set((i, j) for i, j in grid[rid])
    L = LAYOUT[rid]
    pts = [("S", L["spawn"])]
    if L["gate"]:
        pts.append(("G", L["gate"]))
    if L["power_node"]:
        pts.append(("N", L["power_node"]))
    for k, s in enumerate(L["sites"]):
        pts.append((chr(ord("A") + k), s["pos"]))
    for k, e in enumerate(L["enemies"]):
        pts.append((str(k + 1), [e[1], e[2]]))
    for p in L["pickups"]:
        pts.append(("p", [p[1], p[2]]))
    def cell(i, j):
        x, z = i + 0.5, j + 0.5
        for ch, p in pts:
            if abs(p[0] - x) < 0.6 and abs(p[1] - z) < 0.6:
                return ch
        if (i, j) not in land:
            return "."
        if point_blocked(x, z, rects):
            return "X"
        if (int(x // SUBCELL), int(z // SUBCELL)) not in reach:
            return "~"
        return "#"
    print("\n=== %s (%s) ===" % (rid, L["geom"]))
    half = int(ARENA_HALF)
    print("    " + "".join(str(int(abs(i) // 10 % 10)) if i % 10 == 0 else " " for i in range(-half, half + 1)))
    for j in range(-half, half + 1):
        print("%3d " % j + "".join(cell(i, j) for i in range(-half, half + 1)))
    print("    站点: " + "  ".join("%s=%s" % (chr(ord("A") + k), s["id"]) for k, s in enumerate(L["sites"])))
    print("图例: S 出生 G 门 N 能源节点 p 拾取 1-9 怪物 A-Z 任务站点 # 可走陆地 X 障碍/岸线 ~ 不可达陆地 . 海")


def print_island_map(missions):
    """整岛总览：把五区地标按整岛坐标画在同一张 ASCII 图上。"""
    xs = missions["island"]["island_x_range"]
    zs = missions["island"]["island_z_range"]
    W, H = 92, 40
    def to_cell(ix, iz):
        return (int((ix - xs[0]) / (xs[1] - xs[0]) * (W - 1)),
                int((iz - zs[0]) / (zs[1] - zs[0]) * (H - 1)))
    canvas = [[" "] * W for _ in range(H)]
    # 各区陆地包围盒（用 = 描边）
    for rid, info in missions["island"]["regions"].items():
        x0, x1, z0, z1 = info["land_bbox_island"]
        a = to_cell(x0, z0); b = to_cell(x1, z1)
        for c in range(a[0], b[0] + 1):
            for r in (a[1], b[1]):
                if 0 <= r < H and 0 <= c < W and canvas[r][c] == " ":
                    canvas[r][c] = "="
        for r in range(a[1], b[1] + 1):
            for c in (a[0], b[0]):
                if 0 <= r < H and 0 <= c < W and canvas[r][c] == " ":
                    canvas[r][c] = "="
    marks = []
    for rid, R in missions["regions"].items():
        for key in ("spawn", "gate", "power_node"):
            p = R.get(key)
            if p:
                marks.append((p["island_pos"], {"spawn": "S", "gate": "G", "power_node": "N"}[key]))
        for e in R["enemies"]:
            marks.append((e["island_pos"], "e"))
        for p in R["pickups"]:
            marks.append((p["island_pos"], "p"))
        for s in R["sites"]:
            marks.append((s["island_pos"], "o"))
    legend = {}
    for ipos, ch in marks:
        c, r = to_cell(*ipos)
        if 0 <= r < H and 0 <= c < W:
            if canvas[r][c] not in (" ", "="):
                canvas[r][c] = "@"
            else:
                canvas[r][c] = ch
            legend.setdefault(ch, 0)
            legend[ch] += 1
    print("\n=== 青屿整岛任务地图（模型坐标 x %.0f..%.0f / z %.0f..%.0f，实际 %.0f×%.0f m） ===" % (
        xs[0], xs[1], zs[0], zs[1], *missions["island"]["size_m"]))
    for r, row in enumerate(canvas):
        print("|" + "".join(row) + "|")
    print("图例: = 各区陆地边界  S 出生  G 区域门  N 能源节点  o 任务地标  e 怪物  p 装备  @ 重叠地标")
    print("      x 向右增大（东），z 向下增大（南）；o 等标记位于各自区地块内，任务链见 data/missions.json")
    for rid, R in missions["regions"].items():
        print("\n[%s] %s" % (rid, R["title"]))
        for c in R["chain"]:
            if "island_pos" in c:
                print("  · %-28s 整岛(%.0f, %.0f)  局部(%.1f, %.1f)" % (
                    c["label"], c["island_pos"][0], c["island_pos"][1], c["pos"][0], c["pos"][1]))
            else:
                print("  · %-28s （计数型目标）" % c["label"])


def suggest_sites(grid, reach_cache):
    """点位推荐：在期望位置附近 0.5m 步进搜索「可达 + 不压障碍 + 不与其它点位过近」的空地。"""
    for rid, L in LAYOUT.items():
        rects = blocked_rects(rid)
        reach = reach_cache[rid]
        others = [L["spawn"], L["beacon"]]
        if L["gate"]:
            others.append(L["gate"])
        if L["power_node"]:
            others.append(L["power_node"])
        for e in L["enemies"]:
            others.append([e[1], e[2]])
        for p in L["pickups"]:
            others.append([p[1], p[2]])
        print("\n=== %s 站点推荐 ===" % rid)
        chosen = []
        for s in L["sites"]:
            x0, z0 = s["pos"]
            cand = []
            steps = 16
            for i in range(-steps, steps + 1):
                for j in range(-steps, steps + 1):
                    x, z = round(x0 + i * 0.5, 2), round(z0 + j * 0.5, 2)
                    if abs(x) > ARENA_HALF or abs(z) > ARENA_HALF:
                        continue
                    if point_blocked(x, z, rects):
                        continue
                    if (int(x // SUBCELL), int(z // SUBCELL)) not in reach:
                        continue
                    if any(abs(x - o[0]) < 1.8 and abs(z - o[1]) < 1.8 for o in others + chosen):
                        continue
                    cand.append(((x - x0) ** 2 + (z - z0) ** 2, x, z))
            cand.sort()
            if cand:
                _, x, z = cand[0]
                chosen.append([x, z])
                print("  %-14s 期望(%5.1f,%5.1f) → 建议(%5.1f,%5.1f)  整岛(%.0f,%.0f)" % (
                    s["id"], x0, z0, x, z, *to_island(rid, [x, z])))
            else:
                print("  %-14s 附近无合适空地" % s["id"])


def main():
    args = sys.argv[1:]
    grid = land_grid("--rebuild-grid" in args or not os.path.exists(LAND_GRID_PATH))
    if "--grid" in args:
        for rid in REGIONS:
            rects = blocked_rects(rid)
            reach = reachable(rid, LAYOUT[rid]["spawn"], grid, rects)
            print_grid(rid, grid, rects, reach)
    problems, reach_cache = check_layout(grid)
    if "--suggest" in args:
        suggest_sites(grid, reach_cache)
    if problems:
        print("\n!!! 点位校核未通过 (%d) !!!" % len(problems))
        for p in problems:
            print("  -", p)
    else:
        print("\n点位校核通过：全部点位在陆地、不压障碍/岸线、从出生点可达")
    if "--generate" in args:
        if problems:
            print("存在点位问题，未生成 missions.json")
            return 1
        with open(MISSIONS_PATH, "w", encoding="utf-8", newline="\n") as f:
            json.dump(make_missions(), f, ensure_ascii=False, indent=2)
            f.write("\n")
        print("written", os.path.relpath(MISSIONS_PATH, ROOT))
    if "--map" in args and os.path.exists(MISSIONS_PATH):
        print_island_map(load_json(MISSIONS_PATH))
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
