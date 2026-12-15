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

## 校园材质贴图

将审阅通过的原图档案和三张多视角透明底图交给贴图生成器。`reference_image_regions.json` 记录 A01–Q09 的源图裁切坐标与 SHA-256 校验值。生成器需要 NumPy 和 Pillow。

```bash
python3 tools/remodel/reference_finishes.py --references /path/to/approved-references --approved-views /path/to/approved-views --variation-sheets /path/to/variation-sheets
godot --headless --path . --import
```

可用 `--only A01 N02` 重做指定材质。多视角图从表面内部取样，避开门锁、仪表刻度和透明边缘。连续铺设的墙面、地板和家具材质从照片取色和表面细纹，砖缝和板缝在相同尺度上生成颜色与法线，光影由游戏灯光渲染。完整参考图留在原图档案，游戏使用 `assets/campus/finishes/maps/` 下的贴图。

`--variation-sheets` 指向原图档案的「材质变体」文件夹，包含 `grass.png`、`paving.png`、`brick-and-wood.png`、`asphalt-and-soil.png` 和 `plaster.png`。铺装的每块砖独立取样，连续表面使用带有随机取样位置的渐变混合。烘焙使用固定种子，便于按同一批原图复现。

平面窗户剪影单独保留 `assets/campus/figures/window_shadow.glb`：它是 `59ea7bb` 的原 `person.glb`，用于保持投影轮廓与原参考样本一致。重建脚本不会覆盖该文件；普通与怪异立体人物仍使用六种新网格。四名主角的左右手由 `first_person_hands.py` 和 `blender_hand_surface.py` 生成，带有腕骨和分节的手指骨骼。

## 穿衣人形（`dress.py`）

死亡演出与档案布景的近景人物用的「穿衣」版本：身体仍是上面同一批基本体的平滑并集，衣服是叠在外面的距离场——每件衣服取它覆盖的那几块身体基本体，向外加一层布料厚度，再在衣服结束的地方切开。切口（下摆、袖口、立领离开脖子的一圈、拉链）就是让衣服读起来像衣服的东西，所以保持干净。

- person、sit：校服运动服——立领拉链外套、袖子外侧一道条纹、长裤（站姿裤子外侧也有条纹）、球鞋。
- teacher：敞开成 V 字的外套、里面的衬衫和领带、长裤、皮鞋。
- roam：盖过膝盖的长外套（从胯部垂下的裙摆罩住两腿）、翻起的高领、长裤、鞋。

每件衣服是 GLB 里单独的网格，名字是 `dressed_<kind>_<衣物>`（skin、jacket、trim、zip、trousers、shoes、shirt），游戏按衣物分别给材质（`DeathShots._fig_cloth`）。各衣物之间的分界沿距离场的交界线把三角形切开（不是整块三角形归类），所以边缘不呈锯齿。2 毫米体素、每种约 2 万三角面；无脸的头作为 skin 保留（死亡演出在脖子上换成 `HorrorKit` 的头）。身高、站位与原人形相同（`tests/suites/remodel.gd` 的 `test_dressed` 对照包围盒）。

这组死亡演出衣物供死亡镜头使用。开场的主角、老师和同班同学由 `student_cast.py` 生成。老师使用独立骨架模型，同班同学共用两种烘焙坐姿。

## 四名可选学生

`student_model.py` 按 16–17 岁的人体比例生成林澈、乔禾、沈墨和许棠，先把皮肤、眼睛、头发与校服贴合到各自的身体，再将四人绑定到游戏里的动作骨架。`student_blender.py` 用 Blender 形态键拟合每人的脸部。`student_groom.py` 与发束生成器在头皮上建立个人发型。校服图案和领口在 `student_uniforms.py`，社团配件在 `student_gear.py`。每个 GLB 自带贴图，许棠的百褶裙使用 36 根独立的裙片控制骨。[美术来源与许可](../../third_party/makehuman/README.md)

`student_rig.py` 读取每个人的锁骨、肩、肘、腕、髋、膝和踝关节点。整个人体使用同一长度单位，摆回自然站姿时保留各自的骨段长度，并以实际鞋底对齐地面。坐下时按本人的大腿和小腿长度计算骨盆下降距离。校服的拼色、相机带和挎包带都贴合各自的衣片。[同机位体型对照](../../pictures/合作角色/四人体型前后对照.webp)

在仓库根目录运行以下命令。人物生成需要可在命令行调用的 Blender、NumPy 和 Pillow。传入 `--blend-dir build/student-projects` 可保留七人的完整骨架、材质和正侧脸形态键工程。头像拍摄使用 Godot 的有窗口渲染。首次生成会把校验过的原始资源缓存在 `build/student-art/`。可传入 `--base /path/to/hm08.obj` 和 `--asset-pack /path/to/makehuman_system_assets_cc0.zip` 复用本地资源。

```bash
python3 tools/remodel/student_cast.py
godot --headless --path . --editor --import
godot --path . --script res://tools/capture/capture_student_portraits.gd
```

