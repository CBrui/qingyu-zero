# 青屿·归零

**碳中和孤岛修复计划** · 近未来 · 智慧能源 · 生态修复 3D 动作 RPG

`Godot 4.8` · `GDScript` · `Forward+` · 单关 10–15 分钟 · 智慧能源专业综合项目训练（项目一：游戏设计与开发）

---

2048 年，国家级「零碳示范岛」青屿在一场风暴潮后储能热失控。能源管理系统「盖娅（GAIA）」被污染传感器误导，把「最大化输出功率」当成唯一目标，指令机组超阈值运行，污染沿微电网蔓延全岛。你是「归蓝者」，驾驶机甲「青鸾-07」登陆青屿——不是去消灭什么，而是把这座失衡的岛修回来。

> 核心立意：真正的碳中和不是装机容量越大越好，而是 **效率、安全与生态** 三者的动态平衡。

---

## 初版原型（可玩）

> 状态：**灰盒可玩原型**（2026-12-24）。全流程可通：码头 → 光伏阵列 → 风电坡地 → 储能站核心 → 岛心 Boss → 归零结局。

- 引擎 Godot 4.8（Forward+）：**玩家机甲「青鸾-07」已换成真机模型** `assets/models/player/humanoid_mecha_rigged.glb`（9.5 万面 / 24 材质，原始 2.5m；**已用 Blender 4.2 + `tools/rig_mecha.py` 绑定 16 根人形骨骼**，带 skin 导出，源文件 `humanoid_mecha.glb` 保留；按机甲身高 `PLAYER_HEIGHT=1.9m`（仅比 1.75m 正常人类略高一点）换算局部缩放 0.76、转 180° 对齐前方 -Z，右手挂程序化武器；模型缺失时自动退回灰盒胶囊）；怪物 / 道具仍用基础几何体 + 发光材质搭灰盒；5 个关卡的场景地形是**按地形切分的真实岛屿模型**（`assets/models/island/regions/`），配色遵循「污染 vs 净化」（青蓝净化区 / 暗红锈橙污染区 / 金色可拾取）。
- 大地图地形：整座岛屿模型按地形切成 5 个区域（码头 / 光伏 / 风电 / 储能 / 岛心），每关由 `LevelBase._build_island_terrain()` 自动加载本区那一片。**全岛统一缩放 0.28698**（= 0.09566 × 3.0，2026-12-25 比例修正整体放大 3 倍；同一座岛同一比例，建筑与 1.9m 的机甲比例一致：仓库调度大厅约 6.3m、储能主厂房约 8.9m、母巢约 17.8m，人站在仓库前约到 1/3 高）：整岛 549×398m，陆地世界尺寸码头 144×66m、光伏 189×90m、风电 216×87m、储能 207×195m、岛心 144×144m，场地 ±72m（144×144m），场地四周是海面；陆地中心对到场地中央，陆地面（`regions_meta.json` 的 `ground_y`）对齐到 y=0，与玩家平地碰撞面一致；各关出生点、怪物、装备、能源节点、区域门坐标都按陆地占据图实测摆放（不压建筑、不落海）。场地边界只保留碰撞（不画灰墙，避免横切岛屿）。工具：`tools/slice_island.py`（切区）+ `tools/island_meta.py`（算陆地包围盒 / 统一缩放 / ground_y）。原始 881MB 整岛模型不入库，只入库切好的 5 个区域 GLB，约 87MB。
- **地形碰撞体积**：地形模型本身只做视觉，碰撞由 `tools/island_collision.py` 从区域 GLB 栅格化生成 `assets/models/island/regions/colliders.json`，`LevelBase._build_island_collision()` 读它生成 `IslandCollision`（碰撞层 1）：**障碍盒**（建筑 / 平台 / 太阳能板 / 岩石 / 陡坡，0.5m 网格合并并四周外扩 0.25m，含检修平台柜体 / 风电风机塔筒等实体道具碰撞；码头 235 / 光伏 119 / 风电 85 / 储能 398 / 岛心 246 个）＋ **岸线围墙**（陆地边缘一圈 **1.0m 厚**、3m 高的隐形墙，按连续陆缘段合并生成：码头 612 / 光伏 597 / 风电 436 / 储能 528 / 岛心 828 段）。玩家 / 敌人都会被建筑挡住、不能穿墙；**能源节点（半径 0.75m 高 2.6m）、任务地标 `MissionSite`、信标 `Beacon`、装备 `Equipment`、Boss 泄能节点 `EnergyNode` 均补了实体碰撞体**，不能再穿过；碰撞层约定不变（1 世界 / 2 玩家 / 4 敌人 / 8 受击盒）。**防涉水（贴近现实）**：`colliders.json` 额外导出 1m **可行走陆地格 `walk`**，`LevelBase.is_walkable()` 供玩家 / 敌人移动兜底——机甲或怪物一旦落到非陆地格（高速冲刺 / 缝隙挤出），立即拉回最后一次安全落点、清零速度，并提示「前方是海面，机甲不能涉水通行」+ 水面涟漪音效；同时修复了 `shore_boxes()` 遇到内侧陆格直接丢弃整段岸线的漏洞（修复前码头 80 个岸线采样点有 74 个能穿出去，现五关 0 泄漏）。
- **场景细节**：程序化天空（天顶 = 区域主色、地平线 = 压暗的雾色）＋ 动态海面（`assets/shaders/water.gdshader`：程序化波浪法线、深浅渐变、波峰闪光，颜色按区域配色；`storage_core` 模型自带的平铺水面也换成同一材质）；地形开启投影（建筑 / 山体投下阴影）；泛光（发光道具 / 能量场 / 信标柔光）；区域门改成「两侧金属立柱 + 半透明能量场」（`gate_field.gdshader` 扫描光带：锁定橙红、开启收起并转青色，`add_gate` 的两侧墙按门位置对齐到场地边界）。
- **地图素材合规与地图细节（按故事背景校核）**：创意设计文档「二、故事背景」里青屿是 2048 年的国家级「零碳示范岛」——海上风电、潮汐发电、屋顶光伏与梯次储能组成微电网，「岛上几乎看不到烟囱与燃油车」，灾变后划为封锁区；玩家是驾驶检修机甲「青鸾-07」的能源修复工程师，**设定里没有任何军用飞行器**，4.2 场景美术清单也没有。用户提供的 3d66 整岛素材却夹带了一整套机场资产（喷气战斗机、四发螺旋桨运输机、直升机编队），切图时被一起烘焙进地形 GLB。按 `tools/island_assets.py` 的材质名单从 5 个 region GLB 剔除 **41 个 primitive / 638175 三角形（6 处物件簇）**，地形体积 **73.5 → 25.2 MB**；`tools/slice_island.py` 同步同一份名单，以后重切整岛不会把军机带回来。剔除后重算 `colliders.json` / `land_grid.json`，`LevelBase._build_map_details()` 读 `cleanup_report.json` 在军机原位补上**能源检修平台 / 储能柜**，再加出生点→首任务的**导向光带 + 地面箭头**、**岸线警示灯**（污染橙 / 净化青）、码头**运维艇**、光伏碎裂电弧、风电远景风机剪影，呼应 4.1 二元色彩叙事与 4.2「地图可读性」。全部是纯视觉节点、无碰撞体，不破坏 BFS 点位校核。
- 数据驱动：怪物、装备、区域全部读 `data/*.json`，改数值不用动代码。
- **系统精简**：等级 / 经验系统已取消（无升级、无经验条；怪物掉落的能量芯片改为恢复 15 能量）；角色属性只保留**生命 / 攻击**，**防御与速度**不再作为角色属性或装备词条；移动速度固定 5.0 m/s。
- 武器系统：4 把武器（标准检修工具 / 脉冲切割刃 / 高压电矛 / 净化重锤），`1`–`4` 选槽位、`Q` 快速切换；HUD 右侧「当前装备」面板实时显示武器 / 盔甲 / 靴子属性，底部武器栏高亮当前槽位。
- **武器手持建模**：4 把武器各有独立程序化模型并随切换即时替换——检修工具（短机身 + 凿头 + 状态灯）、脉冲切割刃（长刃 + 刃边发光 + 发射环）、高压电矛（长杆 + 矛头 + 三道线圈 + 后置电容）、净化重锤（长柄 + 方形锤头 + 贯穿能量核心）；发光件带呼吸脉动，线圈 / 发射环缓慢旋转。
- **武器差异反馈**：标准工具为常规火花；脉冲切割刃追加青色电流声与电弧环；高压电矛追加高音电流声与沿攻击方向的穿透电光；净化重锤追加沉闷叠层音与扩散冲击波。击退 / 镜头震动 / 受击形变按武器重量区分。
- **弹反**：在攻击挥击窗口内，落入前方判定范围的敌方弹幕会被弹反为友方弹道，自动追回射手（或最近敌人）并造成 1.5 倍伤害；武器攻击范围越大，可弹反的覆盖范围越远。
- 所有敌人（3 种普通怪 + Boss + 3 个泄能节点）头顶均有跟随相机朝向的血条，受伤即时缩短，死亡自动隐藏；**Boss 额外有 HUD 顶部大血条**（名称 / 阶段状态 / 生命数值，死亡或缺席自动隐藏）。
- **Boss 强化（2026-12-25）**：`NestBoss.gd` 新增两项主动进攻手段，护盾期也不再站桩挨打——① **任意召唤前几关的怪物**：召唤池 = 光伏阵列无人机 `drone` + 风电坡地浮游体 `wisp` + 储能站过载电容兽 `capacitor_beast`，洗牌袋抽取（一轮内三种各一只混编），每 8s 一波 3 只、场上召唤物上限 8，仅玩家进入 26m 才触发，召唤时有 `creature_roar` + 红圈特效 + Toast「母巢召来了增援：…」；② **激光束**：每 6.5s（暴露期 ×0.75 更快）先 1.1s 蓄能预警——锁定玩家当前方向画出闪烁红色射线 + 核心蓄能光球并 Toast「母巢蓄能激光！离开红色射线」，随后发射 1.5m 宽、22m 长的粗亮紫色光束（`gun_heavy` + `zap`），命中射线上的玩家（判定半宽 0.75m + 机甲半径 0.6m）造成 16 点 `electric` 伤害并有落点光爆；预警方向锁定不追踪，侧移 4m 即可躲避。参数全在 `data/enemies.json` 的 `nest_boss.behavior_params`（`summon_pool / summon_count / summon_max / summon_range / summon_interval / laser_interval / laser_warning / laser_duration / laser_range / laser_width / laser_damage`）；截图 `boss_laser_aim.png` / `boss_laser_fire.png` / `boss_summon.png`（`.workbuddy/screenshots/`）。
- **每关区域全局地图**：`M` / `Tab` 打开、`Esc` 关闭（打开时暂停）；`LevelMap.gd` 实时显示玩家朝向、任务目标、怪物、Boss、能源节点、装备、信标与区域门，右侧为任务进度、方位距离与整岛缩略图。
- **人物动作（骨骼 + 程序化双层）**：`scripts/player/MechaAnimator.gd` + `tests/ActionCapture.tscn` + `tools/rig_mecha.py`。模型已用 Blender 4.2 绑定 16 根人形骨骼（刚性权重，机械件不弯折），动画器按状态同时驱动两层：**骨骼层**——`run` 双腿反相摆动 + 屈膝、双臂反相摆，`dash` 后蹬，`attack` 右臂前挥 + 胸椎扭转，`hit` 张臂，`death` 松垂；**整体层**——待机呼吸、步频起伏 / 侧摆 / 前倾、冲刺俯冲 + 双推进器尾焰、受击后仰、死亡侧倒。只写 `visual.position.y / rotation.x / rotation.z`、`MechaModel.rotation.y`、`weapon_pivot.position` 与骨骼姿态，**不碰** PlayerController 负责的朝向、闪白缩放、挥击窗口与身高换算；六种姿态实机截图见 `.workbuddy/screenshots/action_*.png`。**动作细节特效**：挥击刀光弧 `SwingArc`（按武器配色 / 半径倍率，0.24s 放大淡出）、冲刺 4 条速度线 `DashLine1–4`、脚步尘土环 `DustPuff1–5`（池化复用）、待机重心微移 + 头部左右扫视。无骨骼时骨骼层自动跳过。
- **命中反馈分层（打击感）**：无人机 / 泄能节点 → 金属脆响 + 火花；污染浮游体 / 暴露母巢 → 湿润砍肉声 + 绿色溅射 + 明显挤压；过载电容兽 → 重击闷响 + 装甲金属音 + 橙色火花 + 冲击环。命中同时附带击退、受击形变与镜头震动，并随武器重量、暴击与伤害放大。
- **人物与道具比例（人类尺度，2026-12-25 比例修正）**：角色 / 敌人 / 道具全部保持 **1:1 米制**（`BODY_SCALE` / `MODEL_SCALE` = 1.0）：机甲（真机模型）高 **1.9m**（只比 1.75m 正常人类略高一点）、无人机 / 浮游体约 1.5m、电容兽约 1.9m、Boss 约 3.3m；信标 / 能源节点 / 终端 / 拾取物 / 区域门（6.0×4.4m）同尺度。碰撞模型同步：玩家胶囊 0.60×1.85（中心 0.925，半径按肩宽 1.21m 的一半，防穿模）、无人机碰撞 0.4×1.2 / 受击盒 0.85、攻击判定半径 1.45；交互半径 2.8–2.9m、净化脉冲 4.6m、冲刺 4.0m、相机 (0,6.4,8.8)（远景裁剪 360m）、敌人侦测 / 攻击 / 重砸 / 污染波范围保持人类尺度（见 `data/enemies.json`、`data/level_up.json`）。地图细节（导向光带 / 岸线警示灯 / 检修平台 / 运维艇 / 风机剪影 / 碎裂电弧）随全岛同比例放大 3 倍（`LevelBase.WORLD_K`），雾密度 0.004→0.0013、海面 260→900m、阴影距离 220m 同步适配大场地。
- **整岛任务地图 + 任务链（重新设计的任务）**：以用户提供的**整张岛屿模型**为真相源，新增 `data/missions.json` —— 每个点位同时记录整岛模型坐标（`island_pos`，同一张全岛图）与关卡局部米制坐标（`pos`），换算见 `tools/mission_map.py`；五区共 **20 步任务链 / 9 处任务地标**，按真实地貌重新分配：码头调度塔简报、光伏西块→中部→东块三处汇流箱、风电北坡/东端风机基座、储能站「盖娅」日志与储能舱列阵、岛心母巢外环锚点。**修复能源节点 / 平息污染母巢是主目标**；地标校准、清怪、回收装备为可选目标，按顺序提示并允许提前达成。关卡点位统一由 `LevelBase._apply_mission_layout()` 读数据生成。总览图与坐标表见 [`docs/全岛任务地图.md`](docs/全岛任务地图.md)。
- **音效与 BGM（全量版）**：`addons/qingyu_audio` 场景感知音频包（Kenney CC0）——7 个音效包 35 个逻辑音效 / 106 个变体 + 8 首 BGM，`AudioManager` 按真实度加权随机挑变体并避免连续重复；`AudioAutoWire` 自动接线按钮点击音；按区域切 explore / combat / boss，主区域净化后切回 explore，死亡切 gameover，结局切 contaminated；已接线事件：武器挥击（按武器变调）、命中材质（金属 / 软质 / 重击 / 护盾）、玩家受击、冲刺推进器、无人机电击、浮游体射击、电容兽蓄力低吼与重砸、Boss 污染波 / 召唤 / 护盾命中 / 破碎 / 重置、净化脉冲、拾取装备 / 能量芯片 / 重启节点、区域门、脚步循环。
- **主目标与 HUD**：本区主目标（按住 E 读条修复能源节点 / Boss 区平息污染母巢）完成即净化并开启区域门。左侧「任务目标」面板精简为：主目标进度、当前可选任务（带方位距离）、装备回收进度、威胁数量与近身干扰。受击打断（损失 15%、锁定 1 秒）、松手衰减 12%/秒；节点附近每只存活怪物使读条耗时 +20%（上限 +80%）；修复期间周期增援，完成后刷撤离波。
- 自动化测试 419 项全过：伤害公式（无防御）、固定属性（无等级 / 无防御与速度）、装备与武器加成、武器命名、武器切换、HUD 实时属性、区域解锁、掉落、关卡生成、人物碰撞、体型与碰撞模型（1.9m 机甲尺度：玩家胶囊 0.60×1.85 / 敌人碰撞与受击盒 / 交互半径 2.9m）、**地形碰撞**（障碍盒与岸线墙数量 / 玩家被建筑挡住且贴墙武器刃尖不戳墙 / 被岸线挡住不落海 / 开阔地畅通 / 瞬移到海面会被 `walk` 兜底拉回陆地并提示不能涉水 / 五关玩法点位不在障碍盒内且在场地边界内）、**场景细节**（动态海水着色器 / 程序化天空 / 模型水面材质替换 / 区域门能量场开启后收起）、**地图素材合规与地图细节**（军机剔除报告 / 原位检修平台 / 导向光带与箭头 / 岸线警示灯 / 装饰不参与碰撞）、**DRG 式修复流程**（读条 / 受击打断 / 近身干扰 / 增援 / 只修复通关 / 只清怪不通关）、**分层命中反馈**（无人机金属打铁 / 浮游体砍肉 / 电容兽重甲 / 武器差异反馈）、**武器手持建模**、**弹反弹幕**、**鼠标轨道相机与鼠标战斗**（yaw/pitch 钳制 / WASD 相对相机 / 左键攻击 / 右键锁敌与解除 / 相机防穿墙射线）、**骨骼驱动 + 动作细节特效（刀光 / 速度线 / 尘土 / 待机微动）**、**区域全局地图 / Boss 大血条 / 玩家六种动作姿态** 与任务目标面板、**Boss 强化**（召唤池覆盖前几关三类怪 / 一次召唤混编 3 种 / 上限 8 / 护盾期主动召唤 / 激光蓄能预警与发射光束 / 命中只结算一次 electric 伤害 / 侧移可躲 / 自动收起与音效）、**整岛任务地图**（5 区 / 20 步任务链 / 9 处地标、整岛↔局部坐标换算、点位在真实陆地栅格且不压建筑、与 regions.json 编成一致）、**任务链顺序推进**（越序交互无效、当前地标按 E 完成、HUD 可选任务提示）、重进已净化区不刷怪、Hitbox 命中、区域门解锁、芯片拾取、死亡重试、信标传送、Boss 三节点破盾、敌人头顶血条（含泄能节点）、结局。

