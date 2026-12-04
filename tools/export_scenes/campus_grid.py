"""Draw the fictional level blockout from the exporter's placement, in Godot metres."""
import json
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parents[2]
SOURCE = ROOT / 'tools/export_scenes/campus_placement.json'
OUTPUT = ROOT / 'pictures/校园地图重构/10-游戏关卡米制尺寸图.png'
UNIT = 2.0 / 9.0
FONT = '/usr/share/fonts/opentype/noto/NotoSansCJK-Regular.ttc'


def draw():
    plan = json.loads(SOURCE.read_text())
    image = Image.new('RGB', (1140, 1680), '#eeece3')
    ink = ImageDraw.Draw(image)
    factor = 3.55
    ink_color, muted, accent = '#253a3c', '#42595b', '#934d31'
    legend_x = 790

    def font(px):
        return ImageFont.truetype(FONT, px, index=2)

    def xy(x, z):
        return (110 + (x - 36) * factor, 180 + (z - 10) * factor)

    def rect(x, z, w, h):
        return (*xy(x, z), *xy(x + w, z + h))

    def write(pos, words, size=17, color=muted, anchor='la'):
        ink.text(pos, words, font=font(size), fill=color, anchor=anchor)

    def mark_gate(point, code, horizontal):
        x, y = xy(point['x'] * UNIT, point['y'] * UNIT)
        dx, dy = (11, 0) if horizontal else (0, 11)
        ink.line((x - dx, y - dy, x + dx, y + dy), fill=accent, width=6)
        tx, ty = (x + 18, y + 9) if horizontal else (x + 17, y - 11)
        ink.rounded_rectangle((tx - 4, ty - 10, tx + 19, ty + 11), radius=4, fill='#fff8e9')
        write((tx + 7, ty), code, 15, accent, 'mm')

    def door(x, z, side):
        dx, dy = {'w': (1, 0), 's': (0, -1), 'e': (-1, 0), 'n': (0, 1)}[side]
        px, py = xy(x, z)
        ink.polygon([(px + 3 * dx, py + 3 * dy),
                     (px - 6 * dx + 4 * dy, py - 6 * dy - 4 * dx),
                     (px - 6 * dx - 4 * dy, py - 6 * dy + 4 * dx)], fill=accent)

    def legend(y, title, rows):
        write((legend_x, y), title, 25, ink_color)
        ink.line((legend_x, y + 49, 1090, y + 49), fill='#a3ada1', width=2)
        for i, line in enumerate(rows):
            write((legend_x, y + 68 + i * 38), line, 17)

    write((72, 35), '校园关卡  /  米制尺寸图', 37, ink_color)
    write((75, 100), '游戏坐标 X 向东、Z 向南    ·    每格 10 m', 20)
    box = plan['bound']
    left, top, right, bottom = (box[k] * UNIT for k in ('x0', 'y0', 'x1', 'y1'))
    ink.rectangle(rect(left, top, right-left, bottom-top), fill='#d4dcce')
    edge = plan['terrace']['edge_z']
    ink.rectangle(rect(left, edge, right-left, bottom-edge), fill='#b9c6aa')
    for road in plan['roads']:
        x, z, x1, z1 = [n*UNIT for n in road]
        ink.rectangle(rect(x, z, x1-x, z1-z), fill='#e8decd')
    for x in range(40, int(right)+1, 10):
        ink.line((*xy(x, top), *xy(x, bottom)), fill='#b0b5a6')
        if x % 20 == 0:
            write(xy(x, top-4.5), str(x), 13, anchor='ms')
    for z in range(10, int(bottom)+1, 10):
        ink.line((*xy(left, z), *xy(right, z)), fill='#b0b5a6')
        if z % 20 == 0:
            write(xy(left-2, z), str(z), 13, anchor='rm')
    ink.rectangle(rect(left, top, right-left, bottom-top), outline='#50685e', width=2)
    ids = [('field', ''), ('courtA', '西场一'), ('courtB', '西场二'), ('courtC', '西场三'),
           ('court2', '东场一'), ('courtEast', '东场二'), ('bad2', '羽球一'), ('bad3', '羽球二'),
           ('shed', '车棚'), ('admin', '行政楼'), ('lab', '实验楼'), ('teach', '教学楼'),
           ('bell', '钟楼'), ('c1', 'A'), ('c2', 'B'), ('c3', 'C'), ('garden', '花坛'),
           ('southGarden', ''), ('pavilion', '长亭'), ('dormN', '宿舍北翼'), ('dormS', '宿舍南翼'),
           ('dormSpine', '东廊'), ('canteen', '食堂'), ('tableTennis', '乒乓区'),
           ('parcel', '收发室'), ('gear', '器材室'), ('trash', '后勤')]
    for ident, label in ids:
        obj = plan['buildings'][ident]
        x, z, w, h = (obj[k]*UNIT for k in ('x', 'y', 'w', 'h'))
        bounds = rect(x, z, w, h)
        bridge = ident in ('c1', 'c2', 'c3')
        if ident == 'field':
            ink.rounded_rectangle(bounds, radius=35, fill='#9ab4a0', outline='#566c65', width=2)
        else:
            color = ('#9ab4a0' if ident in ('southGarden', 'garden') else '#a6c8be' if
                     ident.startswith(('court', 'bad')) else '#b7a8b8' if bridge else '#abbac2')
            ink.rectangle(bounds, fill=color, outline='#56656a', width=2)
        if label:
            write(xy(x + w/2, z + h/2), label, 15 if bridge else 13 if w < 22 else 16,
                  '#203736', 'mm')
    for key, code in [('n', '①'), ('w', '②'), ('s', '③')]:
        mark_gate(plan['gates'][key], code, key == 'n')
    for room in ['admin1', 'lab1', 'teach1', 'dorm1', 'dorm4']:
        entry = plan['entrances'][room]
        obj = plan['buildings'][entry['host']]
        x, z, w, h = (obj[k]*UNIT for k in ('x', 'y', 'w', 'h'))
        at = entry['at'] + .5
        if obj.get('turn') == 2:
            door(x + w - at, z, 'n')
        elif entry['edge'] == 'n':
            door(x + at, z, 'n')
        else:
            door(x, z + at, 'w')
    obj = plan['buildings']['canteen']
    door(obj['x'] * UNIT, (obj['y'] + .5 * obj['h']) * UNIT, 'w')
    stairs = plan['terrace']['stairs']
    for a, b in ((left, stairs['x0']), (stairs['x1'], right)):
        ink.line((*xy(a, edge), *xy(b, edge)), fill='#738167', width=4)
    for j in range(stairs['risers'] + 1):
        z = stairs['z0'] + (stairs['z1'] - stairs['z0']) * j / stairs['risers']
        ink.line((*xy(stairs['x0'], z), *xy(stairs['x1'], z)), fill='#405455', width=1)
    write((legend_x, 165), '↑  北', 23, ink_color)
    legend(265, '关卡出入口', ['①  北门', '②  西小门', '③  栖园门', '     三角形指向楼内入口'])
    ink.polygon([(legend_x, 452), (legend_x, 462), (legend_x + 10, 457)], fill=accent)
    write(xy(125, 253), '教学楼南路', 12, anchor='mm')
    write(xy(154, 270), '高台花园', 15, anchor='mm')
    legend(550, '楼间连接', ['A   行政楼 ⇄ 实验楼  ·  1–4F', 'B   实验楼 ⇄ 教学楼  ·  2F',
                           'C   实验楼 ⇄ 教学楼  ·  1F', '宿舍北翼、南翼共用东廊'])
    legend(830, '场地尺寸', ['外框  172 × 392 m', '篮球场  28 × 15 m',
                           '羽毛球场  13.4 × 6.1 m', '西侧环道围合三片篮球场'])
    legend(1120, '南部高台', ['平台标高  +1.60 m', '西北台阶  10 级 × 0.16 m',
                            '台阶平面  7 × 4 m'])
    ink.line((110, 1600, 110 + factor*20, 1600), fill=ink_color, width=5)
    write((110, 1610), '20 m', 17)
    image.save(OUTPUT, optimize=True)


if __name__ == '__main__':
    draw()
