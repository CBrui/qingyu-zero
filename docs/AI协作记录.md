# AI 协作记录

> 归属：打杂（misc）维护格式与汇总；**每次用 AI 产出内容（代码 / 数值 / 文案 / 美术 / 音效）的人自己登记一行。**
>
> 课程要求：注明所用 AI 工具及版本、关键提示词、代码修改记录，并逐模块说明如何验证 AI 生成内容。

## 记录表

| 日期 | 使用人 / 角色 | AI 工具及版本 | 任务 | 关键提示词（摘要） | 产出 / 修改的文件 | 验证方式 | 讲解人 |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 2026-12-25 | 主程 + 策划 + 美术 + 打杂 | WorkBuddy（AI 助手） | 四个新关卡场景做成 4 关，删除旧整岛地图：重写关卡构建（GLB 实例化 + trimesh 碰撞 + 旋转风机 + 动态海面）、重排四关点位与任务链、生成可行走格与地图底图 | 「这几个场景做成4个关卡,把原有地图丢掉」 | `assets/models/levels/level_s1_dock.glb` … `level_s4_core.glb`、`tools/level_map.py`、`assets/models/levels/level_grid.json`、`data/missions.json`、`data/regions.json`、`scripts/systems/LevelBase.gd`、`Main.gd`、`GameState.gd`、`scripts/systems/levels/*.gd`、`scripts/ui/LevelMap.gd`、`HUD.gd`、`tests/TestRunner.gd`、`tests/Capture.gd`、`assets/ui/maps/*.png`、`docs/关卡地图.md`、`README.md` 等 | `tools/level_map.py --check` PASS 39 点；无头测试 **407 项全过**；`Capture.tscn` 拍四关实机画面核对；`validate_config.py` 通过 | 待认领（B2） |
| 2026-12-25 | 主程 + 程序 | WorkBuddy（AI 助手） | 失焦自动暂停：窗口失焦 / 最小化自动打开暂停菜单，地图 / 对话 / 结算时不抢 | 「加一个失焦暂停游戏」 | `scripts/ui/PauseMenu.gd`（`_notification` 监听 FOCUS_OUT、`auto_pause_on_focus_out`、`_auto_pause_on_focus_out()`）、`tests/TestRunner.gd`（3 项失焦断言）、`tests/测试记录.md` 第 18 轮、`README.md` | 无头测试 **419 项全过**；断言覆盖失焦自动打开暂停、Esc 恢复、地图开着时不抢 | 待认领（B2） |
| 2026-12-25 | 主程 + 程序 | WorkBuddy（AI 助手） | 暂停菜单（Esc 暂停场景树 + 释放鼠标 + 继续 / 退出），修复 Main 的 process_mode 导致暂停不生效 | 「做个暂停菜单,不然鼠标出不来」 | `scripts/ui/PauseMenu.gd`、`scenes/ui/PauseMenu.tscn`、`scripts/systems/Main.gd`（挂 pause_menu、`process_mode` 改 `PAUSABLE`）、`tests/TestRunner.gd`（6 项暂停断言）、`tests/ActionCapture.gd`（`action_pause`）、`tests/测试记录.md` 第 15 轮、`README.md`、`tests/人工验收清单.md` | 无头测试 **393 项全过**；`ActionCapture.tscn` 拍 `action_pause.png` 核对面板与遮罩；断言覆盖 Esc 开关、暂停时释放鼠标、暂停期间玩家不移动、恢复后重新捕获 | 待认领（B2） |
| 2026-12-25 | 主程 + 程序 | WorkBuddy（AI 助手） | 相机射线防穿墙 + 鼠标左键攻击 + 鼠标右键锁敌（头顶圆环标记） | 「做防穿墙,鼠标左键攻击,右键锁敌」 | `scripts/player/PlayerController.gd`（`_ray_cam_dist`、`_update_camera` 防穿墙、`_unhandled_input` 左键攻击 / 右键锁敌、`_toggle_lock` / `_set_lock` / `_clear_lock` / `_make_lock_marker`、`_start_attack` 优先面向锁定目标）、`tests/TestRunner.gd`（`_test_mouse_combat()` 9 项）、`tests/ActionCapture.gd`（`action_lock`）、`tests/测试记录.md` 第 13 轮、`README.md` | 无头测试 **384 项全过**；`ActionCapture.tscn` 拍 `action_lock.png` 核对红色圆环标记与锁定 Toast；断言覆盖左键触发 / 冷却不重复 / 右键锁定与解除 / 死亡自动解除 / 锁定时面向 / 射线命中拉近与恢复 | 待认领（B2） |
| 2026-12-25 | 主程 + 程序 | WorkBuddy（AI 助手） | 视角改为鼠标操控的轨道相机，WASD 相对相机、人物朝向跟随视角 | 「现在把视角改成可以转动，用鼠标操控，人物视角跟随视角转动」 | `scripts/player/PlayerController.gd`（`cam_yaw/cam_pitch/cam_dist`、`_unhandled_input`、`_sync_mouse_mode`、`_update_camera` 球坐标、输入段相对相机、待机朝向跟随）、`tests/TestRunner.gd`（`_test_camera()` 12 项）、`tests/ActionCapture.gd`（`action_view_rotated`）、`tests/测试记录.md` 第 12 轮、`README.md` | 无头测试 **375 项全过**；`ActionCapture.tscn` 拍 `action_view_rotated.png` 核对相机绕到侧后方且人物背对视角；断言覆盖 yaw / pitch 钳制 / 绕球距离 / WASD 相对相机 / 人物跟随 / UI 阻塞释放鼠标 | 待认领（B2） |
| 2026-12-25 | 主程 + 美术 | WorkBuddy（AI 助手） | 给人物动作加细节特效：挥击刀光弧、冲刺速度线、脚步尘土、待机重心微动与头部扫视 | 「加细节」 | `scripts/player/MechaAnimator.gd`（`_build_swing_arc` / `_build_dash_lines` / `_build_dust_pool` / `play_swing_arc` / `_spawn_dust`）、`scripts/player/PlayerController.gd`（`_start_attack` 调 `play_swing_arc`）、`tests/ActionCapture.gd`、`tests/TestRunner.gd`（8 项细节断言）、`tests/测试记录.md` 第 11 轮、`README.md` | 无头测试 **363 项全过**；`ActionCapture.tscn` 重拍六姿态，截图核对刀光弧 / 双尾焰 + 4 条速度线 / 脚下尘土环；首版尘土与速度线太弱，调亮外移后复核 | 待认领（B2） |
| 2026-12-25 | 主程 + 美术 | WorkBuddy（AI 助手） | 给玩家模型绑 16 根人形骨骼（Blender 后台脚本自动绑定 + 刚性权重），动作升级为骨骼驱动 | 「这个 glb 的模型不能绑定骨骼添加动作吗」 | `tools/rig_mecha.py`、`assets/models/player/humanoid_mecha_rigged.glb`、`scripts/player/MechaAnimator.gd`（`_apply_skeleton` / `_tgt`）、`scripts/player/PlayerController.gd`（模型路径）、`tests/TestRunner.gd`（5 项骨骼断言）、`tests/测试记录.md` 第 7 轮、`README.md` | 解析 GLB 顶点分布定关节（髋 0.80 / 肩 1.95 / 手臂 x 绝对值 > 0.5）；Blender 4.2.3 `--background` 跑 `rig_mecha.py` 导出带 skin GLB（36/36 primitive 带 JOINTS_0 / WEIGHTS_0，6 贴图内嵌）；无头测试 **313 项全过**；`ActionCapture.tscn` 六姿态截图核对 run 双腿分开、attack 右臂前挥 | 待认领（B2） |
| 2026-12-25 | 主程 + 美术 + 打杂 | WorkBuddy（AI 助手） | 给玩家机甲做程序化动作（六态状态机 + 双推进器尾焰 + 动作截图脚本 + 21 项断言） | 「现在把人物动作做出来」 | `scripts/player/MechaAnimator.gd`、`PlayerController.gd`（`MechaAnimatorScript` preload 接入）、`tests/ActionCapture.gd` / `.tscn`、`tests/TestRunner.gd`（`_test_animator()`）、`README.md`、`tests/测试记录.md` 第 4 轮、`docs/AI协作记录.md`；截图 `.workbuddy/screenshots/action_*.png` | 解析 GLB 确认 36 个扁平 mesh / 无骨骼 / 无动画且 mesh 横跨全身，据此选刚性变换方案；无头自动化测试 **288 项全过**（新增 21 项动作断言）；`validate_config.py` 11 项通过；窗口 `ActionCapture.tscn` 实机拍六种姿态，逐一核对俯视视角下可辨识（死亡改侧倒、尾焰改双支） | 待认领（B2） |
| 2026-12-25 | 打杂 + 主程 | WorkBuddy（AI 助手） | M4 验收证据回填：补 T7 / B1 / B2 自动化断言，回填 T1–T7 / B1–B5 验收表，出人工验收清单 | 「接下来怎么推进」→「补齐证据链」 | `tests/TestRunner.gd`（`_on_toast` / 边界测试段 9 项）、`tests/测试记录.md`（第 3 轮）、`tests/人工验收清单.md`、`docs/AI协作记录.md`、`README.md` | 无头自动化测试 **267 项全过**（0 失败，新增 9 项边界断言实跑）；`validate_config.py` 11 项通过；验收表每条结果挂 `TestRunner.gd` 真实断言名，可 grep 复核 | 待认领（B2） |
| 2026-12-24 | 主程 + 美术 + 打杂 | WorkBuddy（AI 助手） | 核对故事背景里的飞行器设定、剔除地形中串入的军机素材并重做地图细节 | 「看看故事背景为什么有飞机和战斗机，再改改地图细节」 | `tools/island_assets.py`、`tools/island_cleanup.py`、`tools/slice_island.py`、5 个 region GLB、`assets/models/island/regions/cleanup_report.json`、`colliders.json`、`land_grid.json`、`scripts/systems/LevelBase.gd`（`_build_map_details()` 等）、`tests/TestRunner.gd`、`docs/全岛任务地图.md`、`README.md` 等 | 读两份 docx 的「二、故事背景」「四、美术风格」确认设定不含军用飞行器；用 XZ 俯视投影逐个 primitive 核对飞机轮廓（战斗机 / 运输机 / 直升机）；无头测试 **258 项全过**；`island_cleanup.py --check` 无残留；`mission_map.py --rebuild-grid --check` 点位校核通过；`validate_config.py` 11 项通过；窗口截图核对码头 / 岛心军机消失、检修平台与导向光带生效 | 待认领（B2） |
| 2026-12-24 | 主程 + 策划 + 打杂 | WorkBuddy（AI 助手） | 按整张岛屿地图重排任务地点、重新设计顺序任务链，人物缩回 1.75m 人类身高比例 | 「重新根据地图分配任务地点，并重新设计任务，人物要再小一点，要符合人类身高比例」「不一定要已经划好的地图可以用我之前发的整个地图」 | `data/missions.json`、`tools/mission_map.py`、`assets/models/island/regions/land_grid.json`、`scripts/systems/MissionSystem.gd`、`scripts/props/MissionSite.gd`、`LevelBase.gd`、五个关卡脚本、`HUD.gd`、`GameState.gd`、`tests/TestRunner.gd`、`docs/全岛任务地图.md` 等 | 无头自动化测试 **247 项全过**（含整岛坐标换算 / 任务链顺序 / 点位 BFS 可达性）；`tools/mission_map.py --check` 点位校核通过；`validate_config.py` 11 项通过；窗口截图核对 1.75m 人物比例与动态任务清单 | 待认领（B2） |
| 2026-12-24 | 主程 | WorkBuddy（AI 助手） | 生成初版可玩原型（五区 + 三怪 + Boss 破盾 + UI + 测试） | 「按技术文档 1–5 章实现 Godot 4.8 初版：GameState 单例、数据驱动 data/*.json、三怪 AI、Boss 三节点破盾、死亡重试、T1–T7 测试」 | `scripts/`、`scenes/`、`project.godot`、`tests/TestRunner.gd` 等 | 无头自动化测试 219 项全过；Vulkan 实机截图核对五区画面与中文字体 | 待认领（B2） |

> 「讲解人」待组员认领（`tests/人工验收清单.md` B2）：每行指定一人，答辩时能独立讲清该模块的「输入—处理—输出」。

## 验证方式参考

- **数值**：手算 3 组输入，对照程序输出是否一致。
- **代码**：Godot 4.8 实机跑对应验收用例（T1–T7），或写单测脚本。
- **文档 / 文案**：对照创意设计文档，确认设定与术语一致（如「青鸾-07」「盖娅」「归蓝者」）。
- **美术 / 音效**：对照风格规范（`assets/ui/style_guide.md`）与 `assets/资源清单.md`。

## 逐模块验证说明（AI 生成内容）

> 课程要求：逐模块说明如何验证 AI 生成内容。下表把「输入—处理—输出」写清，答辩讲解人按模块认领（对应记录表的「讲解人」列）。

| 模块 | 输入 | 处理 | 输出 | 验证方式 | 建议讲解角色 |
| --- | --- | --- | --- | --- | --- |
| 数值配置 `data/*.json` + `GameState` | 文档推导 / 为 T3、T4 验收反推的数值，`_meta` 里写明期望 | Autoload 单例统一加载，`reset_new_game()` 重置 | 全局唯一真相源：等级、装备、武器、区域状态 | `python tools/validate_config.py`（11 项）；`_test_damage` / `_test_growth` / `_test_equipment` 断言；T3 10→3、T4 20→2→20 期望值对照 | 策划 + 主程 |
| 战斗 `DamageCalculator.gd` / `Hitbox.gd` | 攻击、倍率、防御、抗性、两个随机值 | `max(1, 攻击×倍率−防御)`，暴击 / 命中判定纯函数 | 伤害字典 | 手算 3 组数值对照；`T3 无甲/穿甲`、`T4 护盾减伤` 纯函数断言 + 实机集成双验证 | 主程 |
| 玩家动作 `scripts/player/MechaAnimator.gd` + `tools/rig_mecha.py` | `humanoid_mecha_rigged.glb`（16 根骨骼 / 刚性权重）、玩家速度 / `dash_timer` / `swing_timer` / `invincible_timer` / `_dead` | 六态状态机（idle / run / dash / attack / hit / death）：骨骼层写 16 根骨骼姿态（run 双腿反相摆动 + 屈膝、attack 右臂前挥 + 胸椎扭转、dash 后蹬、hit 张臂、death 松垂），整体层写 `visual.position.y / rotation.x / rotation.z`、`MechaModel.rotation.y`、`weapon_pivot.position.z`，冲刺点亮双尾焰 | 每帧骨骼姿态 + 整体变换 + `current_state()` | `_test_animator()` 26 项断言（含 5 项骨骼：16 骨 / idle 近 rest / run 双腿偏离且反相 / attack 右臂偏离）；窗口 `ActionCapture.tscn` 六张截图核对；断言不改 `MechaModel.scale` / `visual.scale` | 主程 + 美术 |
| 玩家 `PlayerController.gd` | 输入映射、`data/level_up.json` 战斗参数、`SkillCooldown` | WASD 相机相对移动、冲刺、普攻、净化脉冲、交互 | 位移、伤害、能量消耗、Toast 提示 | `_tap_key` 模拟真实按键；`B1/B2` 边界 9 项断言；`净化脉冲范围按人类尺度（4.6m）`；人工清单 A2 | 主程 |
| 敌人 AI / Boss `scripts/enemies/` | `data/enemies.json` 范围数值、玩家位置 | 巡逻追击 / 投射物 / 红圈预警蓄力；Boss SHIELDED→EXPOSED→PHASE_RESET→DEFEATED | 伤害、掉落、护盾状态 | `关卡生成` 编成断言；`Boss 初始为过载护盾 + 3 个泄能节点`、`血量跌破 66% → 重新展开护盾`、`T4 破盾后：20 伤害正常生效` | 主程 + 策划 |
| 任务链 `MissionSystem.gd` / `MissionSite.gd` | `data/missions.json`（四关点位 [x, y, z] + 任务链）、按 E 交互 | 顺序链推进，计数型条件可提前 satisfied、轮到自动结算 | 区域净化 / 区域门开启 | `_test_missions()`（4 关 18 步 / 8 地标 / 39 点位：y 与地形一致、可行走格、不压建筑、±30m、编成一致、越序无效、全部完成才净化）；`tools/level_map.py --check` | 策划 |
| 地形与碰撞 `tools/island_collision.py` | 5 个 region GLB 的 XZ 投影 | 0.5m 网格合并轴对齐矩形（四周外扩 0.25m）+ 岸线段 | `colliders.json` → `IslandCollision`（层 1） | 碰撞体数量断言（码头 235/612、光伏 119/597、风电 85/436、储能 398/528、岛心 246/828，含 1.0m 岸线墙与道具碰撞）；`玩家撞建筑停在 x≈17.65 且刃尖不戳墙`、`被岸线挡在 z≈26.5 不落海`、`瞬移到海面会被 walk 可行走格拉回陆地并提示不能涉水`、`_points_clear()` | 主程 + 美术 |
| 四关地图 `tools/level_map.py` / `LevelBase._build_level_model()` | 四个关卡 GLB（`assets/models/levels/level_s*.glb`，96×96m 小岛：Terrain / DistantRim / SeaSurface / Rotor_* / Static_*） | 解析 GLB：地形高度栅格、建筑三角形投影成 1m 障碍格、地形高度 −0.15…3.5m 且非障碍取最大连通块为可行走格；运行时实例化 GLB，Terrain + 建筑 `create_trimesh_collision()`，SeaSurface 换动态海水并下移，Rotor_* 绕轴旋转，Static_cloud 隐藏 | `level_grid.json`（walk / blocked）、`assets/ui/maps/<rid>.png` + `overview_<rid>.png`、四关 3D 场景与碰撞 | `python tools/level_map.py --check`（39 点：可达 / 不压建筑 / y 与地形一致 / ±30m）；测试断言 trimesh 碰撞 10·15·11·6、射线命中 `Col_Static_*`、Rotor 旋转、`walk` 兜底；`Capture.tscn` 四关截图 | 主程 + 策划 |
| 音效 `addons/qingyu_audio/` | 114 个 Kenney CC0 WAV、`scene_audio.json` 真实度权重 | `AudioManager` 按真实度加权选变体、`AudioAutoWire` 自动接线 | 35 逻辑音效 / 8 BGM 场景感知播放 | `AudioManager.sfx_played` 计数断言；`点击按钮只响一次 ui_click`；`冲刺结束后推进器音已淡出释放`；人工清单 A4 实听 | 打杂 |
| 测试与验收 `tests/` | `TestRunner.tscn` 无头运行 | 258 → 267 项断言，覆盖 T1–T7 / B1–B5 | `RESULT: ALL PASS` + 第 3 轮换收表 + 人工清单 | `godot --headless --path . res://tests/TestRunner.tscn`；验收表每条挂真实断言名可 grep 复核 | 打杂 |
| 分工配置 `team/roles.yaml` | 五角色交付物与 `done_when` | `validate_config.py` 校验结构，同步 CODEOWNERS / 分工规范 | CI 同名 workflow 通过 | `python tools/validate_config.py`（11 项）；`.github/workflows/validate.yml` | 主程 |

## 底线

- 不把密钥、账号、他人隐私贴进提示词。
- AI 生成的代码，组员能独立讲清「输入—处理—输出」才算通过。
