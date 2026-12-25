# 青屿·归零

**碳中和孤岛修复计划** · 近未来 · 智慧能源 · 生态修复 3D 动作 RPG

`Godot 4.8` · `GDScript` · `Forward+` · 单关 10–15 分钟 · 智慧能源专业综合项目训练（项目一：游戏设计与开发）

---

2048 年，国家级「零碳示范岛」青屿在一场风暴潮后储能热失控。能源管理系统「盖娅（GAIA）」被污染传感器误导，把「最大化输出功率」当成唯一目标，指令机组超阈值运行，污染沿微电网蔓延全岛。你是「归蓝者」，驾驶机甲「青鸾-07」登陆青屿——不是去消灭什么，而是把这座失衡的岛修回来。

> 核心立意：真正的碳中和不是装机容量越大越好，而是 **效率、安全与生态** 三者的动态平衡。

---

## 初版原型（可玩）

> 状态：**可玩原型（四关新地图）**（2026-12-25）。全流程可通：码头 → 光伏阵列 → 风电坡地 → 岛心（原储能站核心内容并入）→ 归零结局。

- 引擎 Godot 4.8（Forward+）：**玩家机甲「青鸾-07」已换成真机模型** `assets/models/player/humanoid_mecha_rigged.glb`（9.5 万面 / 24 材质，原始 2.5m；**已用 Blender 4.2 + `tools/rig_mecha.py` 绑定 16 根人形骨骼**，带 skin 导出，源文件 `humanoid_mecha.glb` 保留；按机甲身高 `PLAYER_HEIGHT=1.9m`（仅比 1.75m 正常人类略高一点）换算局部缩放 0.76、转 180° 对齐前方 -Z，右手挂程序化武器；模型缺失时自动退回灰盒胶囊）；怪物 / 道具仍用基础几何体 + 发光材质搭灰盒；4 个关卡的场景是**独立小岛 GLB 场景**（`assets/models/levels/level_s1_dock.glb` 码头 / `level_s2_solar.glb` 光伏 / `level_s3_energy.glb` 风电能源 / `level_s4_core.glb` 岛心核心，96×96m 含地形 / 远景 / 海面 / 风机 / 建筑 / 道路），配色遵循「污染 vs 净化」（青蓝码头 / 蓝色光伏 / 绿色风电 / 紫红母巢）。
- 关卡场景（四关独立小岛，2026-12-25 换图）：四个关卡各是一个 **96×96m 小岛 GLB**（`assets/models/levels/level_s1_dock.glb` / `level_s2_solar.glb` / `level_s3_energy.glb` / `level_s4_core.glb`），中心平地地形高度 ≈0（可玩区约 ±24m），四周 12–19m 山脊 + 350m 远景山 + 420m 海面。`LevelBase._build_level_model()` 直接实例化 GLB（1:1 米制，与 1.9m 机甲比例一致）：`Terrain` + `Static_*` 建筑生成 **trimesh 碰撞**（树 / 草 / 云 / 岩石 / 道路 / 路缘不生成，避免卡人）；`SeaSurface` 换成动态海水材质并下移 0.35m 露出中心平地；`Rotor_*` 风机 / 雷达 / 母巢环在 `_process` 里绕轴旋转；`Static_cloud` 白色云块隐藏。场地 ±30m（60×60m）四周围墙兜底。**旧整岛切片地图已整体移除**（`assets/models/island/` 41MB、`tools/slice_island.py` / `island_*` / `mission_map.py` / `gen_level_maps.py`、旧底图、`storage_core` 区）。
- **地形碰撞与防涉水**：`Terrain` + 建筑 trimesh 碰撞（`StaticBody3D` + `ConcavePolygonShape3D`，挂在 `IslandCollision` 容器下，碰撞层 1；码头 10 / 光伏 15 / 风电 11 / 岛心 6 个碰撞体）。`assets/models/levels/level_grid.json`（`tools/level_map.py` 从 GLB 生成）给出每关 1m 可行走格（地形高度 −0.15…3.5m 且不在建筑障碍格，最大连通块）：码头 2756 / 光伏 2247 / 风电 2635 / 岛心 1901 格；`LevelBase.is_walkable()` 用它做兜底：玩家 / 敌人被瞬移到海面 / 山外会被拉回最后安全落点并提示「机甲不能涉水通行」。玩家 / 敌人都会被建筑挡住；能源节点 / 任务地标 / 信标 / 装备 / Boss 泄能节点均带实体碰撞；碰撞层约定不变（1 世界 / 2 玩家 / 4 敌人 / 8 受击盒）。
- **场景细节**：程序化天空（天顶 = 区域主色、地平线 = 压暗的雾色）＋ 动态海面（`assets/shaders/water.gdshader`，替换 GLB 自带 `SeaSurface` 的纯色材质）；地形与建筑开启投影；泛光（发光道具 / 能量场 / 信标柔光）；区域门「两侧金属立柱 + 半透明能量场」（`gate_field.gdshader`：锁定橙红、开启收起并转青，`add_gate` 两侧墙按门位置对齐到场地边界）；出生点 → 首个任务地标的导向光带 + 地面箭头（`MapDetails`，纯视觉无碰撞）；风机 / 雷达 / 母巢环旋转动画。
- **地图更换记录（2026-12-25）**：旧地图是 3d66 整岛素材切片（曾剔除 41 个 primitive / 638175 三角形的军机资产并补检修平台，见第 2 轮记录）；用户随后提供 4 个独立关卡场景 GLB（`level_s1_dock / s2_solar / s3_energy / s4_core`），按要求「做成 4 个关卡，把原有地图丢掉」：四关改为这 4 个场景，旧整岛资源与工具删除；原储能站核心的玩法内容（2 只电容兽、盖娅日志、储能推进靴 / 高压电矛）并入最终关 `nest`。新场景自带低模建筑 / 风机 / 浮标 / 运维船，无需再补装饰。
- 数据驱动：怪物、装备、区域全部读 `data/*.json`，改数值不用动代码。
- **系统精简**：等级 / 经验系统已取消（无升级、无经验条；怪物掉落的能量芯片改为恢复 15 能量）；角色属性只保留**生命 / 攻击**，**防御与速度**不再作为角色属性或装备词条；移动速度固定 5.0 m/s。
- 武器系统：4 把武器（标准检修工具 / 脉冲切割刃 / 高压电矛 / 净化重锤），`1`–`4` 选槽位、`Q` 快速切换；HUD 右侧「当前装备」面板实时显示武器 / 盔甲 / 靴子属性，底部武器栏高亮当前槽位。
- **武器手持建模**：4 把武器各有独立程序化模型并随切换即时替换——检修工具（短机身 + 凿头 + 状态灯）、脉冲切割刃（长刃 + 刃边发光 + 发射环）、高压电矛（长杆 + 矛头 + 三道线圈 + 后置电容）、净化重锤（长柄 + 方形锤头 + 贯穿能量核心）；发光件带呼吸脉动，线圈 / 发射环缓慢旋转。
- **武器差异反馈**：标准工具为常规火花；脉冲切割刃追加青色电流声与电弧环；高压电矛追加高音电流声与沿攻击方向的穿透电光；净化重锤追加沉闷叠层音与扩散冲击波。击退 / 镜头震动 / 受击形变按武器重量区分。
- **弹反**：在攻击挥击窗口内，落入前方判定范围的敌方弹幕会被弹反为友方弹道，自动追回射手（或最近敌人）并造成 1.5 倍伤害；武器攻击范围越大，可弹反的覆盖范围越远。
- 所有敌人（3 种普通怪 + Boss + 3 个泄能节点）头顶均有跟随相机朝向的血条，受伤即时缩短，死亡自动隐藏；**Boss 额外有 HUD 顶部大血条**（名称 / 阶段状态 / 生命数值，死亡或缺席自动隐藏）。
- **Boss 强化（2026-12-25）**：`NestBoss.gd` 新增两项主动进攻手段，护盾期也不再站桩挨打——① **任意召唤前几关的怪物**：召唤池 = 光伏阵列无人机 `drone` + 风电坡地浮游体 `wisp` + 储能站过载电容兽 `capacitor_beast`，洗牌袋抽取（一轮内三种各一只混编），每 8s 一波 3 只、场上召唤物上限 8，仅玩家进入 26m 才触发，召唤时有 `creature_roar` + 红圈特效 + Toast「母巢召来了增援：…」；② **激光束**：每 6.5s（暴露期 ×0.75 更快）先 1.1s 蓄能预警——锁定玩家当前方向画出闪烁红色射线 + 核心蓄能光球并 Toast「母巢蓄能激光！离开红色射线」，随后发射 1.5m 宽、22m 长的粗亮紫色光束（`gun_heavy` + `zap`），命中射线上的玩家（判定半宽 0.75m + 机甲半径 0.6m）造成 16 点 `electric` 伤害并有落点光爆；预警方向锁定不追踪，侧移 4m 即可躲避。参数全在 `data/enemies.json` 的 `nest_boss.behavior_params`（`summon_pool / summon_count / summon_max / summon_range / summon_interval / laser_interval / laser_warning / laser_duration / laser_range / laser_width / laser_damage`）；截图 `boss_laser_aim.png` / `boss_laser_fire.png` / `boss_summon.png`（`.workbuddy/screenshots/`）。
- **每关区域全局地图**：`M` / `Tab` 打开、`Esc` 关闭（打开时暂停）；`LevelMap.gd` 实时显示玩家朝向、任务目标、怪物、Boss、能源节点、装备、信标与区域门，右侧为任务进度、方位距离与四关总览缩略图（2×2，高亮本关）。
- **人物动作（骨骼 + 程序化双层）**：`scripts/player/MechaAnimator.gd` + `tests/ActionCapture.tscn` + `tools/rig_mecha.py`。模型已用 Blender 4.2 绑定 16 根人形骨骼（刚性权重，机械件不弯折），动画器按状态同时驱动两层：**骨骼层**——`run` 双腿反相摆动 + 屈膝、双臂反相摆，`dash` 后蹬，`attack` 右臂前挥 + 胸椎扭转，`hit` 张臂，`death` 松垂；**整体层**——待机呼吸、步频起伏 / 侧摆 / 前倾、冲刺俯冲 + 双推进器尾焰、受击后仰、死亡侧倒。只写 `visual.position.y / rotation.x / rotation.z`、`MechaModel.rotation.y`、`weapon_pivot.position` 与骨骼姿态，**不碰** PlayerController 负责的朝向、闪白缩放、挥击窗口与身高换算；六种姿态实机截图见 `.workbuddy/screenshots/action_*.png`。**动作细节特效**：挥击刀光弧 `SwingArc`（按武器配色 / 半径倍率，0.24s 放大淡出）、冲刺 4 条速度线 `DashLine1–4`、脚步尘土环 `DustPuff1–5`（池化复用）、待机重心微移 + 头部左右扫视。无骨骼时骨骼层自动跳过。
- **命中反馈分层（打击感）**：无人机 / 泄能节点 → 金属脆响 + 火花；污染浮游体 / 暴露母巢 → 湿润砍肉声 + 绿色溅射 + 明显挤压；过载电容兽 → 重击闷响 + 装甲金属音 + 橙色火花 + 冲击环。命中同时附带击退、受击形变与镜头震动，并随武器重量、暴击与伤害放大。
- **人物与道具比例（人类尺度，2026-12-25 比例修正）**：角色 / 敌人 / 道具全部保持 **1:1 米制**（`BODY_SCALE` / `MODEL_SCALE` = 1.0）：机甲（真机模型）高 **1.9m**（只比 1.75m 正常人类略高一点）、无人机 / 浮游体约 1.5m、电容兽约 1.9m、Boss 约 3.3m；信标 / 能源节点 / 终端 / 拾取物 / 区域门（6.0×4.4m）同尺度。碰撞模型同步：玩家胶囊 0.60×1.85（中心 0.925，半径按肩宽 1.21m 的一半，防穿模）、无人机碰撞 0.4×1.2 / 受击盒 0.85、攻击判定半径 1.45；交互半径 2.8–2.9m、净化脉冲 4.6m、冲刺 4.0m、相机 (0,6.4,8.8)（远景裁剪 360m）、敌人侦测 / 攻击 / 重砸 / 污染波范围保持人类尺度（见 `data/enemies.json`、`data/level_up.json`）。地图细节（导向光带 / 岸线警示灯 / 检修平台 / 运维艇 / 风机剪影 / 碎裂电弧）随全岛同比例放大 3 倍（`LevelBase.WORLD_K`），雾密度 0.004→0.0013、海面 260→900m、阴影距离 220m 同步适配大场地。
- **四关任务地图 + 任务链**：`data/missions.json` 以四个关卡场景为真相源 —— 每关点位用 `pos: [x, y, z]`（y = 地形高度，`tools/level_map.py` 从 Terrain 网格采样写入）；四关共 **18 步任务链 / 8 处任务地标 / 39 个点位**：码头（调度塔简报 → 修复节点）、光伏（西 / 中 / 东三处汇流箱 → 清怪 → 回收护甲 → 修复节点）、风电（北坡 / 东端风机基座 → 清怪 → 取回重锤 → 修复节点）、岛心（盖娅日志 → 清 2 只电容兽 → 回收推进靴与高压电矛 → 母巢外环锚点 → 平息母巢）。**修复能源节点 / 平息污染母巢是主目标**；地标校准、清怪、回收装备为可选目标，按顺序提示并允许提前达成。关卡点位统一由 `LevelBase._apply_mission_layout()` 读数据生成；`tools/level_map.py --check` 校验点位在可行走格 / 不压建筑 / y 与地形一致 / ±30m 内。地图与坐标表见 [`docs/关卡地图.md`](docs/关卡地图.md)。
- **音效与 BGM（全量版）**：`addons/qingyu_audio` 场景感知音频包（Kenney CC0）——7 个音效包 35 个逻辑音效 / 106 个变体 + 8 首 BGM，`AudioManager` 按真实度加权随机挑变体并避免连续重复；`AudioAutoWire` 自动接线按钮点击音；按区域切 explore / combat / boss，主区域净化后切回 explore，死亡切 gameover，结局切 contaminated；已接线事件：武器挥击（按武器变调）、命中材质（金属 / 软质 / 重击 / 护盾）、玩家受击、冲刺推进器、无人机电击、浮游体射击、电容兽蓄力低吼与重砸、Boss 污染波 / 召唤 / 护盾命中 / 破碎 / 重置、净化脉冲、拾取装备 / 能量芯片 / 重启节点、区域门、脚步循环。
- **主目标与 HUD**：本区主目标（按住 E 读条修复能源节点 / Boss 区平息污染母巢）完成即净化并开启区域门。左侧「任务目标」面板精简为：主目标进度、当前可选任务（带方位距离）、装备回收进度、威胁数量与近身干扰。受击打断（损失 15%、锁定 1 秒）、松手衰减 12%/秒；节点附近每只存活怪物使读条耗时 +20%（上限 +80%）；修复期间周期增援，完成后刷撤离波。
- 自动化测试 407 项全过：伤害公式（无防御）、固定属性（无等级 / 无防御与速度）、装备与武器加成、武器命名、武器切换、HUD 实时属性、区域解锁、掉落、关卡生成、人物碰撞、体型与碰撞模型（1.9m 机甲尺度：玩家胶囊 0.60×1.85 / 敌人碰撞与受击盒 / 交互半径 2.9m）、**四关新地图**（4 个关卡 GLB 齐全 / 地形 + 建筑 trimesh 碰撞 10·15·11·6 个 / 海面动态着色器与下移 / 风机 Rotor 旋转 / 射线命中 `Col_Static_*` / 玩家被护栏挡住 / 开阔地畅通 / `walk` 兜底拉回并提示不能涉水 / 点位不压建筑障碍格且在 ±29.5m 内 / 点位在可行走格内 / 任务链与编成一致）、**场景细节**（导向光带 / 区域门能量场开启后收起）、**DRG 式修复流程**（读条 / 受击打断 / 近身干扰 / 增援 / 只修复通关 / 只清怪不通关）、**分层命中反馈**（无人机金属打铁 / 浮游体砍肉 / 电容兽重甲 / 武器差异反馈）、**武器手持建模**、**弹反弹幕**、**鼠标轨道相机与鼠标战斗**（yaw/pitch 钳制 / WASD 相对相机 / 左键攻击 / 右键锁敌与解除 / 相机防穿墙射线）、**骨骼驱动 + 动作细节特效（刀光 / 速度线 / 尘土 / 待机微动）**、**Boss 强化**（召唤 + 蓄能激光束）、**防穿模**、**区域全局地图 / Boss 大血条 / 六种动作姿态 / 暂停菜单 / 失焦自动暂停**、能量不足 / 冷却中按技能边界。

