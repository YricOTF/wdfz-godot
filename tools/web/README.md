# GitHub Pages 单人版与 Wiki

使用仓库指定的 Godot 4.7.2 及同版本的 Web 导出模板、Python 3.11 以上和 Pandoc。先在工程根目录运行以下命令。

```sh
mkdir -p build/web
godot --headless --import
godot --headless --export-release Web build/web/index.html
python tools/web/build.py build/web build/site
python -m http.server --bind 127.0.0.1 --directory build/site 8080
```

最后一步仅供本地验证。检查游戏启动、中文选角、开场考试和 `/wiki/` 搜索。每次构建选择空输出目录。部署时把 `build/site` 的内容连同 `.nojekyll` 放在项目的 `gh-pages` 分支根目录，仓库 Pages 选择该分支的根目录。入口和资源都使用相对路径，适用于项目子目录。网页版独立于客户端 Release。

浏览器使用单线程 WebGL 2，不依赖跨源隔离头。启动器在玩家点击后并行读取至多三个 16 MiB 资源块，校验 SHA-256 并按位置组合，加载失败会重试。站点需要 HTTPS 或本机回环地址。移动浏览器可能因内存限制关闭标签。联机、原生安装和系统级功能使用客户端。Wiki 的源文件是 [玩家手册](../../docs/wiki/README.md)。
