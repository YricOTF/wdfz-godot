# 界面玻璃实拍矩阵

每组的三列依次是暗教室、白天室外和巡察红光。每种玻璃档位有两张联系表，可打开原图放大。主菜单显示自己的走廊封面，跨背景时保留同一入口。

| Godot 渲染器 | 窗口 | 界面玻璃 | HUD、暂停、主菜单、背包、笔记、地图 | 选择、设置、档案、死亡、结局、触控 |
| --- | --- | --- | --- | --- |
| Forward+ | 960 × 540 | 完整 | [查看](ForwardPlus-960-0-操作与文档.webp) | [查看](ForwardPlus-960-0-菜单与记录.webp) |
| Forward+ | 960 × 540 | 简化 | [查看](ForwardPlus-960-1-操作与文档.webp) | [查看](ForwardPlus-960-1-菜单与记录.webp) |
| Forward+ | 960 × 540 | 不透明 | [查看](ForwardPlus-960-2-操作与文档.webp) | [查看](ForwardPlus-960-2-菜单与记录.webp) |
| Forward+ | 1170 × 540 | 完整 | [查看](ForwardPlus-1170-0-操作与文档.webp) | [查看](ForwardPlus-1170-0-菜单与记录.webp) |
| Forward+ | 1170 × 540 | 简化 | [查看](ForwardPlus-1170-1-操作与文档.webp) | [查看](ForwardPlus-1170-1-菜单与记录.webp) |
| Forward+ | 1170 × 540 | 不透明 | [查看](ForwardPlus-1170-2-操作与文档.webp) | [查看](ForwardPlus-1170-2-菜单与记录.webp) |
| Mobile | 960 × 540 | 完整 | [查看](Mobile-960-0-操作与文档.webp) | [查看](Mobile-960-0-菜单与记录.webp) |
| Mobile | 960 × 540 | 简化 | [查看](Mobile-960-1-操作与文档.webp) | [查看](Mobile-960-1-菜单与记录.webp) |
| Mobile | 960 × 540 | 不透明 | [查看](Mobile-960-2-操作与文档.webp) | [查看](Mobile-960-2-菜单与记录.webp) |
| Mobile | 1170 × 540 | 完整 | [查看](Mobile-1170-0-操作与文档.webp) | [查看](Mobile-1170-0-菜单与记录.webp) |
| Mobile | 1170 × 540 | 简化 | [查看](Mobile-1170-1-操作与文档.webp) | [查看](Mobile-1170-1-菜单与记录.webp) |
| Mobile | 1170 × 540 | 不透明 | [查看](Mobile-1170-2-操作与文档.webp) | [查看](Mobile-1170-2-菜单与记录.webp) |

Godot 4.7.2 在 Linux 的原生窗口渲染实际控件。两档窗口为 16∶9 和 19.5∶9。底图取自本仓库的校园实拍，巡察场景对已录制的走廊和人物加红光，用来比较同一背景上的文字。捕获时固定玻璃档位，以便复现三档差异。

执行 `godot --path . --rendering-method forward_plus --script tools/capture/capture_glass_ui.gd` 和相应的 Mobile 命令，可在 `build/previews/glass/` 获得 432 张全分辨率原图。三种渲染器均可运行 `tests/visual/glass_readability.gd`，直接检查文字擦净区和减少闪光期间的输出像素。[基线截图](../玻璃界面验收/改前/)

[改版前后 · 菜单、HUD、背包、笔记、地图](改版前后-1.webp)　[改版前后 · 设置、档案、死亡卡、结局卡](改版前后-2.webp)
