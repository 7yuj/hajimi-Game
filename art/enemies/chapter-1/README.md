# 第一章敌人模型

6 个普通敌人、3 个精英和 1 个章末 Boss。每个模型各有一个可编辑的 Blender 源文件和一个贴图已内嵌的 Godot 导入用 GLB。表内文件名统一带 `EN_Chapter1_` 前缀，按相同名称查找两种扩展名即可。

| 类型 | 敌人 | 文件名后缀 | 三角面 | 材质表面数 |
| --- | --- | --- | ---: | ---: |
| 普通 | 切割爬机 | `Cutter` | 6,648 | 29 |
| 普通 | 履带炮兵 | `Artillery` | 11,572 | 26 |
| 普通 | 人形装卸机 | `Loader` | 6,496 | 23 |
| 普通 | 蝶翼巡检机 | `Inspection` | 4,092 | 18 |
| 普通 | 单轮截击机 | `Interceptor` | 5,128 | 11 |
| 普通 | 塔式警戒机 | `Sentry` | 8,292 | 24 |
| 精英 | 重盾精英 | `Shield` | 15,044 | 76 |
| 精英 | 磁吊精英 | `MagneticLifter` | 7,608 | 26 |
| 精英 | 高脚剪切精英 | `Shear` | 11,680 | 69 |
| Boss | 掩体守卫 | `ShelterGuardian` | 20,916 | 50 |

## 预览

- [普通敌人近景](review/ordinary-models.jpg)
- [精英与 Boss 近景](review/elites-and-boss.jpg)
- [俯视机位对照](review/game-camera.jpg)
- [参考图与三向轮廓](review/orthographic-review.jpg)
- [重盾和高脚变形](review/transformation-preview.gif)
- [俯视微调前后对照](review/game-camera-comparison.png)和[变形起、中、终三帧](review/transformation-check.png)

## 文件与接入

当前目录用于保管待接入的模型资产。Godot 的自动扫描由目录中的 .gdignore 暂时排除。

- Blender 按米建模，Z 向上，-Y 朝前。GLB 导入 Godot 后 Y 向上，+Z 朝前。巡检机和磁吊底部保留悬浮高度。
- 材质沿用共享库的 ambientCG Metal 027（CC0），石墨钢和橙色掉漆层各用 768 px 色彩、法线与粗糙度／金属度贴图。每个 GLB 有 6 张内嵌贴图，合计约 18.7 MiB。
- 两只变形精英各导出 1.10 秒的 `transform` 动画。高脚剪切在变形末段向外前方展开双钳，机身顶面带双琥珀灯。重盾两片盾板的顶沿各有一条同色识别灯。其余八只交付静态初始姿态和可分别操控的硬表面部件，炮口、镜头和磁盘等关键出点提供 Socket。
- 建模依据在 [角色与怪物参考目录](../../references/chapter-1)。翼面倾角、铰链厚度、背部管路及 Boss 履带式轮组为建模时补定。对照图可检查各方向差异，原参考图的观察角度有一定出入。
- Blender 4.5.16 已复开全部源文件，并将十个 GLB 逐个导回空场景核对面数、UV 和贴图。Godot 4.7.2 已在独立工程导入十个模型并播放两段变形，在 Compatibility 渲染下完成近景与等比例俯视检查。
- 战斗关里的出场、碰撞、半血变形规则和攻击动效仍待接入。Android 上的多怪同屏性能未测，尤其应实测两只精英的材质表面开销。表中材质表面数来自导入网格，实际 Draw Call 随渲染通道和场景设置变化。