**运行**

```bash
# 用编辑器打开（或 Godot 4.8 导入工程后按 F5）
godot --path .

# 无头自动化测试（407 项）
godot --headless --path . res://tests/TestRunner.tscn
```

**操作**：`W A S D` 移动（相对相机朝向）· **鼠标移动转动视角**（轨道相机，yaw 水平旋转 / pitch 俯仰 9°–66°，人物朝向跟随视角）· **鼠标左键** 普通攻击（与 `J` 等价，挥击可弹反敌方弹幕）· **鼠标右键** 锁定 / 解除最近敌人（头顶红色圆环，锁定时攻击自动面向目标）· `Shift` 冲刺（耗能）· `J` 普通攻击 · `K` 净化脉冲（30 能量，范围伤害）· **按住 `E` 修复能源节点** / 交互翻页 · `1`–`4` 切换武器 · `Q` 快速切换上一把武器 · `M` / `Tab` 打开区域地图（`Esc` 关闭） · **`Esc` 打开 / 关闭暂停菜单**（暂停场景树并释放鼠标，可点「继续游戏 / 退出游戏」；**窗口失焦 / 最小化时自动暂停**）。UI 弹窗 / 结算 / 死亡时自动释放鼠标，可点击按钮。

**一局流程**：进入区域 → 修复能源节点（按住 `E` 读条）→ 受击打断后继续读条 → 修复完成开启区域门 → 前往下一区。任务地标、清怪、装备回收为可选目标。

