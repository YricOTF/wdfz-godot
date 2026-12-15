# GitHub Pages 单人版与 Wiki

使用仓库指定的 Godot 4.7.2 及同版本的 Web 导出模板、Python 3.11 以上和 Pandoc。先在工程根目录运行以下命令。

```sh
mkdir -p build/web
godot --headless --import
godot --headless --export-release Web build/web/index.html
python tools/web/build.py build/web build/site
python -m http.server --bind 127.0.0.1 --directory build/site 8080
```

最后一步仅供本地验证。检查游戏启动、中文选角、开场考试和 `/wiki/` 搜索。每次构建选择空输出目录。部署时把 `build/site` 的内容连同 `.nojekyll` 放在项目的 `gh-pages` 分支根目录。入口和资源都使用相对路径，适用于项目子目录。网页版独立于客户端 Release。

浏览器使用单线程 WebGL 2，不依赖跨源隔离头。启动器在玩家点击后并行读取至多三个 16 MiB 资源块，校验 SHA-256 并按位置组合，加载失败会重试。站点需要 HTTPS 或本机回环地址。移动浏览器可能因内存限制关闭标签。联机、原生安装和系统级功能使用客户端。Wiki 的源文件是 [玩家手册](../../docs/wiki/README.md)。

## 部署

仓库 Settings → Pages 使用 GitHub Actions 来源。仅允许从 `main` 部署。首次合并 [Pages 工作流](../../.github/workflows/pages.yml) 时会自动上线，后续更新 `gh-pages` 后在 Actions → Publish game and Wiki to GitHub Pages 选择 Run workflow，分支保留 `main`。也可运行以下命令。

```sh
gh workflow run pages.yml --repo wd-fz/wdfz --ref main
```

构建任务以只读权限提取 `gh-pages` 当前快照，在日志中打印站点提交号，核对启动文件、Wiki、WASM 大小以及游戏分片的偏移、长度与 SHA-256。校验通过后，部署任务把该快照发布到 [游戏首页](https://wd-fz.github.io/wdfz/) 和 [玩家 Wiki](https://wd-fz.github.io/wdfz/wiki/)。上线后在浏览器确认进入中文菜单和开场考试，并试用 Wiki 搜索。

## 单独更新玩家手册

编辑 [手册正文](../../docs/wiki/README.md)。每个二级标题对应一个原生 Wiki 页面和网页锚点。已有章节名称保留旧链接。内链使用同名锚点。插图放在正文旁，文件名用英文小写、数字和短横线。

```sh
python tools/web/handbook.py github build/wiki-native
python tools/web/handbook.py pages build/wiki-pages
```

第一份结果包含 Home、侧栏、各章节和 images，适用于 wdfz.wiki.git。第二份用于 gh-pages 的 wiki/，依赖站点根目录中已有的 hall.jpg 和 index.icon.png。先检查变更与站点中的其他页面，再分别提交。完整 Web 构建也会调用同一个生成器。
