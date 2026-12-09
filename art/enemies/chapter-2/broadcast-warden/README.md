# 暗森中继官

第二章《广播与暗森航道》章末 Boss，使用 [定稿三视图](../../../references/chapter-2/chapter2-broadcast-warden-turnaround.png) 的正面、左侧和背面轮廓。选择这只作为第二章第一件精建资产，以确定银灰装甲、石墨框架和冰青信号灯在原有游戏机位中的表现。

| 项目 | 模型 |
| --- | --- |
| 资产 ID | `broadcast_warden`，导出名 `EN_Chapter2_BroadcastWarden` |
| 主结构 | 五瓣双层反射盘、背面的弧形加强筋、双撑中央馈源、转台及四个悬浮舱 |
| 建模比例 | 宽 4.308 m，高 3.663 m，深 3.626 m。最低点离地 0.113 m。绝对尺度是该版选用的初始尺度 |
| 网格 | 18,500 个三角面，10 个网格件，Godot 内 44 个材质表面 |
| 材质 | 银灰面板使用 ambientCG Metal 027（CC0）调整色阶，GLB 内嵌色彩、法线和粗糙度／金属度三张图 |
| 可动部件 | 反射盘枢轴 `ReflectorPivot`，中央馈源挂点及四个悬浮舱挂点。各悬浮舱保留独立原点 |

- [Blender 源文件](EN_Chapter2_BroadcastWarden.blend)和 [GLB](EN_Chapter2_BroadcastWarden.glb) 已通过 Blender 4.5.16 重开与回导。UV、网格面数、贴图和挂点均通过验证。
- [近景](review/hero.png)、[概念与模型三视图](review/model-reference-comparison.jpg)和 [主广播天线阵俯视](review/arena.png)来自 Godot 4.7.2 Compatibility 独立工程。俯视使用 54° 游戏机位，场景加载自 II-04 的 GLB。
- 左侧概念图原本存在盘沿标高差，建模时统一成一套实体曲面。反射盘背后的加强筋分布、悬浮舱底部和枢轴厚度按机械结构补定，未采用额外参考。
- 交付姿态为静态中立姿态。广播扇面、十字波、阶段切换、碰撞及 Android 真机表现留到接入后验证。

反射盘两侧外缘和机身肩部采用石墨色，以增强主广播天线阵台面上的轮廓对比。
