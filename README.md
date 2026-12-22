# 青屿·归零

**碳中和孤岛修复计划** · 近未来 · 智慧能源 · 生态修复 3D 动作 RPG

`Godot 4.8` · `GDScript` · `Forward+` · 单关 10–15 分钟 · 智慧能源专业综合项目训练（项目一：游戏设计与开发）

---

2048 年，国家级「零碳示范岛」青屿在一场风暴潮后储能热失控。能源管理系统「盖娅（GAIA）」被污染传感器误导，把「最大化输出功率」当成唯一目标，指令机组超阈值运行，污染沿微电网蔓延全岛。你是「归蓝者」，驾驶机甲「青鸾-07」登陆青屿——不是去消灭什么，而是把这座失衡的岛修回来。

> 核心立意：真正的碳中和不是装机容量越大越好，而是 **效率、安全与生态** 三者的动态平衡。

---

## 仓库导航

| 我想…… | 去哪里 |
| --- | --- |
| 看创意设计 / 技术实现方案 | [`docs/`](docs/) |
| 知道自己该干什么 | [`team/roles.yaml`](team/roles.yaml)（分工真相源） |
| 看文字版的协作规则 | [`docs/分工与协作规范.md`](docs/分工与协作规范.md) |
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
├── docs/
│   ├── 青屿归零_创意设计文档.docx     # 创意设计（故事 / 流程 / 美术）
│   ├── 青屿归零_技术实现文档.docx     # 技术实现（结构 / 系统 / 数值 / 测试）
│   ├── 分工与协作规范.md             # 分工原则、分支规范、交接协议、答辩分工
│   ├── AI协作记录.md                # 课程要求：AI 工具 / 提示词 / 验证方式
│   └── design/                      # 策划的机制规格与数值说明
├── team/
│   ├── roles.yaml                   # ★ 角色分工配置（唯一真相源）
│   └── roster.yaml                  # 成员名单（填 GitHub 用户名）
├── .github/
│   ├── CODEOWNERS                   # 路径 → 评审人（PR 自动 @ 对应角色）
│   ├── labels.yml                   # 标签目录（role: / type: / status: / priority:）
│   ├── PULL_REQUEST_TEMPLATE.md     # PR 自检清单
│   ├── ISSUE_TEMPLATE/              # 五个角色各一套 issue 表单 + config.yml
│   └── workflows/validate.yml       # 配置校验 CI
├── data/                            # 策划的数值配置（程序只读）
│   ├── enemies.json                 # 三怪 + Boss
│   ├── equipment.json               # 3 件装备
│   ├── level_up.json                # 升级曲线 / 每级增量 / 初始属性 / 战斗基础参数
│   └── regions.json                 # 五区 + 两条支线的解锁与编成
├── scenes/                          # player / enemies / levels / props / ui
├── scripts/                         # autoload / player / combat / enemies / systems / ui
├── assets/                          # models / textures / audio / ui / vfx
│   └── 资源清单.md                   # 资产来源、作者、许可证登记
├── tests/
│   └── 测试记录.md                   # T1–T7 + 边界用例执行记录
└── tools/
    └── validate_config.py           # 校验 data/*.json 与分工配置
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
python tools/validate_config.py        # 校验数值表与分工配置（只用标准库）
```

1. 读一遍 `docs/` 里的两份文档，再打开 [`team/roles.yaml`](team/roles.yaml) 找到自己的角色。
2. 按角色的交付物（`deliverables`）认领任务，用对应角色模板提 issue。
3. 从 `main` 切分支开发，PR 合并前不直接推 `main`。

> 引擎：Godot 4.8（Windows）。工程文件 `project.godot` 由主程在 M1 创建；在此之前 `scenes/`、`scripts/` 为空目录占位。

## 里程碑

| 里程碑 | 时间 | 出口标准 |
| --- | --- | --- |
| **M0 立项** | 第 1 周 | 仓库就绪 · 两份文档入库 · 分工确认 · roster 填完 |
| **M1 骨架可运行** | 第 2 周 | `project.godot` 就绪 · 玩家能在码头移动 · 相机跟随 |
| **M2 战斗闭环** | 第 3–4 周 | 击败怪①掉芯片 → 升级 → 穿绝缘护甲后同一只怪伤害下降 |
| **M3 内容完整** | 第 5–6 周 | 三怪 + Boss 三节点破盾 + 五区连通 + 信标传送 + 存档重试 + 音效接入 |
| **M4 验收答辩** | 第 7 周 | T1–T7 全过 · 演示录屏 · AI 协作记录 · 资源清单 · 提交目录检查 |

## 文档

- [`docs/青屿归零_创意设计文档.docx`](docs/青屿归零_创意设计文档.docx) —— 故事背景、游戏流程、关卡路线、美术风格
- [`docs/青屿归零_技术实现文档.docx`](docs/青屿归零_技术实现文档.docx) —— 工程结构、核心系统、关键数值、测试与验收
- [`docs/分工与协作规范.md`](docs/分工与协作规范.md) —— 分支规范、交接协议、DoD、答辩分工
