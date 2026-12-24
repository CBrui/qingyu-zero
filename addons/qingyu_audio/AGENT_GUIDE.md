# 青屿归零 音效包 · Agent 接入指南

> 这份文件是写给 **AI Agent（WorkBuddy / Claude Code / Cursor 等）** 看的。
> 目标是：**不改伙伴工程的任何场景或脚本文件**，只靠「合并插件 + 启用自动接线」就让音效进场景。

## 1. 已经自动完成的事（无需 Agent 干预）

合并脚本 / 启用插件后，`project.godot` 里会多出两个 Autoload：

```
[autoload]
AudioManager="*res://addons/qingyu_audio/scripts/AudioManager.gd"
AudioAutoWire="*res://addons/qingyu_audio/scripts/AudioAutoWire.gd"
```

`AudioAutoWire` 会自动做：

| 能力 | 触发方式 | 依赖的配置 |
| --- | --- | --- |
| 场景音效包 + BGM 自动切换 | 监听 `SceneTree.scene_changed`，用场景节点名按关键词匹配 | `data/scene_audio.json` 的 `scenes[].match` |
| 按钮点击音 `ui_click` | 扫描所有 `BaseButton`，连 `pressed` | `auto_wire.json` 的 `auto_ui_click` |
| 脚步循环 | 找玩家 `CharacterBody2D/3D`，按 `velocity` 长度自动开关 | `auto_wire.json` 的 `footstep` |
| 枪声 / 连发 / 重炮 / 挥刀 / 刀命中 | 节点名关键词 + `fired`/`shot`/`body_entered`/`area_entered`/`finished` | `auto_wire.json` 的 `rules[]` |
| 命中金属 / 命中怪物 / 玩家受击 / 拾取 / Boss 护盾 / 技能 / 推进器 / 嘶吼 / 电弧 | 同上 | `auto_wire.json` 的 `rules[]` |
| 连发枪自动连播 | 规则里 `burst_count` + `burst_interval` | `auto_wire.json` |

**Agent 的默认动作应该是：只跑合并 + 自检，然后向用户报告匹配结果。** 只有当自检或试听暴露问题时才动手改配置。

## 2. Agent 标准流程

**路线 A：免 Python（推荐给没有 Python 的环境）**

```bash
# 1) 把 zip 解压到伙伴工程根目录（解压后出现 addons/qingyu_audio/）
unzip -q 青屿归零_音效包_直接接入.zip -d "<伙伴工程目录>"

# 2) 导入资源（必须，否则没声音）
Godot --headless --path "<伙伴工程目录>" --editor --quit

# 3) 启用插件：往 project.godot 追加（或让伙伴在 项目设置 → 插件 里勾选）
#    [editor_plugins]
#    enabled=PackedStringArray("res://addons/qingyu_audio/plugin.cfg")
Godot --headless --path "<伙伴工程目录>" --editor --quit
#    第二次打开编辑器时 plugin.gd 会自动注册 Autoload + 按需启用总线

# 4) 自检（应为 104 项全通过）
Godot --headless --path "<伙伴工程目录>" --script res://addons/qingyu_audio/tools/selfcheck.gd

# 5) 让 Agent 看清楚伙伴工程里哪些节点会被自动接上
Godot --headless --path "<伙伴工程目录>" --script res://addons/qingyu_audio/tools/wire_report.gd
```

**路线 B：单文件脚本（需 Python 3，可全自动备份/校验/改名）**

```bash
python3 青屿归零_音效包_一键合并.py "<伙伴工程目录>" --agent
Godot --headless --path "<伙伴工程目录>" --editor --quit
Godot --headless --path "<伙伴工程目录>" --script res://addons/qingyu_audio/tools/selfcheck.gd
Godot --headless --path "<伙伴工程目录>" --script res://addons/qingyu_audio/tools/wire_report.gd
```

`--agent` 是非交互模式：不弹窗、不提问、不等回车，结尾输出 JSON，退出码 0 = 成功。

**名字冲突时**：工程已有同名 `AudioManager` / `AudioAutoWire` 时，插件与脚本都会自动改用
`QingyuAudio` / `QingyuAutoWire`；两个脚本之间按**脚本路径**互相识别，改名后照常自动接线，
Agent 不需要改任何代码。伙伴自定义的音频总线布局不会被覆盖（缺 SFX/Music 时自动回退 Master）。

## 3. 匹配不上时怎么改（只改 JSON，不改代码）

