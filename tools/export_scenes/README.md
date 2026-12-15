# 旧版建筑导出

保留旧 Web 版建筑的房间编号与局部坐标。原生校园同时显示室内和室外，导出器在临时目录应用 `campus_geometry.patch`，将教室薄墙、外廊、天台和楼梯开口做进模型。`campus_placement.json` 按用户确认的关卡尺寸图记录楼体、球场、高台、校门与连廊。旧仓库工作树可以只读。

## 依赖

- Python 3.10+ 与 `pip install playwright networkx`（使用环境里已有的 Chromium；也可设 `CHROMIUM_EXECUTABLE`）。
- 旧仓库检出：`git clone https://github.com/wd-fz/wd-fz.github.io`，检出参考基线 `0bf508a`。

## 用法

```bash
python3 tools/export_scenes/export_scenes.py --old <旧仓库目录>          # 全部场景：glb + 贴图 + 布局
python3 tools/export_scenes/export_scenes.py --old <旧仓库目录> --only out,teach1,teach2,teach3,teach4,teach5 --keep-scene-art
python3 tools/export_scenes/export_scenes.py --old <旧仓库目录> --layout-only
python3 tools/export_scenes/gen_worlds.py                                 # 生成 WorldDefinition 并登记进 app.tscn
```

只更新几何时，按可用模型档位分别设置 `--quality` 与对应的 `--out`。加上 `--keep-scene-art` 可复用已有中文标牌等贴图。教室隔墙深 0.20 米，门扇的开关位置与碰撞从同一套门轴尺寸导出。

行政楼和实验楼分别使用 `admin_offices.js` 和 `laboratory_rooms.js` 布置五层内设。`interior_furniture.js` 在同一个局部坐标系中生成网格标记、模型和带高度的碰撞盒。格子标记用于地图与交互，家具的实际尺寸以米为单位。巡察导航从第 2 档布局重烘。

`loot_sites` 记录这两栋楼的物资位置。每个点有稳定 ID、物品落点和操作站位。可打开的家具另有把手坐标和独立的模型节点，通过铰链转角或滑轨距离移动。开槽和加新家具时，保留已有 ID，在两种开合状态下检查把手与物品的视线和柜前通行。

修改两栋楼的家具时，重新导出改动楼层的四套在用模型。第 2 档同时导出布局与巡察数据，并刷新联机内容清单。

```bash
floors=admin1,admin2,admin3,admin4,admin5,lab1,lab2,lab3,lab4,lab5
python3 tools/export_scenes/export_scenes.py --old <旧仓库目录> --only "$floors"
python3 tools/export_scenes/export_scenes.py --old <旧仓库目录> --only patrol --layout-only
for tier in 0 1 3; do
  python3 tools/export_scenes/export_scenes.py --old <旧仓库目录> --only "$floors" \
    --quality "$tier" --models-only --out "assets/campus_q$tier"
done
python3 tools/lan_manifest.py
```

行政楼和实验楼在 1–4 层相连，实验楼与教学楼设一楼走廊及二至四楼橙色之路。三、四楼的连廊使用 `link2_3`、`link2_4`。两端均按各楼局部南边定位，实验楼入口与教学楼外廊护栏各留三米净宽。重新导出时保留 `campus_placement.json` 的相应楼层。宿舍两翼的 1–3 层各自经东廊连通。旧二楼连廊继续使用 `link1` 和 `link2`。楼梯塔的外立面按井道入口定位。变更窗墙时导出 placement 中受影响的楼层与连廊。

教学楼沿用旧楼层格子的局部坐标，`turn: 2` 将楼层、外壳和入口半转，使教室门及外廊朝向绿色广场。对照绿色广场全景时，以塔旁的一楼排椅和砖柱定位，站在广场应能透过柱间看见走廊。入口和连廊的 `edge`、`at` 都按各楼的局部坐标填写。导出时校验两端在校园坐标中对齐。

修改建筑位置后，重新导出各档的 `out` 和门洞有变的楼层。第 2 档写到 `assets/campus` 并更新受影响的室内布局、`layout/campus.json` 和巡察导航数据。其他档通过 `--models-only` 写到对应编号目录。随后运行 `python3 tools/remodel/campus_architecture.py`，同步广场、球场和入口碰撞。

## 过程

1. 本地起一个静态服务器打开旧版首页，等 `Engine.ready()` 与当前画质的模型包读好（默认第 2 档）。
2. 注入 `vendor/gltf-exporter.js`（three.js r187 的 GLTFExporter 与 BufferGeometryUtils，按全局 `THREE` 打包，MIT 许可见 `vendor/THREE-LICENSE.txt`）和 `export.js`。
3. `export.js` 调用旧版 `buildRoomGeometry` / `buildOutdoorGeometry`：
   - 量化顶点属性还原为浮点（Godot 不支持 `KHR_mesh_quantization`）；
   - 实例化网格保留原型 + 实例变换／颜色（extras），其余网格按材质烘焙合并；
   - Phong / Lambert 材质按颜色、贴图、自发光、透明换成 glTF 标准材质；
   - 普通房门按旧版 `OPENDOORS` 分别建关、开两份门扇；
   - 布局与碰撞取旧版 `SpaceLayout`、`FURN_SOLID`、`roofSolids`、`OUT_SOLID`、`BOUND`、`DOOR_LOCKS`、`CAMPUS_DOOR`、`entryNear`、`leaveSeat` 的结果，不重新推导。
4. Python 把 glb 内嵌贴图按哈希拆到 `assets/campus/textures/`，写出 glb 与 JSON。

## 已知限制

- 材质是近似转换：旧版 `onBeforeCompile` 着色、阴影、雾、后期、灯光不在 glb 里，由 Godot 表现层另行移植。
- 楼梯井（`stair_*`）的坡面碰撞、钟楼旋梯、电梯门、虚空迷宫按高度的碰撞是旧版的动态规则，未导出成碰撞盒；对应系统移植时再接。