## 里世界人物与字迹

运行 `python3 tools/remodel/otherworld.py` 可重建 `assets/campus/figures/otherworld/` 里的 X01–X09 实体。Python 使用 NumPy、SciPy、Pillow 和选角工具的 CC0 人体、权重与服装源文件生成基础网格，再调用 Blender 4.3 及以上版本精修并输出游戏使用的 GLB。`--base` 可指定同一缓存目录中的 `hm08.obj`。

运行 `python3 tools/remodel/otherworld.py --blend-dir build/otherworld-projects patroller roam` 可单独重建巡察者和车库黑影，另存包含骨架、蒙皮及独立材质的可编辑 Blender 工程。打开工程中的 `Editable spline guides` 集合可调整绷带散线、碎发或皮肤裂边的贝塞尔曲线。已有基础网格时，`otherworld_blender.py` 文件开头列有单独运行精修的命令。

巡察者原身高 1.83 米，车库黑影原身高 1.80 米。游戏将两者的整套骨架、面部和衣物分别等比放大 1.12 和 1.15 倍。同学有可行走、做操的站姿和静态烘焙的坐姿。演出头部有独立下颌，还可以挂接衣领和肩部。演出手部用连续皮肤网格跟随指关节。裂纹、磨损、绷带和织物材质由生成器烘焙。

运行 `python3 tools/remodel/anomaly_prints.py` 生成值日黑板、晚自习点名册、字形图集和地面人影。依赖 NumPy、Pillow 和 Noto Sans CJK Regular 字体集，`--font` 可指定该字体集的位置。游戏根据异象记录的时刻、经过秒数与当前角色，在场景里写字和划名。

## 审定原图重建（`approved/`）

