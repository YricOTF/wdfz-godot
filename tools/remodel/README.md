# 人形重建工具

把旧版（`wd-fz/wd-fz.github.io@0bf508a`）`model/figure.js` 的人形重新生成成一整张连续的曲面。旧版用六十多个椭球、圆台和倒角块拼一个人；逐块生成网格时接缝生硬。这里用同一批基本体（位置、半径都不改）做有向距离场的平滑并集，再取等值面。

```bash
pip install numpy scikit-image fast-simplification playwright
python3 tools/remodel/capture_primitives.py --old <旧仓库检出目录>   # 生成 primitives/figure_*.json（已入库，一般不用重跑）
python3 tools/remodel/remodel.py                                    # 写 assets/campus/figures/*.glb 与 patrol/patrol_figure.glb
python3 tools/remodel/dress.py                                      # 写 assets/campus/figures/dressed/*.glb（死亡演出用的穿衣人形）
godot --headless --path . --import
```

- `capture.js`／`capture_primitives.py`：在旧版页面里调用它自己的 `figGeo()`，只旁听 `Kit` 的基本体调用（`rod`、`blob`、`bevel`、`cyl`、`box`）并记下参数；旧版代码不改。为了走到基本体这条路，调用期间跳过模型包里的 `fig_*`。
- `remodel.py`：
  - 距离场：圆台按「圆头锥」、椭球、倒角块、圆柱各自的距离函数；平滑并集的融合半径按基本体的粗细取——四肢和手指（圆台）几乎不融，躯干、关节这些团块融得开，胸、腰、下摆连成一体。
  - 平滑并集在重叠处会鼓出最多 k／4，团块先收回这么多（不超过自身最小半径的四分之一），膝盖不会比大腿粗。
  - **无脸**：头上的眉骨、鼻子、耳朵三样小椭球不参加（用户选择「圆润无脸人形」）；头骨、头发的体积、下巴保留。
  - 3 毫米体素 marching cubes → 减到约 1 万三角面 → 法线取距离场梯度 → 顶点色烘一层凹处的暗（腋下、指缝、下巴底）。
  - 巡察者：老师体型 ×1.12、近黑色，外套和帽子沿用原模型里的第二个网格。
- 输出时会打印新旧包围盒（身高、肩宽、前后厚度）对照。Godot 导入器为网格生成 LOD，各画质档用已有的 LOD 阈值。

运行时不依赖这些 Python 包；只有重新生成模型的人需要。

平面窗户剪影单独保留 `assets/campus/figures/window_shadow.glb`：它是 `59ea7bb` 的原 `person.glb`，用于保持投影轮廓与原参考样本一致。重建脚本不会覆盖该文件；普通与怪异立体人物仍使用六种新网格。第一人称手经用户确认保留现有模型，不属于本工具输出。

## 穿衣人形（`dress.py`）

死亡演出与档案布景的近景人物用的「穿衣」版本：身体仍是上面同一批基本体的平滑并集，衣服是叠在外面的距离场——每件衣服取它覆盖的那几块身体基本体，向外加一层布料厚度，再在衣服结束的地方切开。切口（下摆、袖口、立领离开脖子的一圈、拉链）就是让衣服读起来像衣服的东西，所以保持干净。

- person、sit：校服运动服——立领拉链外套、袖子外侧一道条纹、长裤（站姿裤子外侧也有条纹）、球鞋。
- teacher：敞开成 V 字的外套、里面的衬衫和领带、长裤、皮鞋。
- roam：盖过膝盖的长外套（从胯部垂下的裙摆罩住两腿）、翻起的高领、长裤、鞋。

每件衣服是 GLB 里单独的网格，名字是 `dressed_<kind>_<衣物>`（skin、jacket、trim、zip、trousers、shoes、shirt），游戏按衣物分别给材质（`DeathShots._fig_cloth`）。各衣物之间的分界沿距离场的交界线把三角形切开（不是整块三角形归类），所以边缘不呈锯齿。2 毫米体素、每种约 2 万三角面；无脸的头作为 skin 保留（死亡演出在脖子上换成 `HorrorKit` 的头）。身高、站位与原人形相同（`tests/suites/remodel.gd` 的 `test_dressed` 对照包围盒）。

这组死亡演出衣物供死亡镜头使用。开场的主角、老师和同班同学由 `student_cast.py` 生成。老师使用独立骨架模型，同班同学共用两种烘焙坐姿。

## 四名可选学生

`student_model.py` 按 16–17 岁的人体比例生成林澈、乔禾、沈墨和许棠，先把皮肤、眼睛、头发与校服贴合到各自的身体，再将四人绑定到游戏里的动作骨架。校服图案和领口在 `student_uniforms.py`，社团配件在 `student_gear.py`。每个 GLB 自带贴图，许棠的百褶裙使用 36 根独立的裙片控制骨。[美术来源与许可](../../third_party/makehuman/README.md)

`student_rig.py` 读取每个人的锁骨、肩、肘、腕、髋、膝和踝关节点。整个人体使用同一长度单位，摆回自然站姿时保留各自的骨段长度，并以实际鞋底对齐地面。坐下时按本人的大腿和小腿长度计算骨盆下降距离。校服的拼色、相机带和挎包带都贴合各自的衣片。[同机位体型对照](../../pictures/合作角色/四人体型前后对照.webp)

在仓库根目录运行以下命令。Python 生成步骤需要 NumPy 和 Pillow，头像拍摄使用 Godot 的有窗口渲染。首次生成会把校验过的原始资源缓存在 `build/student-art/`。可传入 `--base /path/to/hm08.obj` 和 `--asset-pack /path/to/makehuman_system_assets_cc0.zip` 复用本地资源。

```bash
python3 tools/remodel/student_cast.py
godot --headless --path . --editor --import
godot --path . --script res://tools/capture/capture_student_portraits.gd
```

## 里世界人物与字迹

运行 `python3 tools/remodel/otherworld.py` 生成坐姿同学、站姿同学、教师、巡察者与车库人影。可传入 `--base /path/to/hm08.obj` 离线重建。脚本复用选角模型的骨架和步态，以固定的 HM08 网格雕出眼窝、面颊和嘴唇。每人显示一个身体和一张独立转动的脸，共用一个不透明材质。坐姿已经烘焙，走动和做操的人物使用骨骼动画。模型位于 `assets/campus/figures/otherworld/`。

运行 `python3 tools/remodel/anomaly_prints.py` 生成值日黑板、晚自习点名册、字形图集和地面人影。依赖 NumPy、Pillow 和 Noto Sans CJK Regular 字体集，`--font` 可指定该字体集的位置。游戏根据异象记录的时刻、经过秒数与当前角色，在场景里写字和划名。