**运行**

```bash
# 用编辑器打开（或 Godot 4.8 导入工程后按 F5）
godot --path .

# 无头自动化测试（419 项）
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
| 任务 / 地点 | `data/missions.json` · `MissionSystem.gd` · `MissionSite.gd` · `LevelBase._apply_mission_layout()` · `tools/mission_map.py` | 以整张岛屿地图为真相源分配任务地点（整岛坐标 + 局部坐标）、顺序可选任务链、HUD 当前可选任务与方位提示；点位经陆地栅格 BFS 可达性校核 |
| 地形 / 场景 | `LevelBase._build_island_terrain()` · `_build_island_collision()` · `_build_sea()` · `tools/island_collision.py` | 区域 GLB 地形 + 生成的障碍 / 岸线碰撞（`colliders.json`）；动态海水、程序化天空、地形投影、泛光；点位全部在陆地、场地边界内且可达 |
| 2.8 存档重试 | `scripts/systems/SaveSystem.gd` | 存档点写 `user://save.json`；死亡保留装备、仅重置当前区怪 |
| 2.9 UI / 剧情 | `HUD.gd` / `Dialog.gd` / `ResultPanel.gd` / `PauseMenu.gd` | HUD、属性面板高亮、当前装备面板（武器 / 盔甲 / 靴子属性实时刷新）、武器栏、伤害飘字、盖娅日志、结局与通关统计；**暂停菜单**（Esc 暂停场景树 + 释放鼠标 + 继续 / 退出；地图开着时 Esc 优先关地图） |
| 音效 / BGM | `addons/qingyu_audio/scripts/AudioManager.gd` · `AudioAutoWire.gd`（Autoload） | 场景感知全量音效包：35 逻辑音效 / 106 变体（按真实度加权挑变体）+ 8 首 BGM；区域 → explore / combat / boss，死亡 → gameover，结局 → contaminated；`AudioAutoWire` 自动接按钮点击音；其余事件在脚本里 `play_sfx_global` 接线（Kenney CC0） |
| 五、测试 | `tests/TestRunner.gd` · `tests/测试记录.md` · `tests/人工验收清单.md` | T1–T7 / B1–B5 已逐条回填并挂真实断言名，419 项全过（含任务链、整岛点位校核、地图细节、修复读条 / 近身干扰 / 增援、分层命中反馈、武器建模与反馈、弹反弹幕、鼠标轨道相机与鼠标战斗、Boss 强化、防穿模 / 防涉水、骨骼与动作细节、区域全局地图 / Boss 大血条 / 六种动作姿态、能量不足 / 冷却中按技能边界），记录见 `tests/测试记录.md`；真人验收项见人工验收清单 |