**初版对照技术文档**

| 技术文档 | 初版实现 | 说明 |
| --- | --- | --- |
| 1.2 工程结构 | `scenes/` + `scripts/` 同构 | 场景为「根节点 + 脚本」，几何体由脚本构建（待美术替换） |
| 2.1 玩家与相机 | `scripts/player/PlayerController.gd` | **鼠标轨道相机**（鼠标移动改 `cam_yaw` / `cam_pitch`，绕玩家球面，`cam_dist` 保持 10.22m，pitch 钳制 9°–66°，lerp 平滑跟随；**射线防穿墙** `_ray_cam_dist()` 命中世界层后拉近到墙前、遮挡解除平滑回弹）；WASD 相对相机朝向；待机时人物朝向跟随视角；Shift 冲刺耗能冷却；玩家与敌人身体互相碰撞阻挡；玩家外观 = `humanoid_mecha_rigged.glb` 带骨骼真机模型（16 根人形骨骼 + 刚性权重，灰盒兜底）+ 可切换武器挂件 + `MechaAnimator` 骨骼/程序化动作 |
| 2.2 战斗 | `scripts/combat/DamageCalculator.gd` · `Hitbox.gd` | Area3D 判定 + 0.4s 无敌帧 + 技能冷却；伤害公式为纯函数，可单测 |
| 2.3 三怪 AI | `Drone.gd` / `Wisp.gd` / `CapacitorBeast.gd` | 状态机巡逻追击 / 保持距离投射物 / 红圈预警蓄力重击 |
| 2.4 Boss 破盾 | `NestBoss.gd` + `EnergyNode.gd` | SHIELDED → EXPOSED → PHASE_RESET → DEFEATED；66% / 33% 重新护盾；护盾期也持续召唤前几关怪物（无人机 / 浮游体 / 电容兽混编，上限 8）并发射可躲避的蓄能激光束（16 electric，22m 射程） |
| 2.5 固定属性 | `GameState.reset_new_game()` | 等级 / 经验系统已取消；初始生命 / 攻击 / 能量读 `level_up.json` 的 `starting_stats` |
| 2.6 装备 / 武器 | `EquipmentSystem.gd` · `GameState.select_weapon_slot()` | 护甲 / 靴子常驻加成；4 把可切换武器（攻击加成、攻速、范围、电弧 AOE），武器加成只算当前一把，`1`–`4` / `Q` 切换 |
| 2.7 关卡连接 | `RegionGate.gd` / `Beacon.gd` / `PowerNode.gd` / `MissionSystem.gd` | 主目标 = 按住 `E` 读条修复能源节点（Boss 区为平息污染母巢），完成即净化并开启区域门；其余任务链步骤为可选目标；信标菜单传送已净化区域；区域门外观 = 立柱 + 能量场（`gate_field.gdshader`） |
| 任务 / 地点 | `data/missions.json` · `MissionSystem.gd` · `MissionSite.gd` · `LevelBase._apply_mission_layout()` · `tools/level_map.py` | 四关任务地图（`pos: [x, y, z]`，y = 地形高度）、顺序可选任务链、HUD 当前可选任务与方位提示；点位经 1m 可行走格校核（`level_map.py --check`） |
| 地形 / 场景 | `LevelBase._build_level_model()` · `_setup_rotor()` · `_build_guide_marks()` · `tools/level_map.py` | 四关小岛 GLB（`assets/models/levels/`）：Terrain + 建筑 trimesh 碰撞（`IslandCollision`）、`SeaSurface` 动态海水、`Rotor_*` 旋转、导向光带；1m 可行走格 `level_grid.json` 兜底防涉水 |
| 2.8 存档重试 | `scripts/systems/SaveSystem.gd` | 存档点写 `user://save.json`；死亡保留装备、仅重置当前区怪 |
| 2.9 UI / 剧情 | `HUD.gd` / `Dialog.gd` / `ResultPanel.gd` / `PauseMenu.gd` | HUD、属性面板高亮、当前装备面板（武器 / 盔甲 / 靴子属性实时刷新）、武器栏、伤害飘字、盖娅日志、结局与通关统计；**暂停菜单**（Esc 暂停场景树 + 释放鼠标 + 继续 / 退出；地图开着时 Esc 优先关地图） |
| 音效 / BGM | `addons/qingyu_audio/scripts/AudioManager.gd` · `AudioAutoWire.gd`（Autoload） | 场景感知全量音效包：35 逻辑音效 / 106 变体（按真实度加权挑变体）+ 8 首 BGM；区域 → explore / combat / boss，死亡 → gameover，结局 → contaminated；`AudioAutoWire` 自动接按钮点击音；其余事件在脚本里 `play_sfx_global` 接线（Kenney CC0） |
| 五、测试 | `tests/TestRunner.gd` · `tests/测试记录.md` · `tests/人工验收清单.md` | T1–T7 / B1–B5 已逐条回填并挂真实断言名，407 项全过（含四关点位校核、trimesh 碰撞与防涉水、修复读条 / 近身干扰 / 增援、分层命中反馈、武器建模与反馈、弹反弹幕、鼠标轨道相机与鼠标战斗、Boss 强化、防穿模、骨骼与动作细节、区域全局地图 / Boss 大血条 / 六种动作姿态、暂停菜单 / 失焦自动暂停、能量不足 / 冷却中按技能边界），记录见 `tests/测试记录.md`；真人验收项见人工验收清单 |

