#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
《青屿·归零》配置校验 —— 只用 Python 标准库，本地与 CI 共用。

校验内容：
  1. 必需文件是否齐全（文档 / 分工 / 协作配置）
  2. data/*.json 能否解析，字段是否齐全
  3. 跨表引用：regions 里的敌人 / 装备 id 是否存在
  4. team/roles.yaml 的 owns 路径是否存在，是否被 .github/CODEOWNERS 覆盖
  5. 每个角色是否都有对应的 issue 表单与 role:* 标签

用法：python tools/validate_config.py
退出码：0 全部通过；1 有错误
"""
from __future__ import annotations

import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent

# 允许「尚未创建」的路径（由对应角色在里程碑内交付）
PLANNED = {
    "project.godot": "M1 由主程创建",
}

errors: list[str] = []
warnings: list[str] = []
passed: list[str] = []


def ok(msg: str) -> None:
    passed.append(msg)


def err(msg: str) -> None:
    errors.append(msg)


def warn(msg: str) -> None:
    warnings.append(msg)


def load_json(rel: str):
    p = ROOT / rel
    if not p.exists():
        err(f"缺少文件：{rel}")
        return None
    try:
        data = json.loads(p.read_text(encoding="utf-8"))
    except json.JSONDecodeError as e:
        err(f"{rel} 不是合法 JSON：{e}")
        return None
    ok(f"{rel} 解析通过")
    return data


def check_required_files() -> None:
    required = [
        "README.md",
        "docs/青屿归零_创意设计文档.docx",
        "docs/青屿归零_技术实现文档.docx",
        "docs/分工与协作规范.md",
        "docs/AI协作记录.md",
        "docs/design/README.md",
        "team/roles.yaml",
        "team/roster.yaml",
        ".github/CODEOWNERS",
        ".github/labels.yml",
        ".github/PULL_REQUEST_TEMPLATE.md",
        ".github/ISSUE_TEMPLATE/config.yml",
        "tests/测试记录.md",
        "assets/资源清单.md",
        "tools/validate_config.py",
        "data/enemies.json",
        "data/equipment.json",
        "data/level_up.json",
        "data/regions.json",
    ]
    for rel in required:
        if not (ROOT / rel).exists():
            err(f"缺少必需文件：{rel}")
    ok(f"必需文件检查完成（{len(required)} 项）")


def check_enemies(data: dict) -> set[str]:
    ids: set[str] = set()
    if not isinstance(data, dict) or "enemies" not in data:
        err("enemies.json 缺少顶层 enemies 数组")
        return ids
    need = {"id", "name", "hp", "attack", "speed", "drop_table", "ai_type", "behavior_params"}
    for i, e in enumerate(data["enemies"]):
        missing = need - set(e.keys())
        if missing:
            err(f"enemies.json 第 {i + 1} 条（{e.get('id', '?')}）缺字段：{sorted(missing)}")
        if e.get("id") in ids:
            err(f"enemies.json 出现重复 id：{e.get('id')}")
        for k in ("hp", "attack", "speed"):
            if not isinstance(e.get(k), (int, float)):
                err(f"enemies.json {e.get('id')}.{k} 必须是数字")
        for removed in ("defense", "exp_reward"):
            if removed in e:
                err(f"enemies.json {e.get('id')} 不应再包含已移除字段：{removed}")
        ids.add(e.get("id"))
    ok(f"enemies.json 字段检查完成（{len(ids)} 个敌人）")
    return ids


def check_equipment(data: dict) -> set[str]:
    ids: set[str] = set()
    if not isinstance(data, dict) or "equipment" not in data:
        err("equipment.json 缺少顶层 equipment 数组")
        return ids
    for i, item in enumerate(data["equipment"]):
        for k in ("id", "name", "source", "bonuses"):
            if k not in item:
                err(f"equipment.json 第 {i + 1} 条缺字段：{k}")
        for removed in ("defense", "speed"):
            if removed in item.get("bonuses", {}):
                err(f"equipment.json {item.get('id')} 的 bonuses 不应再包含已移除属性：{removed}")
        ids.add(item.get("id"))
    ok(f"equipment.json 字段检查完成（{len(ids)} 件装备）")
    return ids


def check_level_up(data: dict) -> None:
    if not isinstance(data, dict):
        err("level_up.json 顶层必须是对象")
        return
    for k in ("starting_stats", "combat", "mission"):
        if k not in data:
            err(f"level_up.json 缺少顶层字段：{k}")
    for k in ("max_hp", "attack", "energy"):
        if not isinstance(data.get("starting_stats", {}).get(k), (int, float)):
            err(f"level_up.json starting_stats.{k} 必须是数字")
    for removed in ("curve", "per_level", "level_cap", "heal_on_level_up"):
        if removed in data:
            err(f"level_up.json 不应再包含等级系统字段：{removed}")
    mission = data.get("mission", {})
    if not isinstance(mission, dict):
        err("level_up.json mission 必须是对象")
    else:
        repair = mission.get("repair", {})
        swarm = mission.get("swarm", {})
        for k in ("channel_time", "range", "damage_progress_loss", "interrupt_lockout", "decay_rate",
                  "interference_radius", "interference_per_enemy", "interference_cap"):
            if not isinstance(repair.get(k), (int, float)):
                err(f"level_up.json mission.repair.{k} 必须是数字")
        for k in ("interval", "count", "max_alive", "extraction_count"):
            if not isinstance(swarm.get(k), (int, float)):
                err(f"level_up.json mission.swarm.{k} 必须是数字")
    ok("level_up.json 字段检查完成（固定初始属性 / 战斗 / 任务参数；无等级系统）")


def check_regions(data: dict, enemy_ids: set[str], equip_ids: set[str]) -> None:
    if not isinstance(data, dict) or "regions" not in data:
        err("regions.json 缺少顶层 regions 数组")
        return
    regions = data["regions"]
    ids = {r.get("id") for r in regions}
    for r in regions:
        rid = r.get("id")
        for k in ("id", "name", "type", "requires", "monsters", "pickups"):
            if k not in r:
                err(f"regions.json {rid} 缺少字段：{k}")
        for req in r.get("requires", []):
            if req not in ids:
                err(f"regions.json {rid} 的 requires 引用了不存在的区域：{req}")
        if r.get("type") in ("main", "boss") and not r.get("scene"):
            err(f"regions.json {rid} 是主区域但没有 scene")
        if r.get("type") == "branch" and r.get("branch_of") not in ids:
            err(f"regions.json {rid} 的 branch_of 无效：{r.get('branch_of')}")
        if r.get("type") in ("main", "boss"):
            if not r.get("primary"):
                err(f"regions.json {rid} 缺少主目标 primary")
            if r.get("energy_node") and not isinstance(r.get("repair_time"), (int, float)):
                err(f"regions.json {rid} 是修复区但缺少数字 repair_time")
        if r.get("reinforce") and r.get("reinforce") not in enemy_ids:
            err(f"regions.json {rid} 的增援 reinforce 引用了不存在的敌人：{r.get('reinforce')}")
        for m in r.get("monsters", []):
            if m.get("enemy") not in enemy_ids:
                err(f"regions.json {rid} 引用了不存在的敌人：{m.get('enemy')}")
        for p in r.get("pickups", []):
            if p.get("type") == "equipment" and p.get("id") not in equip_ids:
                err(f"regions.json {rid} 引用了不存在的装备：{p.get('id')}")
    ok(f"regions.json 检查完成（{len(regions)} 个区域，跨表引用一致）")


def parse_roles_yaml() -> tuple[dict[str, list[str]], list[dict]]:
    """轻量解析 roles.yaml 的 roles[].owns 与 configs[]，避免依赖 PyYAML。"""
    roles: dict[str, list[str]] = {}
    configs: list[dict] = []
    path = ROOT / "team" / "roles.yaml"
    if not path.exists():
        return roles, configs
    section = None
    cur_role = None
    in_owns = False
    cur_cfg = None
    for raw in path.read_text(encoding="utf-8").splitlines():
        line = raw.rstrip()
        if not line.strip() or line.lstrip().startswith("#"):
            continue
        indent = len(line) - len(line.lstrip())
        stripped = line.strip()
        if indent == 0:
            section = stripped.split(":")[0]
            cur_role, in_owns, cur_cfg = None, False, None
            continue
        if section == "roles":
            if indent == 2 and stripped.startswith("- id:"):
                cur_role = stripped.split(":", 1)[1].strip()
                roles[cur_role] = []
                in_owns = False
            elif indent == 4 and stripped.startswith("owns:"):
                in_owns = True
            elif indent == 4 and stripped.endswith(":"):
                in_owns = False
            elif indent == 6 and in_owns and cur_role and stripped.startswith("- "):
                roles[cur_role].append(stripped[2:].strip())
        elif section == "configs":
            if indent == 2 and stripped.startswith("- path:"):
                cur_cfg = {"path": stripped.split(":", 1)[1].strip(), "owner": None}
                configs.append(cur_cfg)
            elif indent == 4 and cur_cfg is not None and stripped.startswith("owner:"):
                cur_cfg["owner"] = stripped.split(":", 1)[1].strip()
    return roles, configs


def check_roles_and_ownership() -> None:
    roles, configs = parse_roles_yaml()
    if not roles:
        err("team/roles.yaml 解析不到任何角色（roles 段）")
        return
    ok(f"roles.yaml 解析到 {len(roles)} 个角色：{', '.join(roles)}")

    codeowners_path = ROOT / ".github" / "CODEOWNERS"
    codeowners = codeowners_path.read_text(encoding="utf-8") if codeowners_path.exists() else ""

    for rid, owns in roles.items():
        if not owns:
            err(f"角色 {rid} 没有 owns 路径")
        for p in owns:
            target = ROOT / p
            if not target.exists():
                if p in PLANNED:
                    warn(f"{rid} owns {p} 尚未创建（{PLANNED[p]}）")
                else:
                    err(f"{rid} owns 的路径不存在：{p}")
            if f"/{p}" not in codeowners:
                err(f".github/CODEOWNERS 未覆盖 {rid} 的路径：/{p}")

    for cfg in configs:
        p = cfg["path"]
        if p.endswith("/"):
            if not (ROOT / p).is_dir():
                err(f"configs 里的目录不存在：{p}")
        elif not (ROOT / p).exists() and p not in PLANNED:
            err(f"configs 里的文件不存在：{p}")
        if cfg["owner"] not in roles:
            err(f"configs 里 {p} 的 owner 无效：{cfg['owner']}")

    # 每个角色都要有 issue 表单与 role:* 标签
    labels_path = ROOT / ".github" / "labels.yml"
    labels = labels_path.read_text(encoding="utf-8") if labels_path.exists() else ""
    for rid in roles:
        tpl = ROOT / ".github" / "ISSUE_TEMPLATE" / f"{rid}.yml"
        if not tpl.exists():
            err(f"缺少角色 issue 表单：.github/ISSUE_TEMPLATE/{rid}.yml")
        if f'role:{rid}' not in labels:
            err(f"labels.yml 缺少标签 role:{rid}")

    # roster 是否覆盖全部角色
    roster_path = ROOT / "team" / "roster.yaml"
    roster = roster_path.read_text(encoding="utf-8") if roster_path.exists() else ""
    for rid in roles:
        if not re.search(rf"^\s*-\s*role:\s*{re.escape(rid)}\s*$", roster, re.M):
            err(f"team/roster.yaml 缺少角色 {rid} 的成员行")
    if "待填" in roster:
        warn("team/roster.yaml 仍有「待填」的成员，填完后记得同步 .github/CODEOWNERS")

    ok(f"分工配置与 CODEOWNERS / issue 表单 / 标签 一致性检查完成（{len(configs)} 项配置归属）")


def main() -> int:
    print("=" * 60)
    print("《青屿·归零》配置校验")
    print("=" * 60)

    check_required_files()

    enemies = load_json("data/enemies.json")
    equipment = load_json("data/equipment.json")
    level_up = load_json("data/level_up.json")
    regions = load_json("data/regions.json")

    enemy_ids = check_enemies(enemies) if enemies else set()
    equip_ids = check_equipment(equipment) if equipment else set()
    if level_up:
        check_level_up(level_up)
    if regions:
        check_regions(regions, enemy_ids, equip_ids)

    check_roles_and_ownership()

    print(f"\n通过 {len(passed)} 项")
    if warnings:
        print(f"\n提醒 {len(warnings)} 项：")
        for w in warnings:
            print(f"  [WARN] {w}")
    if errors:
        print(f"\n错误 {len(errors)} 项：")
        for e in errors:
            print(f"  [ERR]  {e}")
        print("\n校验未通过，请修正后再提交。")
        return 1
    print("\n全部通过。")
    return 0


if __name__ == "__main__":
    sys.exit(main())
