# Blender 4.5.16 → Godot 4.7.2 `.glb` 资产管线规范

## 1. 固定工具链与导出约定
- **引擎**：Godot **4.7.2.stable**（`Mobile` / `Compatibility` 双渲染管线）
- **建模**：Blender **4.5.16 LTS**（`D:\6\大肥鱼\tools\blender\blender-4.5.16-windows-x64\blender.exe`）
- **比例与坐标**：
  - `1 unit = 1.0 m`
  - Godot 前向轴为 `-Z`，上轴为 `+Y`（Blender 导出勾选 `+Y Up`）
  - 角色与怪物枢轴原点位于**脚底中心 `(0, 0, 0)`**；标准地形行走顶面严格位于 **`y = 0.0`**
- **职责解耦**：
  - `.glb` 仅承载纯视觉网格、材质、骨骼 `Skeleton3D` 与 `AnimationPlayer` 动画（`idle` / `move` / `dash`）。
  - 碰撞体（`CollisionShape3D`）、玩法脚本、状态机与地面高对比度伤害预警环全部留在 Godot 场景/脚本中。

## 2. 一键导出与运行时加载
- **Blender 原生重烘焙**（宿主机执行）：
  ```bat
  tools\run_blender_export.cmd
  ```
- **Godot 原生 GLTF 管线构建**（无头 CI / 沙盒通用）：
  ```powershell
  Godot_v4.7.2-stable_win64_console.exe --headless --path . --script res://tools/build_glb_assets.gd
  ```
- **运行时双保险加载**：[model_loader.gd](../scripts/systems/model_loader.gd) 优先读取 `.godot` 导入缓存，仅当映射指向的导入文件存在时读取缓存。干净快照则自动通过 `GLTFDocument` 直接解析原始 `.glb` 文件。

Android 两套预设使用相同场景进行对照。Compatibility 预设附加 `android_compat` 特性标签，由 `project.godot` 在启动时选择 `gl_compatibility`。真机验收时可读取 `RenderingServer.get_current_rendering_method()` 记录实际后端。