> 初版偏差：`Main.tscn` 作为常驻容器切换区域子场景（场景仍是独立 `.tscn`，`GameState` 仍为唯一真相源），替代技术文档 2.7 的 `change_scene_to_file`；输入映射已写入 `project.godot`，可用 `tools/setup_input_map.gd` 重新生成。

## 仓库导航

| 我想…… | 去哪里 |
| --- | --- |
| 看创意设计 / 技术实现方案 | [`docs/`](docs/) |
| 知道自己该干什么 | [`team/roles.yaml`](team/roles.yaml)（分工真相源） |
| 看文字版的协作规则 | [`docs/分工与协作规范.md`](docs/分工与协作规范.md) |
| 看四关的地图、任务地点与任务链 | [`docs/关卡地图.md`](docs/关卡地图.md) |
| 改数值 | [`data/`](data/)（只由策划改，改完跑校验） |
| 提需求 / 报 Bug | [Issues](../../issues/new/choose) → 选对应角色表单 |
| 看哪个配置文件归谁管 | 下方[配置文件速查](#配置文件速查) |

## 分工总表

| 角色 | 代号 | 负责目录（可写） | 一句话职责 | 核心交付 |
| --- | --- | --- | --- | --- |
| 🎨 **美术** | `art` | `assets/models` `assets/textures` `assets/ui` `assets/vfx` | 把「污染 vs 净化」的二元色彩做成看得见、认得出的低模资产与特效 | 风格规范、青鸾-07、三怪 + Boss、四关场景块、UI 与粒子、资源清单 |
| 📐 **策划**（数值 & 玩法机制） | `design` | `data/` `docs/design/` | 把专业概念翻译成可调数值与可验证规则 | 四张数值表、机制规格、成长曲线、关卡映射、数值验证表 |
| 🧭 **主程** | `lead` | `project.godot` `scripts/autoload` `scripts/systems` `scripts/combat` `scenes/levels` `.github` `team` `tools` | 守住 GameState 单一真相源，保证 main 随时可运行 | 工程骨架、GameState、核心系统、关卡连接与传送、评审与集成 |
| 💻 **程序** | `dev` | `scripts/player` `scripts/enemies` `scripts/ui` `scenes/player` `scenes/enemies` `scenes/props` `scenes/ui` | 把机制规格变成手感，先跑通再打磨 | 玩家控制、三种怪 AI、Boss 三节点破盾、UI 绑定、道具交互 |
| 🧹 **打杂**（音效 + 测试） | `misc` | `assets/audio/` `tests/` `docs/AI协作记录.md` | 让问题在答辩前暴露，让声音和证据都齐全 | 音效清单与接入、T1–T7 测试记录、边界回归、Bug 单、演示录屏与归档 |

> 每个角色完整的交付物、完成口径（`done_when`）、里程碑与交接对象，都在 [`team/roles.yaml`](team/roles.yaml) 里；改分工只改那一个文件。

## 仓库结构

```
qingyu-zero/
├── README.md                     # 你在这里
├── project.godot                 # 工程配置：输入映射 / Autoload / 渲染后端
├── docs/
│   ├── 青屿归零_创意设计文档.docx     # 创意设计（故事 / 流程 / 美术）
│   ├── 青屿归零_技术实现文档.docx     # 技术实现（结构 / 系统 / 数值 / 测试）
│   ├── 分工与协作规范.md             # 分工原则、分支规范、交接协议、答辩分工
│   ├── AI协作记录.md                # 课程要求：AI 工具 / 提示词 / 验证方式
│   ├── 关卡地图.md                   # 四关总览图 + 任务链 / 地标坐标表
│   └── design/                      # 策划的机制规格与数值说明
├── team/
│   ├── roles.yaml                   # ★ 角色分工配置（唯一真相源）
│   └── roster.yaml                  # 成员名单（填 GitHub 用户名）
├── .github/                         # CODEOWNERS / labels / 五套角色 issue 表单 / PR 模板 / CI
├── data/                            # 策划的数值配置（程序只读）
│   ├── enemies.json                 # 三怪 + Boss
│   ├── equipment.json               # 3 件装备
│   ├── level_up.json                # 固定初始属性 / 战斗基础参数 / 任务参数（无等级系统）
│   ├── regions.json                 # 四关 + 两条支线的解锁与编成
│   └── missions.json                # 四关任务地图：地标 / 点位 [x, y, z] / 任务链
├── scenes/
│   ├── Main.tscn                    # 主场景：区域容器 + 全局 UI
│   ├── player/Player.tscn           # 玩家「青鸾-07」
│   ├── enemies/                     # Drone / Wisp / CapacitorBeast / NestBoss
│   ├── levels/                      # Dock / SolarArray / WindSlope / StorageCore / NestBoss
│   ├── props/                       # Chip / Equipment / Beacon / RegionGate / PowerNode / MissionSite / MissionSite
│   └── ui/                          # HUD / Dialog / ResultPanel / BeaconMenu / PauseMenu / LevelMap
├── addons/qingyu_audio/             # 全量音效包：AudioManager + AudioAutoWire + 7 包 35 音效（106 变体）+ 8 BGM
├── scripts/
│   ├── autoload/GameState.gd        # 全局状态单例（唯一真相源）
│   ├── player/                      # PlayerController（移动/战斗/朝向）+ MechaAnimator（骨骼 + 程序化动作）
│   ├── combat/                      # DamageCalculator / Hitbox / Hurtbox / SkillCooldown
│   ├── enemies/                     # EnemyBase / Drone / Wisp / CapacitorBeast / NestBoss / EnergyNode / Projectile
│   ├── systems/                     # Main / LevelBase / EquipmentSystem / DropSystem / SaveSystem / LevelSystem / MissionSystem / Interactable / FloatingText
│   │   └── levels/                  # 四个关卡脚本（Dock / SolarArray / WindSlope / NestBoss）
│   ├── props/                       # Chip / Equipment / Beacon / RegionGate / PowerNode / MissionSite
│   └── ui/                          # HUD / Dialog / ResultPanel / BeaconMenu
├── assets/                          # models/player/humanoid_mecha_rigged.glb（带骨骼玩家模型）、models/levels/level_s1_dock.glb … level_s4_core.glb（四关小岛场景 + level_grid.json）、ui/maps（四关底图 + 总览）
│   ├── shaders/                     # water.gdshader（动态海面）/ gate_field.gdshader（区域门能量场）
│   └── 其余灰盒占位 + ui/default_font.tres
│   └── 资源清单.md                   # 资产来源、作者、许可证登记
├── tests/
│   ├── 测试记录.md                   # T1–T7 / B1–B5 验收回填 + 各轮执行记录
│   ├── 人工验收清单.md               # 真人过一遍的项目（演示录屏 / 手感 / 帧率 / 音效实听 / 提交目录）
│   ├── TestRunner.tscn / .gd        # 无头自动化测试（407 项）
│   ├── Capture.tscn / .gd           # 开发用截图脚本
│   └── ActionCapture.tscn / .gd     # 六种动作姿态截图（action_*.png）
└── tools/
	├── validate_config.py           # 校验 data/*.json 与分工配置
	├── rig_mecha.py                 # Blender 4.2 后台脚本：给玩家模型绑 16 根骨骼 + 刚性权重并导出带 skin GLB
	├── setup_input_map.gd           # 生成 project.godot 输入映射
	├── level_map.py                 # 新四关地图工具：GLB → 地形高度 / 建筑障碍格 / 可行走格 + 地图底图 + 点位校验
```

## 配置文件速查

| 文件 | 归属 | 作用 | 什么时候改 |
| --- | --- | --- | --- |
| `team/roles.yaml` | 主程 | 分工唯一真相源：角色 / 目录 / 交付物 / 里程碑 / 配置归属 | 分工或交付物调整时 |
| `team/roster.yaml` | 主程 | 成员名单与 GitHub 用户名 | 成员确定或变动时 |
| `.github/CODEOWNERS` | 主程 | 路径 → 评审人，PR 自动 @ 对应角色 | 填完 roster 后同步 |
| `.github/labels.yml` | 主程 | 标签目录 | 标签体系调整时 |
| `.github/ISSUE_TEMPLATE/*.yml` | 主程 | 美术 / 策划 / 主程 / 程序 / 打杂 五套 issue 表单 | 协作流程调整时 |
| `data/enemies.json` 等 4 个 | 策划 | 怪物 / 装备 / 成长 / 区域 数值 | 平衡调整，改完跑校验 |
| `data/missions.json` | 策划 | 四关任务地图：地标 / 点位 [x, y, z] / 任务链 | 重新分配任务地点或改任务顺序时，跑 `tools/level_map.py --check` |
| `tools/level_map.py`、`assets/models/levels/level_grid.json` | 主程 | 从关卡 GLB 生成可行走格 / 障碍格 / 地图底图 | 换关卡 GLB 或移动建筑后，跑 `python tools/level_map.py` 并同步 missions.json 点位 |
| `project.godot` | 主程 | 工程配置、输入映射、Autoload 注册 | 新增输入动作或单例时 |
| `tests/测试记录.md` | 打杂 | T1–T7 与边界用例的执行记录 | 每轮测试后 |
| `assets/资源清单.md` | 美术 + 打杂 | 所有外部资产的来源与许可证 | 新增任何资产时 |
| `docs/AI协作记录.md` | 打杂 | 课程要求的 AI 使用记录 | 每次用 AI 产出后 |

## 协作流程

**分支命名**：`<角色>/<主题>`，例如 `art/player-mech-model`、`design/tune-drone-hp`、`dev/boss-shield-fsm`、`misc/test-round-1`、`lead/gamestate-singleton`。

**提交信息**：`<角色>: <做了什么>`，例如 `design: 怪① 生命 40 → 50`、`dev: 补上受击无敌帧`。

**PR**：按模板勾选自检清单；`CODEOWNERS` 会自动 @ 对应角色的评审人；代码类 PR 主程必须审；24 小时内给评审意见；`main` 永远可运行。

**Issue**：每个角色一套表单（见 Issues → New issue），提交时自动打上 `role:*` 标签。

**数值变更**：只改 `data/*.json`，不碰代码；改完本地跑 `python tools/validate_config.py`；在 PR 里附「改前 → 改后」与影响说明（对通关时长 / 难度 / 验收用例的影响）。

## 快速开始

```bash
git clone https://github.com/CBrui/qingyu-zero.git
cd qingyu-zero

python tools/validate_config.py                 # 校验数值表与分工配置（只用标准库）
godot --path .                                  # 运行初版原型（Godot 4.8）
godot --headless --path . res://tests/TestRunner.tscn   # 无头自动化测试（407 项）
```

1. 读一遍 `docs/` 里的两份文档，再打开 [`team/roles.yaml`](team/roles.yaml) 找到自己的角色。
2. 按角色的交付物（`deliverables`）认领任务，用对应角色模板提 issue。
3. 从 `main` 切分支开发，PR 合并前不直接推 `main`。

> 引擎：Godot 4.8（Windows，Forward+）。`project.godot` 已就绪：输入映射、Autoload `GameState`、默认中文字体都在里面。

## 里程碑

| 里程碑 | 时间 | 出口标准 |
| --- | --- | --- |
| **M0 立项** | 第 1 周 | 仓库就绪 · 两份文档入库 · 分工确认 · roster 填完 |
| **M1 骨架可运行** | 第 2 周 | `project.godot` 就绪 · 玩家能在码头移动 · 相机跟随 |
| **M2 战斗闭环** | 第 3–4 周 | 击败怪①掉能量芯片 → 穿绝缘护甲后同一只怪伤害下降 |
| **M3 内容完整** | 第 5–6 周 | 三怪 + Boss 三节点破盾 + 四关连通 + 信标传送 + 存档重试 + 音效接入 |
| **M4 验收答辩** | 第 7 周 | T1–T7 全过 · 演示录屏 · AI 协作记录 · 资源清单 · 提交目录检查 |

## 文档

- [`docs/青屿归零_创意设计文档.docx`](docs/青屿归零_创意设计文档.docx) —— 故事背景、游戏流程、关卡路线、美术风格
- [`docs/青屿归零_技术实现文档.docx`](docs/青屿归零_技术实现文档.docx) —— 工程结构、核心系统、关键数值、测试与验收
- [`docs/分工与协作规范.md`](docs/分工与协作规范.md) —— 分支规范、交接协议、DoD、答辩分工
