# 第二章敌人模型

《广播与暗森航道》的 6 只普通敌人、3 只精英和 1 只章末 Boss。每只有一份可编辑 Blender 工程和一份内嵌材质贴图的 GLB。模型依据是 [第二章定稿三视图](../../references/chapter-2)。

| 类型 | 敌人 | 资产 | 三角面 | 材质表面 | 网格件 |
| --- | --- | --- | ---: | ---: | ---: |
| 普通 | 阵列突进机 | [Blender](array-rusher/EN_Chapter2_ArrayRusher.blend) · [GLB](array-rusher/EN_Chapter2_ArrayRusher.glb) | 8,340 | 65 | 19 |
| 普通 | 矢量截击机 | [Blender](vector-interceptor/EN_Chapter2_VectorInterceptor.blend) · [GLB](vector-interceptor/EN_Chapter2_VectorInterceptor.glb) | 2,788 | 15 | 4 |
| 普通 | 相位投射机 | [Blender](phase-projector/EN_Chapter2_PhaseProjector.blend) · [GLB](phase-projector/EN_Chapter2_PhaseProjector.glb) | 5,324 | 39 | 10 |
| 普通 | 谱线巡哨机 | [Blender](spectral-lookout/EN_Chapter2_SpectralLookout.blend) · [GLB](spectral-lookout/EN_Chapter2_SpectralLookout.glb) | 3,024 | 31 | 9 |
| 普通 | 航迹采样梭 | [Blender](wake-sampler/EN_Chapter2_WakeSampler.blend) · [GLB](wake-sampler/EN_Chapter2_WakeSampler.glb) | 2,020 | 9 | 3 |
| 普通 | 隔舱护阵机 | [Blender](bulkhead-screen/EN_Chapter2_BulkheadScreen.blend) · [GLB](bulkhead-screen/EN_Chapter2_BulkheadScreen.glb) | 5,456 | 27 | 6 |
| 精英 | 双环振荡守卫 | [Blender](dual-ring-warden/EN_Chapter2_DualRingWarden.blend) · [GLB](dual-ring-warden/EN_Chapter2_DualRingWarden.glb) | 11,252 | 59 | 17 |
| 精英 | 折臂中继猎手 | [Blender](fold-boom-hunter/EN_Chapter2_FoldBoomHunter.blend) · [GLB](fold-boom-hunter/EN_Chapter2_FoldBoomHunter.glb) | 6,696 | 55 | 15 |
| 精英 | 相位棱镜卫 | [Blender](prism-veil-guard/EN_Chapter2_PrismVeilGuard.blend) · [GLB](prism-veil-guard/EN_Chapter2_PrismVeilGuard.glb) | 1,940 | 12 | 3 |
| Boss | 暗森中继官 | [Blender](broadcast-warden/EN_Chapter2_BroadcastWarden.blend) · [GLB](broadcast-warden/EN_Chapter2_BroadcastWarden.glb) | 18,500 | 44 | 10 |

## 预览

- [六只普通敌人近景](review/ordinary-gallery.jpg)
- [精英与章末 Boss 近景](review/elite-and-boss-gallery.jpg)
- [十只模型同距 54° 游戏机位](review/game-camera.jpg)
- [三只敌人俯视微调对照](review/readability-comparison.png)
- [普通敌人的概念与模型正、侧、背对照](review/ordinary-orthographic.jpg)和[精英、Boss 对照](review/elite-orthographic.jpg)
- [暗森中继官放入主广播天线阵的预览](broadcast-warden/review/arena.png)

## 导出与接入

- Blender 以米为单位，Z 向上、-Y 朝前。Godot 导入后 Y 向上、+Z 朝前。截击机、采样梭、棱镜卫与暗森中继官保留悬浮间隙。
- 十份 Blender 工程均已重新打开，十个 GLB 逐个回导并检查 UV、三角面数、边界和内嵌贴图。Godot 4.7.2 Compatibility 独立工程全部加载通过，材质表面数取自加载结果。
- 银灰金属使用 ambientCG Metal 027（CC0）调整色阶。每份 GLB 自带三张贴图。可动部件和挂点保持独立，导出为静态中立姿态。
- 截击机的椭圆涵道内采用圆形转子与固定导流片。棱镜卫增加了明确的离地间隙。其余不确定的内侧结构、转轴厚度和底盘深度依据三视图与可动部件关系推定。
- 本目录使用 .gdignore 保管待接入的模型。正式战斗的动作、出场与碰撞，以及 Android 多怪同屏表现留待接入后验证。

## 俯视微调

相位棱镜卫的模型整体放大 20%。阵列突进机的背甲增加石墨色识别带。暗森中继官保留原有舱底高度，反射盘外缘和两侧装甲加入石墨色块。
