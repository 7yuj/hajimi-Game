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
