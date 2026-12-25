#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""从已切分的 5 个区域 GLB 中剔除与故事背景冲突的军机素材，并输出清洁报告。

背景见 tools/island_assets.py：整岛 GLB 是 3d66 通用场景素材，夹带了喷气战斗机
与螺旋桨运输机编队，与「零碳示范岛 / 无燃油车 / 封锁区」设定冲突。切区工具
tools/slice_island.py 已同步这份名单，保证以后重切不会把军机带回来。

本工具只需要仓库内 5 个 region GLB（约 87MB），不需要 881MB 的原始整岛模型：

  python tools/island_cleanup.py            # 清理并重写 5 个 GLB + cleanup_report.json
  python tools/island_cleanup.py --check   # 只体检、打印将剔除的内容，不写文件

输出 assets/models/island/regions/cleanup_report.json 记录每处军机的关卡局部
坐标与占地，LevelBase._build_replacement_props() 会在原位补上符合设定的
「能源检修平台 / 储能箱」，避免地图上留下空洞。
"""
from __future__ import annotations

import argparse
import json
import os
import struct
import subprocess
import sys
from pathlib import Path

import numpy as np

from island_assets import AIRCRAFT_MATERIALS, AIRCRAFT_KIND

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
REGION_DIR = os.path.join(ROOT, "assets", "models", "island", "regions")
META_PATH = os.path.join(REGION_DIR, "regions_meta.json")
REPORT_PATH = os.path.join(REGION_DIR, "cleanup_report.json")
REGIONS = ["dock", "solar_array", "wind_slope", "storage_core", "nest"]

CT = {5120: ("i1", 1), 5121: ("u1", 1), 5122: ("i2", 2), 5123: ("u2", 2), 5125: ("u4", 4), 5126: ("f4", 4)}
NC = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4}
# 同一架飞机的多个材质部件重心相距通常 < 60 模型单位（≈5.7m）
CLUSTER_DIST = 60.0


def load_glb(path):
    data = Path(path).read_bytes()
    magic, _ver, _total = struct.unpack_from("<4sII", data, 0)
    if magic != b"glTF":
        raise ValueError("不是 GLB 文件: " + str(path))
    off = 12
    clen, _ctype = struct.unpack_from("<I4s", data, off)
    off += 8
    j = json.loads(data[off:off + clen].decode("utf-8"))
    off += clen
    blen, _btype = struct.unpack_from("<I4s", data, off)
    off += 8
    return j, data[off:off + blen]


def read_acc(j, binc, ai):
    a = j["accessors"][ai]
    bv = j["bufferViews"][a["bufferView"]]
    dt, sz = CT[a["componentType"]]
    nc = NC[a["type"]]
    cnt = a["count"]
    stride = bv.get("byteStride") or sz * nc
    base = bv.get("byteOffset", 0) + a.get("byteOffset", 0)
    if stride == sz * nc:
        arr = np.frombuffer(binc, dtype="<" + dt, count=cnt * nc, offset=base).reshape(cnt, nc)
    else:
        raw = np.frombuffer(binc, dtype=np.uint8, count=stride * cnt, offset=base).reshape(cnt, stride)
        arr = raw[:, :sz * nc].copy().view("<" + dt).reshape(cnt, nc)
    return arr, a["componentType"], a["type"]


def mat_name(j, mi):
    if mi is None or mi >= len(j.get("materials", [])):
        return ""
    return j["materials"][mi].get("name", "")


def prim_geometry(j, binc, pr):
    pos, _, _ = read_acc(j, binc, pr["attributes"]["POSITION"])
    idx, _, _ = read_acc(j, binc, pr["indices"])
    tri = idx.reshape(-1, 3).astype(np.int64)
    return pos.astype(np.float64), tri, pos[tri].mean(axis=1)


def cluster_parts(parts):
    """把同一架飞机的多个材质部件按重心距离并成物件簇。parts: [(kind, cx, cz, tris, bbox)]"""
    used = [False] * len(parts)
    out = []
    for i, (kind, cx, cz, _tris, _bbox) in enumerate(parts):
        if used[i]:
            continue
        group = [i]
        used[i] = True
        changed = True
        while changed:
            changed = False
            gx = float(np.mean([parts[k][1] for k in group]))
            gz = float(np.mean([parts[k][2] for k in group]))
            for k, p in enumerate(parts):
                if used[k] or p[0] != kind:
                    continue
                if abs(p[1] - gx) <= CLUSTER_DIST and abs(p[2] - gz) <= CLUSTER_DIST:
                    group.append(k)
                    used[k] = True
                    changed = True
        xs = [parts[k][4][0] for k in group] + [parts[k][4][1] for k in group]
        zs = [parts[k][4][2] for k in group] + [parts[k][4][3] for k in group]
        out.append({
            "kind": kind,
            "tris": int(sum(parts[k][3] for k in group)),
            "parts": len(group),
            "bbox_island": [round(float(min(xs)), 1), round(float(max(xs)), 1),
                            round(float(min(zs)), 1), round(float(max(zs)), 1)],
        })
    return out


class Repacker:
    """按保留下来的 primitive 重建 GLB（只保留仍在用的材质 / 贴图 / 图片）。"""

    def __init__(self, j, binc, name):
        self.src, self.binc = j, binc
        self.buf = bytearray()
        self.out = {
            "asset": {"version": "2.0", "generator": "qingyu-island-cleanup"},
            "scene": 0, "scenes": [{"nodes": [0]}],
            "nodes": [{"mesh": 0, "name": name}],
            "meshes": [], "materials": [], "textures": [], "images": [],
            "accessors": [], "bufferViews": [], "buffers": [{"byteLength": 0}],
        }
        if j.get("samplers"):
            self.out["samplers"] = j["samplers"]
        self.mat_map, self.tex_map, self.img_map = {}, {}, {}

    def add_view(self, data, target=34962):
        while len(self.buf) % 4:
            self.buf.append(0)
        off = len(self.buf)
        self.buf.extend(data)
        v = {"buffer": 0, "byteOffset": off, "byteLength": len(data)}
        if target:
            v["target"] = target
        self.out["bufferViews"].append(v)
        return len(self.out["bufferViews"]) - 1

    def add_acc(self, arr, ctype, atype, minmax=False):
        arr = np.ascontiguousarray(arr)
        vi = self.add_view(arr.tobytes())
        acc = {"bufferView": vi, "byteOffset": 0, "componentType": ctype,
               "count": int(arr.shape[0]), "type": atype}
        if minmax:
            acc["min"] = [float(v) for v in arr.min(axis=0)]
            acc["max"] = [float(v) for v in arr.max(axis=0)]
        self.out["accessors"].append(acc)
        return len(self.out["accessors"]) - 1

    def _img(self, ii):
        if ii in self.img_map:
            return self.img_map[ii]
        img = self.src["images"][ii]
        bv = self.src["bufferViews"][img["bufferView"]]
        off = bv.get("byteOffset", 0)
        raw = self.binc[off:off + bv["byteLength"]]
        vi = self.add_view(raw, None)
        self.out["images"].append({"bufferView": vi, "mimeType": img.get("mimeType", "image/jpeg")})
        self.img_map[ii] = len(self.out["images"]) - 1
        return self.img_map[ii]

    def _tex(self, ti):
        if ti in self.tex_map:
            return self.tex_map[ti]
        t = dict(self.src["textures"][ti])
        if "source" in t:
            t["source"] = self._img(t["source"])
        self.out["textures"].append(t)
        self.tex_map[ti] = len(self.out["textures"]) - 1
        return self.tex_map[ti]

    def _mat(self, mi):
        if mi in self.mat_map:
            return self.mat_map[mi]
        m = json.loads(json.dumps(self.src["materials"][mi]))

        def remap(t):
            if isinstance(t, dict) and "index" in t:
                nt = dict(t)
                nt["index"] = self._tex(t["index"])
                return nt
            return t

        pbr = m.get("pbrMetallicRoughness", {})
        for k in ("baseColorTexture", "metallicRoughnessTexture"):
            if k in pbr:
                pbr[k] = remap(pbr[k])
        for k in ("normalTexture", "occlusionTexture", "emissiveTexture"):
            if k in m:
                m[k] = remap(m[k])
        self.out["materials"].append(m)
        self.mat_map[mi] = len(self.out["materials"]) - 1
        return self.mat_map[mi]

    def add_prim(self, pr):
        attrs = {}
        for key in ("POSITION", "NORMAL", "TEXCOORD_0"):
            if key not in pr["attributes"]:
                continue
            arr, ctype, atype = read_acc(self.src, self.binc, pr["attributes"][key])
            attrs[key] = self.add_acc(arr, ctype, atype, minmax=(key == "POSITION"))
        idx, ctype, _atype = read_acc(self.src, self.binc, pr["indices"])
        flat = np.ascontiguousarray(idx).reshape(-1, 1)
        ip = {"attributes": attrs, "indices": self.add_acc(flat, ctype, "SCALAR"), "mode": 4}
        mi = pr.get("material")
        if mi is not None:
            ip["material"] = self._mat(mi)
        return ip

    def save(self, path, prims):
        self.out["meshes"].append({"name": Path(path).stem + "_terrain", "primitives": prims})
        while len(self.buf) % 4:
            self.buf.append(0)
        self.out["buffers"][0]["byteLength"] = len(self.buf)
        for k in ("materials", "textures", "images"):
            if not self.out[k]:
                self.out.pop(k, None)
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


def parse_glb_bytes(data):
    off = 12
    clen, _ctype = struct.unpack_from("<I4s", data, off)
    off += 8
    j = json.loads(data[off:off + clen].decode("utf-8"))
    off += clen
    blen, _btype = struct.unpack_from("<I4s", data, off)
    off += 8
    return j, data[off:off + blen]


def collect_aircraft(j, binc, meta_rid):
    """返回 (保留的 primitive, 军机部件, 剔除三角形数, 物件簇)。切区前后的 GLB 都能用。"""
    prims = j["meshes"][0]["primitives"]
    keep, parts = [], []
    removed_tris = 0
    for pr in prims:
        name = mat_name(j, pr.get("material"))
        if name in AIRCRAFT_MATERIALS:
            pos, tri, cen = prim_geometry(j, binc, pr)
            parts.append((
                AIRCRAFT_KIND[name], float(cen[:, 0].mean()), float(cen[:, 2].mean()), len(tri),
                [float(pos[:, 0].min()), float(pos[:, 0].max()), float(pos[:, 2].min()), float(pos[:, 2].max())],
            ))
            removed_tris += len(tri)
        else:
            keep.append(pr)
    clusters = cluster_parts(parts)
    cx, cz, s = meta_rid["center_x"], meta_rid["center_z"], meta_rid["scale"]
    for c in clusters:
        x0, x1, z0, z1 = c["bbox_island"]
        c["center"] = [round(((x0 + x1) * 0.5 - cx) * s, 2), round(((z0 + z1) * 0.5 - cz) * s, 2)]
        c["size_m"] = [round((x1 - x0) * s, 2), round((z1 - z0) * s, 2)]
    return keep, parts, removed_tris, clusters


def process(rid, meta, write):
    path = os.path.join(REGION_DIR, rid + ".glb")
    j, binc = load_glb(path)
    keep, parts, removed_tris, clusters = collect_aircraft(j, binc, meta[rid])
    info = {
        "prims_total": len(j["meshes"][0]["primitives"]), "prims_removed": len(parts), "prims_kept": len(keep),
        "tris_removed": removed_tris, "kinds": sorted(set(p[0] for p in parts)),
        "clusters": clusters, "size_mb_before": round(os.path.getsize(path) / 1024 / 1024, 2),
    }
    if write and parts:
        rp = Repacker(j, binc, rid + "_terrain")
        new_prims = [rp.add_prim(pr) for pr in keep]
        rp.save(path, new_prims)
        info["size_mb_after"] = round(os.path.getsize(path) / 1024 / 1024, 2)
    else:
        info["size_mb_after"] = info["size_mb_before"]
    return info


def resolve_base(arg_base):
    """基准版本：命令行 --base > 已有报告里的 base_commit > 当前 HEAD。
    固定基准后，即便清理结果已提交，报告仍可复现。"""
    if arg_base:
        return arg_base
    try:
        rep = json.loads(Path(REPORT_PATH).read_text(encoding="utf-8"))
        if rep.get("base_commit"):
            return str(rep["base_commit"])
    except Exception:
        pass
    return "HEAD"


def build_report_from_git(meta, base="HEAD"):
    """报告以「已提交的原始地形 GLB」为基准，记录到当前工作副本为止的全部剔除，
    不受清理跑了几轮影响（可复现）：LevelBase 用它把每处军机原位补成能源检修平台。"""
    try:
        sha = subprocess.check_output(["git", "rev-parse", base], cwd=ROOT,
                                      stderr=subprocess.DEVNULL).decode("ascii").strip()
    except Exception:
        sha = base
    report = {
        "base_commit": sha,
        "source": "3d66 qingyu_island_full.glb（含非叙事军机资产）",
        "note": "按 tools/island_assets.py 的材质名单剔除喷气战斗机 / 螺旋桨运输机 / 直升机编队；"
                "与创意设计文档「二、故事背景」「4.2 场景美术」的零碳示范岛设定冲突。"
                "报告以 git HEAD 的原始 region GLB 为基准生成（tools/island_cleanup.py --report-from-git 可重建），"
                "LevelBase._build_replacement_props() 会在这些坐标补上能源检修平台。",
        "scale": meta[REGIONS[0]]["scale"], "regions": {},
    }
    total = 0
    for rid in REGIONS:
        rel = "assets/models/island/regions/%s.glb" % rid
        try:
            raw = subprocess.check_output(["git", "show", base + ":" + rel], cwd=ROOT,
                                          stderr=subprocess.DEVNULL)
            j, binc = parse_glb_bytes(raw)
        except Exception as e:
            print("  [warn] 无法读取 git HEAD 的 %s：%s" % (rel, e))
            continue
        keep, parts, removed_tris, clusters = collect_aircraft(j, binc, meta[rid])
        cur = os.path.getsize(os.path.join(REGION_DIR, rid + ".glb"))
        report["regions"][rid] = {
            "prims_total": len(j["meshes"][0]["primitives"]),
            "prims_removed": len(parts), "prims_kept": len(keep),
            "tris_removed": removed_tris, "kinds": sorted(set(p[0] for p in parts)),
            "clusters": clusters,
            "size_mb_before": round(len(raw) / 1024 / 1024, 2),
            "size_mb_after": round(cur / 1024 / 1024, 2),
        }
        total += removed_tris
    report["tris_removed_total"] = total
    return report


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--check", action="store_true", help="只体检，不写文件")
    ap.add_argument("--report-from-git", action="store_true",
                    help="以 git 基准版本（默认报告记录的 base_commit）的原始地形 GLB 重建完整报告，不做清理")
    ap.add_argument("--base", default="", help="报告基准 commit，默认取已有报告的 base_commit 或 HEAD")
    args = ap.parse_args()
    meta = json.loads(Path(META_PATH).read_text(encoding="utf-8"))["regions"]
    base = resolve_base(args.base)
    if args.report_from_git:
        report = build_report_from_git(meta, base)
        Path(REPORT_PATH).write_text(json.dumps(report, ensure_ascii=False, indent=2), encoding="utf-8")
        print("报告已重建（基准 git HEAD，累计剔除 %d 三角形）-> %s" % (
            report["tris_removed_total"], REPORT_PATH))
        for rid, info in report["regions"].items():
            print("  [%-13s] %2d 个 primitive / %7d 三角形 / %d 处物件  %.2f -> %.2f MB" % (
                rid, info["prims_removed"], info["tris_removed"], len(info["clusters"]),
                info["size_mb_before"], info["size_mb_after"]))
        return 0
    total_tris = 0
    for rid in REGIONS:
        info = process(rid, meta, not args.check)
        total_tris += info["tris_removed"]
        print("[%-13s] 剔除 %2d/%2d primitive, %7d 三角形, %d 处物件 %s  体积 %.2f -> %.2f MB" % (
            rid, info["prims_removed"], info["prims_total"], info["tris_removed"],
            len(info["clusters"]), "/".join(info["kinds"]) or "-", info["size_mb_before"],
            info["size_mb_after"]))
        for c in info["clusters"]:
            print("      %-10s 局部坐标 (%6.2f,%6.2f)  占地 %5.2f×%5.2fm  %d 部件 / %d 三角形" % (
                c["kind"], c["center"][0], c["center"][1], c["size_m"][0], c["size_m"][1],
                c["parts"], c["tris"]))
    if not args.check:
        # 报告始终以「已提交原始版本 → 当前」为基准，不受清理跑了几轮影响
        report = build_report_from_git(meta, base)
        Path(REPORT_PATH).write_text(json.dumps(report, ensure_ascii=False, indent=2), encoding="utf-8")
        print("\n本轮剔除 %d 三角形；累计报告 %d 三角形 -> %s" % (
            total_tris, report["tris_removed_total"], REPORT_PATH))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
