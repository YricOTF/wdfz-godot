"""Build both public handbooks without doing an export or modifying a Git checkout."""
import argparse
import re
import shutil
import subprocess
from pathlib import Path

HERE = Path(__file__).resolve().parent
SOURCE = HERE.parents[1] / "docs/wiki"
WIKI = "https://github.com/wd-fz/wdfz/wiki"
SITE = "https://wd-fz.github.io/wdfz/"
RAW = "https://raw.githubusercontent.com/wiki/wd-fz/wdfz/images/"
GROUPS = (("入校", "第一局"), ("生存", "课表与点名"), ("探索", "校园路线"),
          ("调查", "手机与调查"), ("更多", "联机与存档"))


def prepare(destination, assets):
    destination.mkdir(parents=True, exist_ok=True)
    text = (SOURCE / "README.md").read_text(encoding="utf-8")
    images = set(re.findall(r"!\[.*?\]\(([^)]+)\)", text))
    for image in images:
        if not re.fullmatch(r"[a-z0-9-]+\.(png|webp|svg)", image):
            raise ValueError(image)
        shutil.copyfile(SOURCE / image, destination / image)
    sections = re.split(r"(?m)^## (.+)\n", text)
    titles = sections[1::2]
    if len(set(titles)) != len(titles) or any(start not in titles for _, start in GROUPS):
        raise ValueError("Duplicate or missing chapter")
    for anchor in re.findall(r"\]\(#([^)]+)\)", text):
        if anchor not in titles:
            raise ValueError(anchor)
    return re.sub(r"(!\[.*?\]\()([^)]*)\)", rf"\g<1>{assets}\2)", text), titles


def wiki(target):
    import json
    text, _ = prepare(target, "")
    body = subprocess.check_output(
        ["pandoc", "--from=gfm", "--to=html5", "--section-divs", "--wrap=none"],
        input=text, encoding="utf-8")
    page = (HERE / "wiki.html").read_text(encoding="utf-8")
    page = page.replace("/*GROUPS*/", json.dumps({start: name for name, start in GROUPS}, ensure_ascii=False))
    (target / "index.html").write_text(page.replace("<!--WIKI-->", body), encoding="utf-8")


def github(target):
    text, titles = prepare(target / "images", RAW)
    text = re.sub(r"\]\(#([^)]+)\)", rf"]({WIKI}/\1)", text)
    _, intro = text.split("\n", 1)
    blocks = re.split(r"(?m)^## .+\n", intro)
    link = lambda title: f"[{title}]({WIKI}/{title})"
    home = f"[手册首页]({WIKI})"
    groups = []
    starts = {s: name for name, s in GROUPS}
    for i, title in enumerate(titles):
        if title in starts:
            groups.append((starts[title], []))
        groups[-1][1].append(link(title))
        prev = "上一章 " + link(titles[i - 1]) if i else ""
        after = "下一章 " + link(titles[i + 1]) if i + 1 < len(titles) else ""
        nav = "　·　".join(filter(None, (prev, home, after)))
        chapter = f"{home}　/　{groups[-1][0]}　·　{i+1:02d} ／ {len(titles)}\n\n"
        chapter += blocks[i + 1].strip() + "\n\n---\n\n" + nav
        chapter += f"\n\n[在网页中阅读本章]({SITE}wiki/#{title})\n"
        (target / (title + ".md")).write_text(chapter, encoding="utf-8")
    directory = "\n\n".join(f"**{name}**　" + " · ".join(links) for name, links in groups)
    leads = f"[进入游戏]({SITE})　·　[网页版手册]({SITE}wiki/)　·　[下载客户端](https://github.com/wd-fz/wdfz/releases)"
    front = f"# 武大附中 · 里世界\n\n{leads}\n\n{blocks[0].strip()}\n\n"
    front += f"## 玩家手册\n\n{directory}\n\n![写下姓名前的考场]({RAW}exam.webp)\n"
    (target / "Home.md").write_text(front, encoding="utf-8")
    (target / "_Sidebar.md").write_text(f"{home}\n\n{directory}\n\n{leads}\n", encoding="utf-8")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("kind", choices=["pages", "github"])
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    (github if args.kind == "github" else wiki)(args.output)
