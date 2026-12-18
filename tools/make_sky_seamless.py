#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""天空全景图接缝处理（离线工具，不参与游戏运行）。

背景：assets/images/sky/sky_<map>.jpg 是 2:1 等距柱状全景图，左右两边原本不是同一块内容，
贴到天空球上会在接缝处出现一条竖直硬边（旧版雾把天空整片盖住时不明显，
本版本恢复天空可见后就露出来了）。本脚本做「跨接缝高斯融合」：
先把接缝两侧的条带按环绕顺序拼成一条，再整条模糊——模糊因此是跨过接缝计算的，
贴回原图后接缝处天然连续，云层也不会出现双影。

用法
    python3 tools/make_sky_seamless.py
    （只依赖 Pillow；原图可从 git 历史恢复，正常只需运行一次）

参数
    BAND：接缝两侧各融合的像素宽度（默认 144，约占 3072 宽的 4.7%）。
"""

import os

from PIL import Image, ImageFilter

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SKY_DIR = os.path.join(ROOT, "assets", "images", "sky")
MAPS = ["grass", "snow", "volcano", "space"]
## 接缝两侧各融合的像素宽度。
BAND = 144


def blend_seam(path):
    img = Image.open(path).convert("RGB")
    w, h = img.size
    band = BAND
    # 1) 按环绕顺序拼出跨接缝的条带：列范围 [w-2b, w) + [0, 2b)
    strip = Image.new("RGB", (band * 4, h))
    strip.paste(img.crop((w - band * 2, 0, w, h)), (0, 0))
    strip.paste(img.crop((0, 0, band * 2, h)), (band * 2, 0))
    blur = strip.filter(ImageFilter.GaussianBlur(band * 0.55))
    # 2) 融合权重在接缝（条带中点）处最高，向两侧平滑衰减到 0
    out = img.copy()
    px = out.load()
    for sx in range(band * 4):
        d = abs(sx - band * 2) / float(band * 2)      # 0 = 接缝，1 = 边缘
        wgt = max(0.0, 1.0 - d)
        wgt = wgt * wgt * (3.0 - 2.0 * wgt)           # smoothstep
        if wgt <= 0.002:
            continue
        ix = (w - band * 2 + sx) % w
        for y in range(h):
            src = img.getpixel((ix, y))
            b = blur.getpixel((sx, y))
            px[ix, y] = tuple(int(src[i] * (1.0 - wgt) + b[i] * wgt) for i in range(3))
    return out


def main():
    for m in MAPS:
        path = os.path.join(SKY_DIR, "sky_%s.jpg" % m)
        if not os.path.exists(path):
            print("skip (missing):", path)
            continue
        out = blend_seam(path)
        out.save(path, "JPEG", quality=92, optimize=True)
        print("seam blended:", path, out.size)


if __name__ == "__main__":
    main()