| 现象 | 改哪里 |
| --- | --- |
| 伙伴场景名匹配不到正确场景类型 | `data/scene_audio.json` → `scenes.<id>.match` 追加伙伴的场景名关键词 |
| 按钮没点击音 | 确认 `auto_wire.json` 的 `auto_ui_click` 为 `true` |
| 脚步不响 / 乱响 | `auto_wire.json` → `footstep.velocity_threshold` 调高或调低；`body_groups` / `body_name_contains` 补伙伴的玩家节点名；`sfx_key` 可换成 `footstep_loop_metal` 等 |
| 枪声 / 刀声没响 | `auto_wire.json` → 对应 `rules[].name_contains` 补伙伴的节点名关键词（如 `Muzzle`、`SlashHitbox`） |
| 连发太密 / 太稀 | 对应规则的 `burst_count`、`burst_interval` |
| 想让某个音效在任何场景都能放 | 对应 rule 的 `global` 设为 `true` |
| 想让某类音更常响或更少响 | 改 `scene_audio.json` → `adaptive.realism_power`（越大越偏向高真实度变体） |

## 4. 规则里覆盖不到的逻辑（才需要 Agent 手动加一行）

自动接线只认「节点名 + 信号」。以下情况需要 Agent 在伙伴脚本里补一行调用：

- 音效由**代码计算**触发（射速计时器、弹药判断、连击数、动画关键帧回调）；
- 节点名完全无语义（例如全都叫 `Area2D`、`Node3D`）;
- 同一个信号要区分多种音效。

补的代码只有一行，放在对应位置即可：

```gdscript
AudioManager.play_sfx("gun_shot")                 # 单发枪（自适应挑变体）
AudioManager.play_burst("gun_burst", 4, 0.085)     # 连发突突：4 发，间隔 0.085 秒
AudioManager.play_sfx("blade_swing")               # 挥刀
AudioManager.play_sfx("blade_hit")                 # 刀刃命中
AudioManager.play_sfx_global("ui_click")           # 不受场景包限制
AudioAutoWire.trigger("pickup_chip")               # 带防抖 + 场景包回退
```

## 5. 可用音效（35 个逻辑音效 / 106 个变体）

**攻击包 `attack`**

| 逻辑名 | 用途 | 变体 |
| --- | --- | --- |
| `gun_shot` | 脉冲枪单发 | 5 |
| `gun_burst` | 连发突突（配 `play_burst`） | 5 |
| `gun_heavy` | 重型激光炮 / 蓄力大招 | 5 |
| `gun_energy` | 电子激光变体 | 5 |
| `blade_swing` | 挥刀破风 | 3 |
| `blade_hit` | 刀刃命中金属 | 2 |

**移动包 `movement`**：`footstep_concrete` / `footstep_grass` / `footstep_metal` / `footstep_boot` / `footstep_wood`（各 3–5 变体），循环类 `footstep_loop_metal` / `_concrete` / `_grass` / `_wood` / `_heavy` / `footstep_run`。

**命中包 `impact`**：`hit_heavy`（5）、`hit_medium`（5）、`hit_metal`（5）、`hit_soft`（3）、`hit_helmet`（2）。

**Boss 包 `boss`**：`boss_shield_hit`（5）、`boss_lowfreq`（2）、`boss_rumble`（3）。

**技能包 `skill`**：`skill_purge`（5）、`thruster`（3）、`powerup`（2）、`phase_jump`（1）。

**怪物包 `creature`**：`slime_spit`（2）、`zap`（3）、`creature_roar`（3）。

**界面包 `ui`**：`ui_click`（2）、`ui_back`（1）、`pickup_chip`（3）。

**BGM（8 首）**：`explore`、`boss`、`combat`、`space`、`chase`、`stealth`、`contaminated`、`gameover`，全部自动循环、1 秒交叉淡入。

完整编号与真实度见 `data/library_index.json`。

## 6. 自适应选音（优先更真实的音效）

每个逻辑音效有多个变体，每个变体带 `realism`（0~1）评分，由「来源包先验（实录拟音 > 合成电子音）+ 频谱平坦度 + 峰值因数」算出。播放时按 `realism ^ realism_power` 加权随机，并给刚播过的变体降权：

- 偏向真实录音（例如挥刀首选 Foley 实录的 A21，而不是合成 whoosh）；
- 又不会永远只响同一个文件（连按会轮换变体）。

## 7. 不要做的事

- 不要重命名或移动 `addons/qingyu_audio/` 里的文件（路径按脚本自身位置推导，移动会失效）；
- 不要给伙伴工程已有的 `AudioManager` 覆盖改名 —— 脚本会改注册为 `QingyuAudio`，此时调用写 `QingyuAudio.play_sfx(...)`；
- 不要覆盖伙伴自定义的 `audio/buses/default_bus_layout`；
- 不要改 `data/scene_audio.json` 的 `sfx[].variants` 以外的结构去「修音效」——换音频只替换同名 WAV。

## 8. 许可

音频素材来自 Kenney CC0，免费商用、免署名，见 `LICENSE_Kenney_CC0.txt`。
