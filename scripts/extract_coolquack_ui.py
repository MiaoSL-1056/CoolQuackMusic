#!/usr/bin/env python3
"""从图三（UI 元素总表）裁出 CoolQuack 主题用的独立 PNG 素材。

用法：python3 scripts/extract_coolquack_ui.py /path/to/ui_sheet.jpg
输出：lib/assets/coolquack/*.png（透明背景，最大边约 230~260px）
"""
from __future__ import annotations

import sys
from collections import deque
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / 'lib/assets/coolquack'

# 图三实际像素坐标：四行元素 + 标签的范围。
ROWS = [(95, 292), (400, 606), (718, 946), (1044, 1262)]
COLS = [
    ['favorite', 'downloaded', 'recent', 'local', 'settings', 'search', 'more', 'playlist'],
    ['shuffle', 'repeat', 'add_playlist', 'download', 'share', 'delete', 'like', 'dislike'],
    ['cover_default', 'vinyl', 'cover_scenery', 'cover_gradient', 'cover_music', 'cover_night', 'cover_space', 'cover_nature'],
    ['play', 'pause', 'prev', 'next', 'volume', 'btn_like', 'btn_download', 'queue'],
]


def trim_white(img: Image.Image) -> Image.Image:
    """去掉四周纯白边。"""
    w, h = img.size
    px = img.load()

    def is_bg(x: int, y: int) -> bool:
        r, g, b = px[x, y][:3]
        return r >= 248 and g >= 248 and b >= 248

    left, top, right, bottom = w, h, 0, 0
    for y in range(h):
        for x in range(w):
            if not is_bg(x, y):
                if x < left:
                    left = x
                if x > right:
                    right = x
                if y < top:
                    top = y
                if y > bottom:
                    bottom = y
    if right < left:
        return img
    return img.crop((max(0, left - 3), max(0, top - 3), min(w, right + 4), min(h, bottom + 4)))


def make_transparent(img: Image.Image) -> Image.Image:
    """从四边洪泛去除与画布相连的纯白背景（保留鸭子米白身体/白色内部元素）。"""
    img = img.convert('RGBA')
    w, h = img.size
    px = img.load()
    seen = bytearray(w * h)
    q: deque[tuple[int, int]] = deque()
    for x in range(w):
        for y in (0, h - 1):
            q.append((x, y))
    for y in range(h):
        for x in (0, w - 1):
            q.append((x, y))

    def is_bg(x: int, y: int) -> bool:
        r, g, b, a = px[x, y]
        return a > 0 and r >= 253 and g >= 253 and b >= 253

    while q:
        x, y = q.popleft()
        idx = y * w + x
        if seen[idx]:
            continue
        if not is_bg(x, y):
            continue
        seen[idx] = 1
        px[x, y] = (0, 0, 0, 0)
        if x > 0:
            q.append((x - 1, y))
        if x < w - 1:
            q.append((x + 1, y))
        if y > 0:
            q.append((x, y - 1))
        if y < h - 1:
            q.append((x, y + 1))
    return img


def main() -> None:
    src = Image.open(sys.argv[1]).convert('RGB')
    OUT.mkdir(parents=True, exist_ok=True)
    # 每行 8 个元素的精确 x 范围（由投影分析得到，避免相邻元素的白边被带进来）。
    x_runs = [
        [(64, 264), (309, 503), (560, 751), (800, 995), (1070, 1255), (1316, 1489), (1561, 1743), (1800, 1991)],
        [(63, 254), (312, 503), (561, 749), (808, 987), (1075, 1244), (1326, 1479), (1554, 1743), (1808, 1985)],
        [(41, 283), (292, 526), (542, 768), (786, 1020), (1033, 1263), (1280, 1513), (1518, 1759), (1776, 2006)],
        [(56, 259), (307, 508), (555, 754), (801, 1002), (1046, 1247), (1292, 1497), (1541, 1744), (1787, 1993)],
    ]
    for row_idx, ((y0, y1), names, runs) in enumerate(zip(ROWS, COLS, x_runs)):
        for i, (name, (x0, x1)) in enumerate(zip(names, runs)):
            crop = src.crop((x0, y0, x1 + 1, y1))
            crop = trim_white(crop)
            # 第三行是整张方形封面（鸭子白色身体可能贴边），只保留白色圆角，
            # 不抠透明：App 侧用圆角/圆形 Clip 裁切即可。
            crop = crop.convert('RGBA') if row_idx == 2 else make_transparent(crop)
            # 限制最大边，控制包体；图标足够 2x~3x 屏使用。
            max_side = 320
            if max(crop.size) > max_side:
                scale = max_side / max(crop.size)
                crop = crop.resize(
                    (int(crop.size[0] * scale), int(crop.size[1] * scale)),
                    Image.LANCZOS,
                )
            crop.save(OUT / f'{name}.png', 'PNG', optimize=True)
            print(f'{name}.png {crop.size}')
    # 图二 = 默认唱片/封面图，放同目录，供 Artwork 占位与主题使用。
    default_cover = Image.open(ROOT.parent / 'imgs/default_cover.jpg')
    # 上游调用时图片可能不在仓库内：允许通过第二个参数指定图二。
    if len(sys.argv) > 2:
        default_cover = Image.open(sys.argv[2])
    default_cover = default_cover.convert('RGB').resize((1024, 1024), Image.LANCZOS)
    default_cover.save(OUT / 'default_cover.jpg', 'JPEG', quality=90, optimize=True)
    print('default_cover.jpg 1024x1024')


if __name__ == '__main__':
    main()
