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

`-Full` 一次运行核心、白盒和内容三套测试。

```powershell
pwsh -File tests/run_headless.ps1 -Godot 'C:/path/to/Godot_v4.7.2-stable_win64_console.exe' -Full
```

- 8 个流派、24 张金卡（8 张通用、每流派 2 张专属）与 32 个武器里程碑数值预设在 `scripts/resources/mvp/run_content.tres`。`CombatDefs.build_combat_modifiers()` 返回独立的运行时 `weapon_def` 和 `weapon_effects`。`weapon_def.mode_parameters` 是模式基础数值，`weapon_effects` 是当前金卡与流派里程碑加成。射速、弹容和聚怪半径已经计入运行时 `weapon_def`，调用方直接读取这个结果即可。弹道表现依 `fire_mode` 接入。
- `encounter_catalog.gd` 存储 19 个战斗房间的波次。三个 Boss 分别对应掩体守卫、暗森中继官和死线裁定者。竞技场按当前章、星球 ID 查表。`boss_attack_telegraphed(pattern, direction, seconds)` 提供已锁定方向和预警时长。
- 星图生成时分别写入环境机关和敌人词缀。新敌人词缀随星图保存，应用于精英和 Boss。旧存档没有敌人词缀字段时可继续游玩。
- `tech_tree.gd` 包含 8 条分支各 20 个节点的明确数值和原购买价格。`tech_rewards.gd` 包含各章节点权重，品质倍率由星图 Resource 提供。
