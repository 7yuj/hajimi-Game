# 底层验收

从仓库根目录运行，参数指向本机 Godot 4.7.2 的 console 可执行文件。

```powershell
pwsh -File tests/run_headless.ps1 -Godot 'C:/path/to/Godot_v4.7.2-stable_win64_console.exe'
```

第 2 步白盒战斗/机关/解谜/双端触控无头验收：

```powershell
& 'C:/path/to/Godot_v4.7.2-stable_win64_console.exe' --headless --path . res://tests/whitebox_headless.tscn
```

测试存档使用独立临时目录。恢复用例会启动并强制终止专用 Godot 子进程，覆盖写入提交前和结算提交后两个时间点。

场景可用 `GameManager` 的 `start_choices`、`begin_run`、`can_enter_node`、`clear_node`、任务与金卡方法推进，再读取 `get_run_state()` 的快照。Boss 前可用 `unfinished_quests()` 供界面提示。星图过渡先读取 `next_chapter_choices()`，最终以 `finish_run(won)` 结算。节点方法返回 Godot `Error`，仅在持久化成功后更新当前快照。

`SaveManager.buy_tech_node()` 返回新购节点及分别触发的流派、角色里程碑。测试用伤害、词缀倍率、点数和价格是原型参数。精英、Boss 和红图的跳阶开关默认关闭，同一次清关最多 +2 阶。存档由当前游戏进程中的 SaveManager 单实例负责。

## 第 3 步内容回归

`-Full` 一次运行 Core、Whitebox、Content、SkillPresentation、SkillRuntime、SkillFlow、V3MetaUi、V3DualUnlock 八套测试。

```powershell
pwsh -File tests/run_headless.ps1 -Godot 'C:/path/to/Godot_v4.7.2-stable_win64_console.exe' -Full
```

- 8 个流派、24 张金卡（8 张通用、每流派 2 张专属）的定义保留在 `scripts/resources/mvp/run_content.tres`。普攻与 32 个武器里程碑见 data/balance/weapons.json，技能与跃升见 data/balance/weapon_skills.json。内容套件验证八个模型的骨骼挂点、材质、装填、满树加成和配置异常。`CombatDefs.build_combat_modifiers()` 返回独立的运行时 `weapon_def` 和 `weapon_effects`。`weapon_def.mode_parameters` 是模式基础数值，`weapon_effects` 是当前金卡与流派里程碑加成。射速、弹容和聚怪半径已经计入运行时 `weapon_def`，调用方直接读取这个结果即可。弹道表现依 `fire_mode` 接入。
- `data/balance/encounters.json` 存储 19 个战斗房间的基础波次与增援规则。三个 Boss 分别对应掩体守卫、暗森中继官和死线裁定者。竞技场按当前章、星球 ID 查表。`boss_attack_telegraphed(pattern, direction, seconds)` 提供已锁定方向和预警时长。
- 星图生成时分别写入环境机关和敌人词缀。新敌人词缀随星图保存，应用于精英和 Boss。旧存档没有敌人词缀字段时可继续游玩。
- V3 的 160 节点与价格、通关点数、威胁曲线、角色和敌人表见 [数值方案](../docs/V3_BALANCE.md)。核心套件覆盖升档、11 条路线、旧存档与崩溃恢复，内容套件覆盖满威胁红图实战实例。

## V3 技能回归（2026-12-16）

全新工作区先用同版本 Godot 执行 --headless --path . --import，保证 UI 纹理和 GLB 已导入。随后运行上述 -Full。新增 SkillPresentation、SkillRuntime、SkillFlow 三套场景。最后一套在临时存档里加速清关，用真实 Boss、选卡、跃升按钮回调、读档及白图结算验证流程。它不代表人工通关时长。要在本地看画面，可以单独运行 res://tests/skill_flow_headless.tscn，图形模式会保存两次选择和觉醒截图。导出前还需从打包的 PCK 跑 SkillRuntime，并检查八张表和八个导入资源。

## V3 双槽、永久解锁及 Compatibility 压测

- `v3_dual_unlock_headless.tscn` 走正式整备和结算入口，覆盖首通暂缓/恢复、旧档迁移、六项任务去重、金卡并集和专属隔离、双槽输入/弹药/能量/续局、第二章命中资格、离场护航、觉醒刷新/持续倍率，并核验三项几何首测参数。
- `v3_meta_ui_headless.tscn` 保留独立四套 UI 契约测试。
- Compatibility 压测必须在有图形输出的桌面运行，使用独立临时档；默认高画质、1280×720、120 FPS 上限。四对覆盖八武器、Lv.20–26 红图词缀。进场准备计时单列，战斗从解除加载屏障开始；大于 50 ms 的可操作战斗帧使测试失败。第二次终极人为充满用于压测，并不用于推断实际回能速度或通关时长。
- PCK 校验列举 `res://scenes/` 和 `res://tests/`，逐个实例化场景，并从包内读八张 L4 表和八个武器 GLB。工作区需已导入资源，有 `Windows Desktop` 导出预设。

```powershell
$godot = 'C:/path/to/Godot_v4.7.2-stable_win64_console.exe'
& $godot --path . --rendering-method gl_compatibility --resolution 1280x720 --max-fps 120 res://tests/v3_compat_profile.tscn
& $godot --headless --path . --export-pack 'Windows Desktop' 'D:/path/to/hajimi-v3.pck'
& $godot --headless --main-pack 'D:/path/to/hajimi-v3.pck' --script res://tests/v3_pck_check.gd
& $godot --headless --main-pack 'D:/path/to/hajimi-v3.pck' res://tests/skill_runtime_headless.tscn
```

执行压测或 PCK 测试时宜为进程设置独立的 `APPDATA`，避免测试程序的启动加载接触真实存档。
