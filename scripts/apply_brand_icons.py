#!/usr/bin/env python3
"""把图一（应用图标）灌进所有平台的图标资源，可选把图二放进应用内默认占位图。

用法（在仓库根目录执行）：
  python3 scripts/apply_brand_icons.py /path/to/icon1.png
  python3 scripts/apply_brand_icons.py /path/to/icon1.png --icon2 /path/to/icon2.png
  python3 scripts/apply_brand_icons.py /path/to/icon1.png --bg 6399FC

说明：
- 图一会中心裁成正方形，然后生成 Android 传统图标 / 自适应图标、iOS、
  macOS、Linux、Windows、Web、关于页 Logo、README Logo（docs/logo.png）。
- 自适应图标：若图一自带不透明背景，整张作为 background；若带透明区域，
  则把图一缩进安全区做 foreground，background 用 --bg 纯色。
- 图二（应用内无封面时的默认占位图）输出到 lib/assets/default_artwork.png，
  代码侧使用该资产；仍需在 pubspec.yaml 的 assets 里声明（见 README 的说明）。
"""
from __future__ import annotations

import argparse
import math
from pathlib import Path

from PIL import Image, ImageDraw, ImageOps

ROOT = Path(__file__).resolve().parent.parent


def parse_hex(color: str) -> tuple[int, int, int]:
    color = color.lstrip('#')
    if len(color) == 3:
        color = ''.join(c * 2 for c in color)
    return tuple(int(color[i:i + 2], 16) for i in (0, 2, 4))


def square(img: Image.Image) -> Image.Image:
    """中心裁成正方形（透明区域保留）。"""
    img = img.convert('RGBA')
    w, h = img.size
    side = min(w, h)
    left = (w - side) // 2
    top = (h - side) // 2
    return img.crop((left, top, left + side, top + side))