> 初版偏差：`Main.tscn` 作为常驻容器切换区域子场景（场景仍是独立 `.tscn`，`GameState` 仍为唯一真相源），替代技术文档 2.7 的 `change_scene_to_file`；输入映射已写入 `project.godot`，可用 `tools/setup_input_map.gd` 重新生成。

## 仓库导航

| 我想…… | 去哪里 |
| --- | --- |
| 看创意设计 / 技术实现方案 | [`docs/`](docs/) |
| 知道自己该干什么 | [`team/roles.yaml`](team/roles.yaml)（分工真相源） |
| 看文字版的协作规则 | [`docs/分工与协作规范.md`](docs/分工与协作规范.md) |
| 看整张岛的任务地点与任务链 | [`docs/全岛任务地图.md`](docs/全岛任务地图.md) |
| 改数值 | [`data/`](data/)（只由策划改，改完跑校验） |
| 提需求 / 报 Bug | [Issues](../../issues/new/choose) → 选对应角色表单 |
| 看哪个配置文件归谁管 | 下方[配置文件速查](#配置文件速查) |

## 分工总表

| 角色 | 代号 | 负责目录（可写） | 一句话职责 | 核心交付 |
| --- | --- | --- | --- | --- |
| 🎨 **美术** | `art` | `assets/models` `assets/textures` `assets/ui` `assets/vfx` | 把「污染 vs 净化」的二元色彩做成看得见、认得出的低模资产与特效 | 风格规范、青鸾-07、三怪 + Boss、五区场景块、UI 与粒子、资源清单 |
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
│   ├── 全岛任务地图.md               # 整岛总览图 + 五区任务链 / 地标坐标表
│   └── design/                      # 策划的机制规格与数值说明
├── team/
│   ├── roles.yaml                   # ★ 角色分工配置（唯一真相源）
│   └── roster.yaml                  # 成员名单（填 GitHub 用户名）
├── .github/                         # CODEOWNERS / labels / 五套角色 issue 表单 / PR 模板 / CI
├── data/                            # 策划的数值配置（程序只读）
│   ├── enemies.json                 # 三怪 + Boss
│   ├── equipment.json               # 3 件装备
│   ├── level_up.json                # 固定初始属性 / 战斗基础参数 / 任务参数（无等级系统）
│   ├── regions.json                 # 五区 + 两条支线的解锁与编成
│   └── missions.json                # 整岛任务地图：地标 / 点位（整岛+局部坐标）/ 五区任务链
├── scenes/
│   ├── Main.tscn                    # 主场景：区域容器 + 全局 UI
│   ├── player/Player.tscn           # 玩家「青鸾-07」
│   ├── enemies/                     # Drone / Wisp / CapacitorBeast / NestBoss
│   ├── levels/                      # Dock / SolarArray / WindSlope / StorageCore / NestBoss
│   ├── props/                       # Chip / Equipment / Beacon / RegionGate / PowerNode / MissionSite / MissionSite
│   └── ui/                          # HUD / Dialog / ResultPanel / BeaconMenu
├── addons/qingyu_audio/             # 全量音效包：AudioManager + AudioAutoWire + 7 包 35 音效（106 变体）+ 8 BGM
├── scripts/
│   ├── autoload/GameState.gd        # 全局状态单例（唯一真相源）
│   ├── player/                      # PlayerController（移动/战斗/朝向）+ MechaAnimator（骨骼 + 程序化动作）
│   ├── combat/                      # DamageCalculator / Hitbox / Hurtbox / SkillCooldown
│   ├── enemies/                     # EnemyBase / Drone / Wisp / CapacitorBeast / NestBoss / EnergyNode / Projectile
│   ├── systems/                     # Main / LevelBase / EquipmentSystem / DropSystem / SaveSystem / LevelSystem / MissionSystem / Interactable / FloatingText
│   │   └── levels/                  # 五个区域的布局脚本
│   ├── props/                       # Chip / Equipment / Beacon / RegionGate / PowerNode / MissionSite
│   └── ui/                          # HUD / Dialog / ResultPanel / BeaconMenu
├── assets/                          # models/player/humanoid_mecha_rigged.glb（带骨骼玩家模型，源 humanoid_mecha.glb）、models/island/regions（岛屿地形 + colliders.json / land_grid.json / cleanup_report.json）
│   ├── shaders/                     # water.gdshader（动态海面）/ gate_field.gdshader（区域门能量场）
│   └── 其余灰盒占位 + ui/default_font.tres
│   └── 资源清单.md                   # 资产来源、作者、许可证登记
├── tests/
│   ├── 测试记录.md                   # T1–T7 / B1–B5 验收回填 + 各轮执行记录
│   ├── 人工验收清单.md               # 真人过一遍的项目（演示录屏 / 手感 / 帧率 / 音效实听 / 提交目录）
│   ├── TestRunner.tscn / .gd        # 无头自动化测试（419 项）
│   ├── Capture.tscn / .gd           # 开发用截图脚本
│   └── ActionCapture.tscn / .gd     # 六种动作姿态截图（action_*.png）
└── tools/
	├── validate_config.py           # 校验 data/*.json 与分工配置
	├── rig_mecha.py                 # Blender 4.2 后台脚本：给玩家模型绑 16 根骨骼 + 刚性权重并导出带 skin GLB
	├── setup_input_map.gd           # 生成 project.godot 输入映射
	├── slice_island.py              # 整岛 GLB 按区域切分（生成 regions/*.glb，自动剔除军机素材）
	├── island_assets.py             # 与故事背景冲突的素材名单（切区 / 清理共用）
	├── island_cleanup.py            # 就地清理 region GLB 军机 + 生成 cleanup_report.json
	├── island_meta.py               # 算陆地包围盒 / 统一缩放 / ground_y
	├── island_collision.py          # 从区域 GLB 栅格化生成碰撞数据 colliders.json
	└── mission_map.py               # 整岛坐标换算 / 陆地栅格 / BFS 可达性 / 生成 missions.json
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
| `data/missions.json` | 策划 | 整岛任务地图：地标 / 点位 / 五区任务链 | 重新分配任务地点或改任务顺序时，跑 `tools/mission_map.py --check` |
| `tools/island_assets.py`、`tools/island_cleanup.py` | 主程 | 地图素材合规名单 / 军机剔除与清理报告 | 换岛模型或发现新串入素材时，更新名单后跑 `island_cleanup.py` |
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
godot --headless --path . res://tests/TestRunner.tscn   # 无头自动化测试（419 项）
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
| **M3 内容完整** | 第 5–6 周 | 三怪 + Boss 三节点破盾 + 五区连通 + 信标传送 + 存档重试 + 音效接入 |
| **M4 验收答辩** | 第 7 周 | T1–T7 全过 · 演示录屏 · AI 协作记录 · 资源清单 · 提交目录检查 |

## 文档

- [`docs/青屿归零_创意设计文档.docx`](docs/青屿归零_创意设计文档.docx) —— 故事背景、游戏流程、关卡路线、美术风格
- [`docs/青屿归零_技术实现文档.docx`](docs/青屿归零_技术实现文档.docx) —— 工程结构、核心系统、关键数值、测试与验收
- [`docs/分工与协作规范.md`](docs/分工与协作规范.md) —— 分支规范、交接协议、DoD、答辩分工