按[审定原图逐项重建模](../../docs/plan/审定原图逐项重建模.md)计划，直接从 v0.7.2 图册的审定原图重建人物。每项一份配置，入口是 `build.py --item <项>`。这里先说明 R01 林澈（图册第 19 页）、R02 沈墨（第 20 页）和 R03 乔禾（第 21 页）。其余各组入口和分档接入方法见[拓展模型交付](#拓展模型交付)。

```bash
pip install numpy scipy opencv-python-headless pillow mediapipe rembg onnxruntime trimesh rtree xatlas
VK_ICD_FILENAMES=/opt/lavapipe/lvp_icd.json xvfb-run -a -s "-screen 0 1600x2200x24" \
  python3 tools/remodel/approved/build.py --item r01 --pdf wdfz-0.7.2-model-comparison.pdf \
  --godot <Godot 4.7.2> --pictures <对照图目录>
python3 tools/remodel/approved/relief.py build/approved/r01/lin_r01.glb assets/characters/approved/lin.glb
godot --headless --path . --editor --import
```

- 每项的设置在 `items.py`：图册页码和原图的 SHA-256、模板、四栏在原图上的位置、身高、鞋的材质，拟合时要跳过的区域（领子和单独建模的配件），立领取色的位置，材质名前缀，以及这一项的配件模块（R01 是 `acc_r01.py`：相机和背带；R02 是 `acc_r02.py`：眼镜、斜挎包和背带；R03 是 `acc_r03.py`：马尾、圆领的领边和手表；各含几何、贴图和材质）。
- 只有部分项用到的设置，R01 都不用，见下面各步：
  - R02 用：`hair='shell'`（头发单独一层）、`hair_back_w`（背面轮廓在头发宽度上的权重）、`collar_shape`（翻领）、`polo_top`（衬衫领的高度）、`remade`（配件模块自己缓存、重跑前要删掉的文件）；
  - R02、R03 用：`side_ear`（原图侧面里耳朵的位置）；
  - R03 用：`cloth`（上衣和裤子分在模板的两个材质里）、`collar='none'`（圆领，不做外套领和衬衫领）、`skin_gr`（红上衣不算肤色）、`shoe_scale_reg`（鞋拟合时的缩放约束）、`rigid_arms`（短袖，露出的手臂保持拟合的位置）、`mirror_side`（拟合身体时 +X 一侧也取镜像的侧面栏）、`lift_neckline`（T 恤领口在两侧和背后抬到原图的领口线）、`level_hem`（T 恤下摆一圈放到原图下摆的高度）、`front_strands`（正面栏里脸旁碎发的框，烘焙时头部不取那里）。
- 输入有三样，都核对 SHA-256，不符就停：
  - 图册里该项那一页的第一张图，用 poppler 的 `pdfimages -j -f <页> -l <页>` 取出；
  - 重建前的人物模型，作模板（骨骼和动画）。为固定输入版本，脚本统一用 `git show beea420:assets/characters/<人物>.glb` 取出旧文件，也可以用 `--template` 传入；
  - MediaPipe 的人脸关键点模型，首次运行时下载。
- 中间结果和输出写在 `build/approved/<项>/`，不入库。`--from-step <脚本名>` 从某一步接着跑。在有显示器的机器上不需要 `xvfb-run` 和 `VK_ICD_FILENAMES`。
  - 有的配件模块会自己缓存文件：R02 的 `acc_r02.py` 存下抹掉镜框的各栏图；`step3c.py` 建好镜框后，存下镜框在正面、侧面的投影，以及沿投影再抹一遍的图。
  - 这些文件在 `items.py` 的 `remade` 里登记在产生它们的那一步下。从这一步或更早的步骤重跑时，`build.py` 先删掉它们。
  - 不删的话，`step3c.py` 之前的步骤会读到上一轮的镜框投影，重跑的结果就和从空目录跑的不一样。R02 第一次核对复现时就差在这里：发壳一侧差了约 1 厘米。
- 测试过的版本：mediapipe 1.3.0、rembg 2.0.89、onnxruntime 1.29.0、trimesh 5.2.2、xatlas 0.0.11、OpenCV 5.1、SciPy 1.18。

各步做的事：

1. `seg.py`：用两个抠像模型抠出正、侧、背和特写四栏。
2. `register.py`：按头顶和鞋底把三视图换算到米制坐标，身高沿用游戏原值。
3. `facelm.py`、`template_face.py`、`step1_face.py`：找出原图和模板的人脸关键点，按特写把模板的脸变形过去。
4. `step2_body.py`、`step2c.py`、`step3a.py`：按三视图轮廓拟合身体和衣服，鞋按刚体和仿射变换拟合。平滑约束加在总位移上，所以衣摆和袖口不起皱。
   - R03 的 T 恤在模板里单独一个材质，两个材质都读进来（`cloth`）。
   - 肤色像素按红、绿、蓝的比例判定。R03 的上衣是红的，另要求绿色不低于红色的 0.6（`skin_gr`），否则 T 恤也算成皮肤：第一版 T 恤烘成了黑色，手臂取到了 T 恤的红。
   - R03 侧面的裤脚盖住鞋跟，鞋按轮廓拟合时被拉长了一半。鞋的缩放加了约束（`shoe_scale_reg`），保持接近原尺寸。
   - R03 正面栏两侧有碎发垂在脸旁，左边从太阳穴到下颌，右边贴着脖子到肩上。头发的掩码只到太阳穴，碎发算进了脸和脖子的轮廓，拟合后脸侧和脖子侧面各鼓出一片。现在两处碎发的框在拟合身体时跳过（`ignore`，与 `scalp_ignore`、`front_strands` 同一组框）。
   - R01、R02 是长袖，拟合身体时手臂回到模板的位置。R03 是短袖（`rigid_arms`）：
     - 露出的手臂保持按原图拟合的位置，否则被模板的宽裤子吞进去。
     - 右臂（+X）没有对应的侧面栏，只按正面和背面拟合时前后没有约束，比左臂靠后 8 厘米。现在右臂也按侧面栏里的手臂拟合，当作和左臂对称垂下（侧视图的轮廓从哪一侧看都一样）。
     - 拟合身体时跳过原图里手臂在前面的像素和周围 5 个像素：原图垂下的手贴着大腿，轮廓在那里连成一片，裤子会被推到手的外沿。
     - 平滑约束把相邻部件的顶点连在一起（`fit_body.graph_laplacian`）。模板的手臂贴着裤子和 T 恤两侧，手臂挪动后会把它们一起拖出去，所以手臂只和袖口以上的袖子相连。
     - 袖口挨着手臂，拟合时得到的轮廓像素少，拟合后不平。拟合后把袖口放回它所在的平面并理顺，周围 5 厘米的袖子跟着渐变（`even_hems`）。
   - 侧面栏只拍了 -X 一侧，它的轮廓只拉得动从这一侧看得见的部分。R03 的 T 恤领口在 +X 一侧正面低了约 1.4 厘米，那里的领边立了起来。
     - 现在三步拟合都让 +X 一侧也取镜像的侧面栏（`mirror_side`，同 R02 的发壳）。
     - 拟合后领口仍差约 1 厘米，再把领口按 x = 0 放成左右对称，周围 6 厘米的 T 恤跟着渐变（`even_neck`）。
   - 模板 T 恤的领口在两侧和背后比原图的低 1.5～2 厘米，原来靠领边补上，领边贴着脖子立起 2 厘米，看着像立领。现在把领口在比原图低的地方抬到原图领口线下 4 毫米，贴到脖子外 4 毫米，左右放成对称，周围 6 厘米的 T 恤跟着渐变（`lift_neckline`，`step3a.lift_neck`）。模板的脖子根部是歪的（-X 一侧往外鼓，+X 一侧往后鼓，同一高度两侧差 1～2 厘米）：抬领口之前先把脖子根部每个方向的半径往镜像方向的半径收一半（`step3a.even_neck_skin`）；放对称后皮肤露在领口外的部分由下一步切掉，缩在里面的由领边盖住。
   - 模板 T 恤的下摆拟合后前低后高：前面比原图低 2～3.5 厘米，背后高 4.5 厘米，烘焙时 T 恤和裤子互相印上对方的颜色。现在下摆一圈放到原图下摆的高度（正面取正面栏，背后取背面栏，两侧接起来），离裤子 4 毫米，周围 10 厘米的 T 恤跟着渐变（`level_hem`，`step3a.level_hem`）。
5. `step3b.py`、`smooth_step.py`：做头发，再去掉脸部变形里的高频残差。
   - R01 把头皮直接推到头发的轮廓上，不另做发壳。
   - R02 起头发单独一层（`items.py` 里 `hair='shell'`，见 `hair.py`）：头上在每个看得见它的视图里都落在头发里的三角形，复制成一层发壳，细分一次，只拟合发壳。头皮和脸保持拟合好的形状。沈墨两侧的头发盖到耳朵，把头皮推出去时连脸颊一起推出，耳前起了折痕，侧面贴图在折痕上又印出一张脸。
     - 发壳由整块三角形拼成，边缘是阶梯状的。拟合前先沿着头皮把边缘磨平（每个边缘顶点向边上相邻的两点靠拢，再放回头皮上；不含耳朵，免得边缘跳到耳朵上），里面几圈顶点跟着松弛（`hair.smooth_edge`）。
     - 发壳边缘离头皮不到 6 毫米的地方（太阳穴、刘海两角），在 1 厘米内渐薄到头皮上；其余边缘补一圈收边接回头皮。发壳离头皮太近、头皮会透出来的地方，把头皮往里收。
     - 正面和背面画的是同一个轮廓。沈墨的原图背面一侧比正面宽约 1.5 厘米，所以头发宽度只按正面拟合（`hair_back_w=0`）。
     - 拟合发壳前先把耳朵挪到原图侧面里的位置（`ears.py`）：模板的耳朵在平滑后的头上找出来，按原图耳朵的框前后、上下移动，周围几厘米的皮肤渐变跟随。
   - R03 照 R01 把头皮推到头发轮廓上，但跳过脸旁的碎发和脑后的马尾（`scalp_ignore`）；马尾单独建模，见下一步。耳朵也挪，在去掉高频残差之后（`smooth_step.py`）。
   - 一侧的耳朵在平滑后的头上可能和脸颊连成一块（R03 的模板：184 个顶点，另一侧 107 个）。两侧顶点数差得多时，多的一侧改用另一侧耳朵的镜像。
6. `step3c.py`：外套领和 polo 领单独建模，再调这一项的配件模块建配件（R01 是相机和背带，R02 是眼镜、斜挎包和背带）。
   - R01 是矮立领。R02 是翻领（`collar_shape`，`parts.fall_collar`）：从领口立起到翻折处的一圈贴着脖子，翻折后的一层盖住肩膀和胸口，前面开口；高度、外展和开口按原图三视图定。
   - 模板的胸像露在外套外面的部分，沿一条平滑的等值线切掉，跨线的三角形在边上切开（`neckcut.py`）。整块删三角形会留下锯齿，动起来从领口戳出来。
   - 领子里的脖子改用领子的蒙皮权重，并收在领子内侧 6 毫米，和领子一起动。
   - R03 是圆领（`collar='none'`），不做外套领和衬衫领，由 `acc_r03.py` 做：
     - 模板的脖子皮肤只到旧 T 恤的领口，背后比拟合后的领口高 3 厘米，中间是空的。先把脖子的边缘直着往下接到拟合后的领口里面 8 毫米（`extend_neck`）。
     - 再沿领口加一圈领边：从拟合后的领口贴着脖子到原图的领口线（`sheet_neckline`），领口抬高后只是一圈薄边。原图的领口线正面取正面栏，两侧和背后取侧面栏，背面栏的被马尾挡住。领边上沿离脖子 0.5 毫米（`CREW_GAP`）：离开 2 毫米时 -X 一侧露出一道暗缝，陷进皮肤里时上沿跟着皮肤的面片成了锯齿。
     - 马尾：在侧面栏按暗度、在背面栏按低饱和的暗色找出来，每一高度取侧面的前后范围和背面的左右范围，排成一串椭圆环；扎发处收窄，发梢收尖，贴着后颈和后背的地方往后推，至少离开 4 毫米。
     - 马尾的权重（`ponytail_weights`）：每一圈取同一高度上后脑、脖子和 T 恤后背在中线附近的平均权重，整圈一组，上下再平滑，扎发处跟头，贴着后背的一段跟胸部。整条跟头骨时，上身一摆下段就插进后背（跑步 1.8 厘米），低头时整条翘离后背。
     - 手表：沿用模板左腕上的手表网格和顶点色，按手臂拟合前后的相似变换跟着挪。
7. `step4.py`：用 xatlas 展开皮肤和衣服两张 2048 像素的贴图，再把正、背、侧、镜像侧和特写按朝向和可见性混合，投影烘焙。
   - 手用模板自己的贴图（`template_tex.py`），按原图里手的肤色调色。原图的手太小，投影出来是糊的。
   - 下巴下面的一圈脖子只取肤色像素。衣服不取原图里的肤色像素，免得原图搭在大腿上的手印到裤子上；polo 领例外，它包着脖子前面，要露出脖子的皮肤。
   - 头顶的头发用背面合成。被挡住、投影不到的地方沿表面扩散补色。
   - 单独一层的头发只取各视图里头发内部的颜色（离边缘几个像素以内的取最近的内部像素），不会混进背景的灰。
   - 耳朵（`side_ear` 的项）在正面、侧面和特写里只取肤色像素，免得耳后的头发印到耳朵上；背面照原图取，原图背面头发盖住了耳朵背面，从背后看耳朵也是头发的颜色。
   - 可见性按 3×3 个深度采样取平均；投影的边缘在 1.2 厘米内渐变到补色；UV 块的边缘先按最近的像素外扩 3 个像素，再整体补色。三处都是为了不留硬边：脖子上原来有一圈接缝。
   - polo 领放在皮肤贴图里，和脖子一样取特写，法线也沿用脖子的，所以和上面的皮肤接得上。
   - 部件可以只取各栏里的部分像素（`take`，由配件模块给出规则）：R03 的领边只取 T 恤的红色；T 恤照常不取肤色像素，但比约 5 个像素窄的肤色线条除外，那是插肩缝上的米色滚边。
     - 镜像的侧面可以另给规则（`take_mirror`）。R03 的 T 恤在那里不取滚边：右臂比侧面栏里的左臂靠后，镜像过去的滚边在右后背腋下印出一块米色斑。右侧的滚边由正面和背面给。
     - R03 的 T 恤不取原图里裤子的蓝色，裤子不取 T 恤的红色，交界处各让开几个像素（`shirt_pixels`、`trouser_pixels`）：下摆和原图仍差几毫米，交界处原来印出一道对方颜色的边。
   - R03 正面栏里脸旁碎发的框（`front_strands`），头部不取正面栏和特写，由侧面和镜像的侧面给：碎发和中间露出的背景原来在脸侧印成暗斑。
   - R03 的马尾单独一张 512 像素的贴图，只取各栏里马尾的像素。马尾在中线上，两侧看起来一样，也取镜像的侧面。
8. `acc_tex.py`：调配件模块做配件的贴图。R01 从特写里裁出相机正面、镜头和背带，做成相机和背带的小贴图。R02 的眼镜框取原图镜框的颜色；斜挎包在 `step4.py` 里单独展开一张贴图，背带取特写里拉直的一条。
9. `export_glb.py`：沿用模板的骨骼和动画，按新模型移动关节，重算逆绑定矩阵，写出 `<人物>_<项>.glb`（R01 是 `lin_r01.glb`）。
   - 材质名按游戏的接口取：`Skin` 是皮肤，开场按它找皮肤贴图；`high-poly` 是眼睛，死亡演出按它贴合眼睑；衣服叫 `<项>_casualsuit`（如 `R01_casualsuit`），带布纹法线贴图。配件的材质排在后面：R01 的相机和背带，R02 的眼镜、包和背带。
   - 眼睛是哑光的（粗糙度 1.0）。原图的眼神光已经烘在贴图里；眼球原来的粗糙度是 0.4，在侧光下又多出一道高光，特写里虹膜上成了一道灰白的条纹。
   - 写出切线。皮肤另带一张半尺寸的粗糙度贴图。放在皮肤贴图里的布料可以另定粗糙度（配件模块的 `SKIN_ATLAS_ROUGHNESS`）：R03 的领边按 T 恤的 0.92，原来按皮肤的 0.58，侧光下泛白。
   - R03 露出的手臂挪了位置，手肘、手和手指的关节按手臂的相似变换跟着挪。
   - R03 的手表沿用模板的 `CampusCloth` 材质，颜色在顶点色里；游戏按这个材质名打开顶点色（`game/presentation/world/render_materials.gd`），`capture_rebuild.gd` 拍对照图时也一样。
10. 给了 `--godot` 时：
    - `capture_rebuild.gd` 按原图各栏的位置和比例摆正交相机拍照，另拍三个透视视角；
    - 给了 `--pictures` 时，`compose.py` 再把原图和渲染并排拼成对照图。

在没有 GPU 的 Linux 容器里，从空目录跑完全程（不拍 Godot 对照图），R01、R02 各约 11 分钟，R03 约 12 分钟。以下摘要对应初次重建输出。交付时另加局部法线并写入独立目录。

- `lin_r01.glb`：SHA-256 `f204cb27ef267febf306b987424184554e7bc80703ad2be1603e3619b184b9e2`；
- `shen_r02.glb`：SHA-256 `2b675e3e04a9a06a67e4546ef41cff4982e4ff56ba74626d188c9cdedbb1f26d`；
- `qiao_r03.glb`：SHA-256 `a21267cbe904a1a13d03ff3843e235b734e3c005d139fed3cfa61d2cce0c5653`。

检查用的工具：

- `render_tex.py`：不经过 Godot，直接出一张不打光的正交预览，用来对照原图。
- `pose_check.gd`：把每段动画各取开头、中段和结尾三帧，从左前方拍全身；加 `close` 改拍头和领口的正面、四分之三和侧面，加 `hip` 改从左后方和左侧拍左胯（R02 的包挂在那里，左臂从旁边摆过），加 `back` 改从背后、左侧和左后方拍后颈（R03 的马尾），加 `wrist` 改从外侧和正面拍左腕（R03 的手表）。动起来才露出的接缝、缝隙和穿出靠它看。脚本不读项目资源，在任何含 `project.godot` 的目录下都能跑：
  `godot --path <目录> --script <绝对路径>/pose_check.gd -- <glb> <输出目录> [动作,动作|all] [close|hip|back|wrist]`
- `clearance.py`：按 GLB 自带的动画逐帧摆姿势（glTF 的线性混合蒙皮），量一个部件插进其他部件多深，以及这个部件的边被拉长、压短了多少。每段动画默认取 24 帧，部件上每个点找其他部件表面上最近的点，在表面背后就算插进去，按法线方向量深度。R03 用它量马尾和 T 恤、脖子：
  `python3 tools/remodel/approved/clearance.py qiao.glb R03Ponytail R03_casualsuit,Skin --below 1.5`
- `prop_check.gd`：把游戏挂在手骨上的手电、雨伞和手机（网格取自 `StudentAvatar._prop`，走路时的弯臂同 `_equipment`）挂上去，按站着持手电、走路持手电、打伞、拿手机四种情况，从正面和外侧拍手部近景。GLB 从任意路径读，旧模型不用换进 `assets/` 就能对照。要在游戏项目里跑：
  `godot --path . --script res://tools/remodel/approved/prop_check.gd -- <glb> <输出目录>`
- `tools/capture/capture_rebuilt_actor.gd`：在游戏里拍重建的人物。选人界面拍全身、四分之三、背面和近景，开场教室从斜前方和两侧拍座位上的坐姿（R02 的包挂在左胯，另一侧专看包和椅子），再拍教室门内持手电站着和走动。`godot --path . --script res://tools/capture/capture_rebuilt_actor.gd -- lin`，输出在 `build/previews/rebuilt/lin/`。

贴图直接取自审定原图的像素，原图的布光也一起烘了进去，没有去光照。原图只有一个侧面（人物面朝画面左侧），另一侧的贴图用它镜像。这三处与计划不同，用户已确认。

## 拓展模型交付

从仓库根目录构建。保留所有旧模型和头像。先准备 [A–Q 表面和物件](approved/surfaces/README.md)的法线，再重建各组。R01–R03 的 PDF 输入及模板见上文，其余各组按各自 README 读取构建用 PNG。

- [R04 许棠](approved/xu/README.md) · [R05 男](approved/boy/README.md) · [R05 女](approved/girl/README.md) · [R06 教师](approved/teacher/README.md)
- [X01–X09](approved/entities/README.md) · [V01–V08](approved/hands/README.md)
- `relief.py` 对 R01–R03 的皮肤、眉发及 R05 的衣物和鞋分别混入局部法线，检查位置、索引和 UV 保持一致。输入要用本次重建的原始输出。`seated.py` 由处理后的两份动态模型读取 `sit_loop`，每人生成一个共用静态表面。以下命令以各组的重建输出均已生成、Godot 4.7.2 在 PATH 中为前提。

R01–R06 的模型在进入游戏前共用一次多视角校色流程。先用 `groom.py` 调整前三名角色的耳颌过渡和沿头皮生长的发束，再拍摄七人的四个视角。每轮都从原始模型出发，将原图与前一轮实渲之间的颜色偏差投回可见三角面，沿相邻网格平滑，烘入一份共用的基础色图集。五轮后用 X09 两排的校服再校正一次男同学。校色时排除不可见表面和不稳定的轮廓边缘。验收时保留全部像素。

Godot 4.7.2 导入时保留 GLB 材质的 `extras`。把 `KHR_materials_specular` 的系数另存为 `wdfz_specular_factor`，游戏和复拍脚本都通过 `RenderMaterials.apply_character_palette` 设置反光值。没有此标记的原材质沿用旧值。下列 Bash 命令需要可用的图形显示、编译器和已构建的各组输入。原始 PNG 包须含校验清单。

```bash
set -e
REF=/path/to/wdfz-建模参考原图
work="$(mktemp -d)"
python3 -m pip install meshoptimizer==0.2.30a0
src=tools/remodel/approved
out=assets/characters/approved
raw="$work/raw"
mkdir -p "$raw" "$out"
for pair in lin:r01 shen:r02 qiao:r03; do
  name=${pair%:*}
  item=${pair#*:}
  python3 "$src/relief.py" "build/approved/$item/${name}_$item.glb" "$work/$name.glb"
done
python3 -m pip install python-fcl==0.7.0.11
python3 "$src/shen_collar.py" "$work/shen.glb" "$work/shen.glb" --verify
python3 "$src/groom.py" "$work" "$raw"
cp build/approved/r04/xu_r04.glb "$raw/xu.glb"
cp build/approved/teacher/teacher_r06.glb "$raw/teacher.glb"
for who in boy girl; do
  python3 "$src/relief.py" "build/approved/$who/class_${who}_r05.glb" "$raw/class_$who.glb"
done
python3 "$src/capture_people.py" "$work/input" --models "$raw"
feedback=()
for step in 1 2 3 4 5; do
  python3 "$src/balance_people.py" "$REF" "$raw" "$work/input" "$out" "${feedback[@]}"
  python3 "$src/capture_people.py" "$work/$step" --models "$out"
  feedback+=(--feedback "$work/$step")
done
WDFZ_NATIVE_CELLS=1 python3 "$src/entities/capture.py" "$work/X" class_boy
python3 "$src/balance_people.py" "$REF" "$raw" "$work/input" "$out" class_boy "${feedback[@]}" --lineup "$work/X/shots/class_boy-base.png"
# 用上步完成校色的模型作为输入。已精修的文件不可重复执行 shape。
actors=(lin shen qiao xu class_boy teacher)
mkdir -p "$work/sculpt"
python3 "$src/finish_people.py" shape "$out" "$work/sculpt" "${actors[@]}"
python3 "$src/capture_people.py" "$work/shape_views" "${actors[@]}" --models "$work/sculpt"
python3 "$src/finish_people.py" bake "$work/sculpt" "$out" "${actors[@]}" --frames "$work/shape_views" --originals "$REF"
PYTHONPATH="$src" python3 -c 'import sys, pathlib, shen_collar as c; c.verify_clearance(pathlib.Path(sys.argv[1]))' "$out/shen.glb"
python3 "$src/seated.py" "$out/class_boy.glb" "$out/class_girl.glb" "$out/classmates.glb"
godot --headless --path . --import
godot --headless --path . --script res://tools/remodel/approved/check_delivery.gd
```

若只重现最后一轮，先从 `3eb6804` 提取 `assets/characters/approved/` 中的模型到临时输出目录，设置上面的 `src`、`REF`、`work` 和 `out`，从 `actors=(...)` 开始。`finish_mesh.py` 在绑定姿势下变形并按局部雅可比矩阵的逆转置更新法线。`finish_people.py` 只处理所列六人，用变形后的 Godot 复拍结果校正同一人物的共用图集。女同学保持原样。共用坐姿由两份动态模型生成。要在主工程验证，请使用工程内的拓展目录作为 `out`。

需要图形设备的复拍命令如下。头像命令会写入拓展目录，追加 `--xu-only` 可单独更新许棠。教室命令将帧写到 `build/previews/approved/`。

```sh
godot --path . --script res://tools/capture/capture_student_portraits.gd -- --approved
godot --path . --script res://tools/capture/capture_approved_classroom.gd
```

核对缺件时在一次性工程副本中暂存 `assets/characters/approved/lin.glb` 及其 `.import` 到工程外，运行 `godot --headless --path . --script res://tools/remodel/approved/check_delivery.gd -- --missing-lin`，检查低档模型和头像回退。恢复两个文件并重新导入，再执行完整的交付检查。

### 对照原始 PNG 复核

在工程根目录运行。`REF` 是含 `原图校验.sha256` 及四个分组目录的原图包。`FRAMES` 使用绝对路径，检测时要求 Godot 4.7.2、有图形显示服务和读写目录权限。先按上节完成导入。

```bash
src=tools/remodel/approved
REF=/path/to/wdfz-建模参考原图
FRAMES="$(mktemp -d)"
export WDFZ_NATIVE_CELLS=1
python3 "$src/capture_people.py" "$FRAMES/R"
python3 "$src/entities/capture.py" "$FRAMES/X"
godot --path . --windowed --rendering-method forward_plus --script "res://$src/hands/studio.gd" -- "$FRAMES/V"
godot --path . --windowed --rendering-method forward_plus --script res://tools/capture/capture_reference_finishes.gd -- "$FRAMES/AQ"
godot --path . --windowed --rendering-method forward_plus --script "res://$src/surfaces/objects_preview.gd" -- "$FRAMES/AQ"
unset WDFZ_NATIVE_CELLS
python3 "$src/pixel_review.py" "$REF" "$FRAMES" "$FRAMES/review.csv"
```

`reference_views.json` 固定人物机位，包括各自的原图分栏尺寸。`entities/cells.py` 记录实体原图区域。X09 把身高对照分为两个三人组，各按自己的窗口核对。画面机位在对比之前设定。`WDFZ_NATIVE_CELLS` 只改变拍摄脚本的输出画幅和取景。复拍要求输出尺寸与原图窗口一致，摄像机、渲染驱动、光照及背景对结果均有影响。

`pixel_review.py` 读取原始 PNG 和未压缩为 JPEG 的 Godot 帧。原图窗口左上角计入，右下边界不计入。脚本逐个比较 RGB 通道，不重采样、不遮罩、不调色。任一视角存在差异，写入 CSV 后退出码为 1。结构、文件哈希或尺寸不匹配时抛出错误。独立的 [PR 66 数据表](../../pictures/审定原图逐项重建模/原图像素复核.csv) 包含每个窗口的精确范围、RGB 哈希和差异统计。

CSV 的 `different_r/g/b` 分列三个通道的不同像素数，`max_r/g/b` 为各通道最大绝对误差，`sum_absolute_rgb` 为绝对误差总和。总和除以三倍像素数即平均误差。逐像素零色差要求所有窗口的总和都等于零。X09 另用以下命令复核两排独立取景，结果与固定机位分开报告。

```bash
python3 "$src/pixel_review.py" "$REF" "$FRAMES" "$FRAMES/rows.csv" --row-check
```

单独检验导入是否稳定时，执行两次下列命令，使用不同输出目录。`inspect_imports.gd` 拆开同坐标的姿势和物件库，并在拍摄时冻结 Godot 由 `_vehicle` 后缀生成的物理节点。游戏内物理行为不受影响。

```bash
for run in first second; do
  godot --path . --windowed --rendering-method gl_compatibility --script "res://$src/inspect_imports.gd" -- "$FRAMES/$run"
done
diff -qr "$FRAMES/first" "$FRAMES/second"
```

两次导入复拍一致只能表明同环境下结果可重复，逐像素验收仍以原图为准。

### 全库 GLB 检查

`catalogue.gd` 接收两条绝对路径，分别指向每行一个相对 GLB 路径的清单和输出 CSV。主工程已导入后，在根目录执行以下命令。已停用的最高档另用临时工程检查，避免更改主工程的 `.gdignore`。

```bash
tmp="$(mktemp -d)"
git ls-files 'assets/*.glb' | grep -v '^assets/campus_q4/' > "$tmp/live.txt"
godot --headless --path . --script res://tools/remodel/approved/catalogue.gd -- "$tmp/live.txt" "$tmp/live.csv"
q="$tmp/archive"
mkdir -p "$q/assets/campus_q4/scenes" "$q/assets/campus_q4/textures"
cp assets/campus_q4/scenes/*.glb "$q/assets/campus_q4/scenes/"
cp assets/campus_q4/textures/*.png "$q/assets/campus_q4/textures/"
cp tools/remodel/approved/catalogue.gd "$q/"
printf 'config_version=5\n[application]\nconfig/name="Isolated archive"\n[rendering]\nrenderer/rendering_method="gl_compatibility"\n' > "$q/project.godot"
git ls-files 'assets/campus_q4/*.glb' > "$tmp/archive.txt"
godot --headless --path "$q" --import
godot --headless --path "$q" --script res://catalogue.gd -- "$tmp/archive.txt" "$tmp/archive.csv"
```

## v0.8.3 斜视修整与复核

使用 #90 合入后的原始资源作输入。从项目根目录运行。需要 Blender 4.3、C 编译器和含 NumPy、SciPy、Pillow、OpenCV 的 Python 环境。Blender 的 Python 也需要能导入 SciPy。不要用已处理的文件再次叠加位移。

```bash
src="$(mktemp -d)"
git archive 6883519 assets/characters/approved assets/campus/{figures,hands,props,architecture,anomalies/falling,fx} | tar -x -C "$src"
python tools/remodel/approved/rotation_fit.py "$src" .
python tools/remodel/approved/rotation_parts.py "$src" .
python tools/remodel/approved/check_rotations.py "$src" .
godot --headless --path . --import
godot --headless --path . --script res://tools/remodel/approved/check_delivery.gd
# 以下两条需要图形环境
godot --path . --script res://tools/remodel/approved/inspect_angles.gd -- "$src/faces"
godot --path . --script res://tools/remodel/approved/inspect_imports.gd -- "$src/views" --rotations
```

- 站姿依每人测量的眼高、鼻梁、耳根和颧弓位置调整。Blender 在颞部、颊部与下颌限制平滑位移，保留眼睑、发际、耳轮及 UV 边界。坐姿同学从原坐姿骨架传递位移。手部固定腕口和抓握点。实体保留原有的非人比例。
- 以实际选取的资源为准。低、标准、精细和高共用新版人物。普通道具和拓展道具分别修整，不将高档资源拷到低档。平面按键板保留原形。建筑构件只处理曲面法线，保留场景、碰撞与接口。
- 对每个文件分别比较体积、顶点和索引、材质表、内嵌纹理尺寸、动画、骨架、UV 与各三角面方向。投影宽度只用来发现大范围塌缩。检查局部凹陷时再看双侧 15°、30°、45°、60°、75° 和正侧面。脸部正交图还包括背面。转面条自 −90° 起，每 15° 一格，共 24 格。
