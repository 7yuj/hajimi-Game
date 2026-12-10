# 第三章敌人模型

《银河纪元深空》的 6 只普通敌人、3 只精英与终章 Boss。每只交付可编辑的 Blender 工程、内嵌材质的 GLB，并保留独立活动件、旋转支点和效果挂点。造型依据为[第三章定稿三视图](../../references/chapter-3)。

| 类型 | 敌人 | 资产 | 三角面 | 材质表面 | 网格件 |
| --- | --- | --- | ---: | ---: | ---: |
| 普通 | 断轨突进机 | [Blender](rail-cleaver/EN_Chapter3_RailCleaver.blend) · [GLB](rail-cleaver/EN_Chapter3_RailCleaver.glb) | 6,044 | 13 | 3 |
| 普通 | 掠界截击机 | [Blender](edge-interceptor/EN_Chapter3_EdgeInterceptor.blend) · [GLB](edge-interceptor/EN_Chapter3_EdgeInterceptor.glb) | 1,684 | 20 | 3 |
| 普通 | 信标巡哨机 | [Blender](beacon-sentry/EN_Chapter3_BeaconSentry.blend) · [GLB](beacon-sentry/EN_Chapter3_BeaconSentry.glb) | 3,704 | 27 | 5 |
| 普通 | 裂隙投射车 | [Blender](fracture-mortar/EN_Chapter3_FractureMortar.blend) · [GLB](fracture-mortar/EN_Chapter3_FractureMortar.glb) | 5,772 | 27 | 6 |
| 普通 | 消光护卫机 | [Blender](null-bulwark/EN_Chapter3_NullBulwark.blend) · [GLB](null-bulwark/EN_Chapter3_NullBulwark.glb) | 3,056 | 24 | 4 |
| 普通 | 残骸清理机 | [Blender](debris-weaver/EN_Chapter3_DebrisWeaver.blend) · [GLB](debris-weaver/EN_Chapter3_DebrisWeaver.glb) | 5,340 | 47 | 13 |
| 精英 | 相位调谐卫 | [Blender](phase-tuning-guard/EN_Chapter3_PhaseTuningGuard.blend) · [GLB](phase-tuning-guard/EN_Chapter3_PhaseTuningGuard.glb) | 2,676 | 13 | 2 |
| 精英 | 死线观测者 | [Blender](deadline-observer/EN_Chapter3_DeadlineObserver.blend) · [GLB](deadline-observer/EN_Chapter3_DeadlineObserver.glb) | 2,716 | 16 | 3 |
| 精英 | 折壁执法机 | [Blender](foldwall-enforcer/EN_Chapter3_FoldwallEnforcer.blend) · [GLB](foldwall-enforcer/EN_Chapter3_FoldwallEnforcer.glb) | 5,032 | 49 | 11 |
| Boss | 死线裁定者 | [Blender](deadline-sentinel/EN_Chapter3_DeadlineSentinel.blend) · [GLB](deadline-sentinel/EN_Chapter3_DeadlineSentinel.glb) | 5,524 | 50 | 10 |

## 审阅

- [普通怪近景](review/ordinary-gallery.jpg)和[正、左、背面对照](review/ordinary-orthographic.jpg)
- [精英与 Boss 近景](review/elite-and-boss-gallery.jpg)和[正、左、背面对照](review/elite-and-boss-orthographic.jpg)
- [同距 54° 游戏机位](review/game-camera.jpg)和[背向机位](review/game-camera-rear.jpg)
- [两只精英的 54° 亮色调整对照](review/readability-comparison.png)
- [死线裁定者与主角在 III-04 降维奇点平台的静态预览](deadline-sentinel/review/arena.png)
- [模型清单与 Blender 回导数据](review/asset-manifest.json) · [剪影测量](review/silhouette-measurements.json)

## 尺寸与材料

Blender 以米为单位，Z 轴向上，-Y 朝前。GLB 在 Godot 中为 Y 轴向上、+Z 朝前。航行单位和 Boss 保留离地间隙。正视与左视图提供宽高和深高比例。绝对尺寸、俯视截面、遮挡处的关节和底面结构按游戏镜头及现有敌人尺度推定。为提高俯视辨识度，略放大相位调谐卫底舱和折壁执法机的肩甲与纵深。

使用 ambientCG 的 Metal027（CC0）调色制作 512 × 512 消光陶瓷贴图。GLB 内嵌 sRGB 底色、OpenGL 切线法线和非色彩 ORM，冷白与灰紫灯使用独立的 PBR 自发光材质。10 个 GLB 共 6.61 MiB，按内容校验仅 3 张唯一贴图。

## 核验

10 份 Blender 源文件由 Blender 4.5.16 重开，并在空白场景中回导对应 GLB。面数、尺寸、离地高度、挂点位置、UV 及内嵌贴图通过检查。刚体网格检查了非流形边和退化三角形。10 个 GLB 均在 Godot 4.7.2 Compatibility 中载入并渲染。

剪影分数按三张概念图分别与等高模型投影求交并比，参考掩膜以灰底颜色分离，边缘阴影和浅色装甲会影响近似结果。死线裁定者正、左、背分别为 0.827、0.841、0.831。相位调谐卫的双叉开口、死线观测者的悬臂厚度和折壁执法机侧面的腿甲仍与概念图有差异，详见对照。三只精英的正向俯视投影均大于最大普通怪。

死线观测者收薄悬臂内侧和后立柱，顶面增加米白装甲及加宽的紫色灯带。折壁执法机在两片肩甲朝后的端面加米白护板。同距 54° 透明背景遮罩剔除边缘后，死线观测者的截图平均亮度正向从 77.4 升至 94.6，背向从 65.5 升至 79.2。折壁执法机的背向截图平均亮度从 62.5 升至 68.7。亮度按图像 RGB 加权计算，范围为 0 至 255。

本批交付为带挂点和活动件支点的刚体中立姿态。战斗动作、碰撞、生成绑定与 Android 多怪同屏帧率留到接入后实测。