def is_opaque(img: Image.Image) -> bool:
    """四角与边缘是否都不透明（用于判断图一是否自带完整背景）。"""
    img = img.convert('RGBA')
    w, h = img.size
    corners = [img.getpixel((0, 0)), img.getpixel((w - 1, 0)),
               img.getpixel((0, h - 1)), img.getpixel((w - 1, h - 1))]
    if any(px[3] < 250 for px in corners):
        return False
    # 边缘一圈取样，有透明就按“透明 Logo”处理。
    step = max(1, w // 24)
    for x in range(0, w, step):
        if img.getpixel((x, 0))[3] < 250 or img.getpixel((x, h - 1))[3] < 250:
            return False
    for y in range(0, h, step):
        if img.getpixel((0, y))[3] < 250 or img.getpixel((w - 1, y))[3] < 250:
            return False
    return True


def flatten(img: Image.Image, bg: tuple[int, int, int]) -> Image.Image:
    img = img.convert('RGBA')
    canvas = Image.new('RGBA', img.size, (*bg, 255))
    canvas.alpha_composite(img)
    return canvas


def resize(img: Image.Image, size: int) -> Image.Image:
    return img.resize((size, size), Image.LANCZOS)


def circular(img: Image.Image) -> Image.Image:
    img = img.convert('RGBA')
    size = img.size[0]
    mask = Image.new('L', (size, size), 0)
    ImageDraw.Draw(mask).ellipse((0, 0, size - 1, size - 1), fill=255)
    out = Image.new('RGBA', (size, size), (0, 0, 0, 0))
    out.paste(img, (0, 0), mask)
    return out


def save_png(img: Image.Image, path: Path, size: int | None = None) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    out = resize(img, size) if size else img
    out.save(path, 'PNG', optimize=True)


def save_ico(img: Image.Image, path: Path) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    sizes = [16, 24, 32, 48, 64, 128, 256]
    img.save(path, format='ICO', sizes=[(s, s) for s in sizes])


def make_adaptive(img: Image.Image, bg: tuple[int, int, int]) -> tuple[Image.Image, Image.Image, Image.Image]:
    """返回 (background, foreground, monochrome) 的 432px 基准图。

    图一是带纯色背景的完整头像；直接把它铺成 adaptive background 会被
    launcher 裁掉四边 18dp，因此统一改为：背景取图一角落主色（或 --bg），
    前景把整张图按 66/108 安全区缩放居中，保证完整图案都在。
    """
    base = Image.new('RGBA', (432, 432), (0, 0, 0, 0))
    if is_opaque(img):
        # 取四个角的平均色作为自适应背景，让图一的纯色底和背景无缝衔接。
        w, h = img.size
        # 图一的鸭子身体可能压到某个角，不能直接平均；取四角里出现最多的颜色。
        corners = [img.getpixel((0, 0))[:3], img.getpixel((w - 1, 0))[:3],
                   img.getpixel((0, h - 1))[:3], img.getpixel((w - 1, h - 1))[:3]]
        bg = max(set(corners), key=corners.count)
    background = Image.new('RGBA', (432, 432), (*bg, 255))
    # 可见遮罩是 72/108，正好用可见区尺寸，避免图一四周露出蓝边
    # （62% 安全区会在图一底边露出 2.5dp 蓝线，看起来像把鸭子切断）。
    inner = int(432 * 72 / 108)
    logo = resize(img, inner)
    foreground = base.copy()
    offset = (432 - inner) // 2
    foreground.alpha_composite(logo, (offset, offset))
    # monochrome：不透明图一没有 alpha 可用，用「与背景色差」抠出鸭子剪影，
    # 避免主题图标变成一整块白色方块；透明图仍用自身 alpha。
    if is_opaque(img):
        mask = Image.new('L', (inner, inner), 0)
        src = logo.convert('RGB')
        mp = mask.load()
        sp = src.load()
        for yy in range(inner):
            for xx in range(inner):
                r, g, b = sp[xx, yy]
                if max(abs(r - bg[0]), abs(g - bg[1]), abs(b - bg[2])) > 38:
                    mp[xx, yy] = 255
    else:
        mask = logo.getchannel('A')
    mono_logo = Image.new('RGBA', (inner, inner), (255, 255, 255, 255))
    mono_logo.putalpha(mask)
    monochrome = Image.new('RGBA', (432, 432), (0, 0, 0, 0))
    monochrome.alpha_composite(mono_logo, (offset, offset))
    return background, foreground, monochrome


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument('icon1', help='图一：应用图标（任意比例，自动中心裁方）')
    ap.add_argument('--icon2', help='图二：应用内无封面时的默认占位图')
    ap.add_argument('--bg', default='6399FC', help='透明图一的自适应背景色（默认 6399FC）')
    args = ap.parse_args()

    bg = parse_hex(args.bg)
    raw = square(Image.open(args.icon1))
    icon = raw  # 保留透明
    icon_opaque = flatten(icon, bg)

    # ---- 关于页 / README ----
    save_png(icon, ROOT / 'docs/logo.png', 512)
    save_png(icon_opaque, ROOT / 'lib/assets/logo_light.png', 512)
    save_png(icon_opaque, ROOT / 'lib/assets/logo_dark.png', 512)

    # ---- Android 传统 + 自适应 ----
    res = ROOT / 'android/app/src/main/res'
    densities = {
        'mdpi': 48, 'hdpi': 72, 'xhdpi': 96, 'xxhdpi': 144, 'xxxhdpi': 192,
    }
    background, foreground, monochrome = make_adaptive(icon, bg)
    for name, size in densities.items():
        d = res / f'mipmap-{name}'
        save_png(icon_opaque, d / 'ic_launcher.png', size)
        save_png(circular(icon_opaque), d / 'ic_launcher_round.png', size)
        ad = int(round(size * 108 / 48))
        save_png(background, d / 'ic_launcher_background.png', ad)
        save_png(background, d / 'ic_launcher_adaptive_back.png', ad)
        save_png(foreground, d / 'ic_launcher_foreground.png', ad)
        save_png(monochrome, d / 'ic_launcher_monochrome.png', ad)

    # ---- iOS ----
    for p in sorted((ROOT / 'ios/Runner/Assets.xcassets/AppIcon.appiconset').glob('*.png')):
        im = Image.open(p)
        flat = flatten(icon, bg)  # iOS 图标不允许透明
        save_png(flat, p, im.size[0])

    # ---- macOS ----
    for p in sorted((ROOT / 'macos/Runner/Assets.xcassets/AppIcon.appiconset').glob('*.png')):
        im = Image.open(p)
        save_png(icon_opaque, p, im.size[0])

    # ---- Linux ----
    for p in sorted((ROOT / 'linux/runner/resources').glob('app_icon_*.png')):
        im = Image.open(p)
        save_png(icon_opaque, p, im.size[0])

    # ---- Windows / 内置 ICO ----
    save_ico(icon_opaque, ROOT / 'windows/runner/resources/app_icon.ico')
    save_ico(icon_opaque, ROOT / 'lib/assets/app_icon.ico')

    # ---- Web ----
    save_png(icon_opaque, ROOT / 'web/favicon.png', 192)
    save_ico(icon_opaque, ROOT / 'web/favicon.ico')
    save_png(icon_opaque, ROOT / 'web/icons/Icon-192.png', 192)
    save_png(icon_opaque, ROOT / 'web/icons/Icon-512.png', 512)
    # maskable：内容缩到 80% 安全区，背景用主题色。
    for size in (192, 512):
        canvas = Image.new('RGBA', (size, size), (*bg, 255))
        inner = int(size * 0.8)
        canvas.alpha_composite(resize(icon, inner), ((size - inner) // 2, (size - inner) // 2))
        save_png(canvas, ROOT / f'web/icons/Icon-maskable-{size}.png')

    # ---- 图二：应用内默认占位图 ----
    if args.icon2:
        art = Image.open(args.icon2).convert('RGBA')
        art.thumbnail((512, 512), Image.LANCZOS)
        out = ROOT / 'lib/assets/default_artwork.png'
        out.parent.mkdir(parents=True, exist_ok=True)
        art.save(out, 'PNG', optimize=True)
        print(f'written {out} ({art.size[0]}x{art.size[1]})')

    print('done: icon1 ->', args.icon1, '; bg =', args.bg)


if __name__ == '__main__':
    main()
