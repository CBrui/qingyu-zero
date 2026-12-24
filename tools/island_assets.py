#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""整岛模型里「与故事背景冲突」的素材名单（切区 / 清理共用）。

来源：用户提供的 qingyu_island_full.glb 出自 3d66 通用场景素材包，
节点名 / 材质名都是自动编号（3d66-VRayMtl-33636409-xxx），里面夹带了一整套
「军用机场 / 飞机编队」资产：喷气式战斗机与四发螺旋桨运输机。

《青屿·归零》创意设计文档「二、故事背景」里，青屿岛是 2048 年的国家级
「零碳示范岛」——海上风电、潮汐发电、屋顶光伏与梯次储能组成微电网，
「岛上几乎看不到烟囱与燃油车」，灾变后又被划为封锁区；玩家是驾驶检修机甲
「青鸾-07」的能源修复工程师，「任务从来不是消灭，而是修复」。
4.2 场景美术列出的五区地标（栈桥 / 运维艇 / 光伏板 / 风机 / 储能舱 / 母巢）
也没有任何军用飞行器。因此这批军机属于素材包串进来的非叙事（non-diegetic）
物件，不是设定，应该从地形里剔除。

识别方式：这些飞机各自独占一组 VRayMtl 材质，3ds Max 导出后按材质合并成
primitive；用 XZ 俯视投影可以清楚看到后掠翼双垂尾（战斗机）与四发螺旋桨
T 尾（运输机）轮廓。名单按材质名精确匹配，误伤不到风机 / 光伏板 / 输电塔。

名单（材质编号 + 前缀）：
  · VRayMtl 177–183 喷气战斗机（码头 1 架）：机身、机翼、座舱、垂尾、发动机等部件
  · VRayMtl 188–195 喷气战斗机编队（储能站 8 架）：另一套更高精度的战斗机资产
  · VRayMtl 170 / 184–187 四发螺旋桨运输机（岛心 3 架 + 储能站 1 架）
  · Standardmaterial 121–136 直升机编队 + 停机坪标记（岛心 3 架直升机）
    这组是 Standardmaterial 前缀，容易漏；俯视投影能看到旋翼 / 尾桨与地面停机标线。
"""

PREFIX_VRAY = "3d66-VRayMtl-33636409-"
PREFIX_STD = "3d66-Standardmaterial-33636409-"

# (编号, 类别, 说明, 前缀)；类别用于 cleanup_report.json 的替换装饰命名
AIRCRAFT_PARTS = [
    (177, "jet", "战斗机部件", PREFIX_VRAY),
    (178, "jet", "战斗机部件", PREFIX_VRAY),
    (179, "jet", "战斗机部件", PREFIX_VRAY),
    (180, "jet", "战斗机部件", PREFIX_VRAY),
    (181, "jet", "战斗机部件", PREFIX_VRAY),
    (182, "jet", "战斗机部件", PREFIX_VRAY),
    (183, "jet", "战斗机部件", PREFIX_VRAY),
    (188, "jet", "战斗机编队部件", PREFIX_VRAY),
    (189, "jet", "战斗机编队部件", PREFIX_VRAY),
    (190, "jet", "战斗机编队部件", PREFIX_VRAY),
    (191, "jet", "战斗机编队部件", PREFIX_VRAY),
    (192, "jet", "战斗机编队部件", PREFIX_VRAY),
    (193, "jet", "战斗机编队部件", PREFIX_VRAY),
    (194, "jet", "战斗机编队部件", PREFIX_VRAY),
    (195, "jet", "战斗机编队部件", PREFIX_VRAY),
    (170, "transport", "四发螺旋桨运输机机身", PREFIX_VRAY),
    (184, "transport", "四发螺旋桨运输机部件", PREFIX_VRAY),
    (185, "transport", "四发螺旋桨运输机部件", PREFIX_VRAY),
    (186, "transport", "四发螺旋桨运输机部件", PREFIX_VRAY),
    (187, "transport", "四发螺旋桨运输机部件", PREFIX_VRAY),
]
AIRCRAFT_PARTS += [(n, "rotor", "直升机编队 / 停机坪标记", PREFIX_STD)
                   for n in range(121, 137)]

AIRCRAFT_MATERIALS = frozenset(pre + str(n) for n, _, _, pre in AIRCRAFT_PARTS)
AIRCRAFT_KIND = {pre + str(n): kind for n, kind, _, pre in AIRCRAFT_PARTS}
