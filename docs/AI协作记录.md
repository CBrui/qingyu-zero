# AI 协作记录

> 归属：打杂（misc）维护格式与汇总；**每次用 AI 产出内容（代码 / 数值 / 文案 / 美术 / 音效）的人自己登记一行。**
>
> 课程要求：注明所用 AI 工具及版本、关键提示词、代码修改记录，并逐模块说明如何验证 AI 生成内容。

## 记录表

| 日期 | 使用人 / 角色 | AI 工具及版本 | 任务 | 关键提示词（摘要） | 产出 / 修改的文件 | 验证方式 | 讲解人 |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 2026-12-24 | 主程 + 美术 + 打杂 | WorkBuddy（AI 助手） | 核对故事背景里的飞行器设定、剔除地形中串入的军机素材并重做地图细节 | 「看看故事背景为什么有飞机和战斗机，再改改地图细节」 | `tools/island_assets.py`、`tools/island_cleanup.py`、`tools/slice_island.py`、5 个 region GLB、`assets/models/island/regions/cleanup_report.json`、`colliders.json`、`land_grid.json`、`scripts/systems/LevelBase.gd`（`_build_map_details()` 等）、`tests/TestRunner.gd`、`docs/全岛任务地图.md`、`README.md` 等 | 读两份 docx 的「二、故事背景」「四、美术风格」确认设定不含军用飞行器；用 XZ 俯视投影逐个 primitive 核对飞机轮廓（战斗机 / 运输机 / 直升机）；无头测试 **258 项全过**；`island_cleanup.py --check` 无残留；`mission_map.py --rebuild-grid --check` 点位校核通过；`validate_config.py` 11 项通过；窗口截图核对码头 / 岛心军机消失、检修平台与导向光带生效 | 待填 |
| 2026-12-24 | 主程 + 策划 + 打杂 | WorkBuddy（AI 助手） | 按整张岛屿地图重排任务地点、重新设计顺序任务链，人物缩回 1.75m 人类身高比例 | 「重新根据地图分配任务地点，并重新设计任务，人物要再小一点，要符合人类身高比例」「不一定要已经划好的地图可以用我之前发的整个地图」 | `data/missions.json`、`tools/mission_map.py`、`assets/models/island/regions/land_grid.json`、`scripts/systems/MissionSystem.gd`、`scripts/props/MissionSite.gd`、`LevelBase.gd`、五个关卡脚本、`HUD.gd`、`GameState.gd`、`tests/TestRunner.gd`、`docs/全岛任务地图.md` 等 | 无头自动化测试 **247 项全过**（含整岛坐标换算 / 任务链顺序 / 点位 BFS 可达性）；`tools/mission_map.py --check` 点位校核通过；`validate_config.py` 11 项通过；窗口截图核对 1.75m 人物比例与动态任务清单 | 待填 |
| 2026-12-24 | 主程 | WorkBuddy（AI 助手） | 生成初版可玩原型（五区 + 三怪 + Boss 破盾 + UI + 测试） | 「按技术文档 1–5 章实现 Godot 4.8 初版：GameState 单例、数据驱动 data/*.json、三怪 AI、Boss 三节点破盾、死亡重试、T1–T7 测试」 | `scripts/`、`scenes/`、`project.godot`、`tests/TestRunner.gd` 等 | 无头自动化测试 219 项全过；Vulkan 实机截图核对五区画面与中文字体 | 待填 |
| 示例 | 待填 / 程序 | 待填 | 生成伤害计算初稿 | 「按 max(1, 攻击×倍率−防御) 写 GDScript，含暴击与命中判定」 | `scripts/combat/DamageCalculator.gd` | 手算 3 组数值对照 + 实机跑 T4 | 待填 |

## 验证方式参考

- **数值**：手算 3 组输入，对照程序输出是否一致。
- **代码**：Godot 4.8 实机跑对应验收用例（T1–T7），或写单测脚本。
- **文档 / 文案**：对照创意设计文档，确认设定与术语一致（如「青鸾-07」「盖娅」「归蓝者」）。
- **美术 / 音效**：对照风格规范（`assets/ui/style_guide.md`）与 `assets/资源清单.md`。

## 底线

- 不把密钥、账号、他人隐私贴进提示词。
- AI 生成的代码，组员能独立讲清「输入—处理—输出」才算通过。
