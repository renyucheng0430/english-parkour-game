#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""跑酷地图背景分层素材生成器（离线工具，不参与游戏运行）。

用途
    world/BackgroundBuilder.gd 会把下面这些贴图贴到环绕玩家的圆柱「背景环带」上，
    做出远/中/近三层无缝视差背景。贴图全部由本脚本按固定随机种子生成，
    结果可复现；修改样式后重新执行即可覆盖同名文件。

用法
    python3 tools/gen_background_assets.py
    （只依赖 Pillow：pip install pillow）

输出（assets/images/background/，命名沿用仓库 <类型>_<地图id>[_<变体>] 规范）
    ridge_<map>_a.png / ridge_<map>_b.png   1024x256 RGBA 山脊剪影（灰度，运行时按层染色）
    cloud_a.png / cloud_b.png               1024x256 RGBA 云带（白色，运行时染色）
    aurora_band.png                         1024x256 RGBA 极光带（青紫，加色混合）
    nebula_band.png                         1024x256 RGBA 星云带（紫蓝，加色混合）
    horizon_gradient.png                    16x256  RGBA 地平线雾带竖向渐变（白色，运行时染色）

约定
    * 除了山脊 <map> 以外，其余贴图跨地图共用，靠 albedo_color 染色区分主题。
    * 所有贴图左右可无缝平铺（圆柱环带按 uv1_scale.x 整数重复）。
    * 山脊贴图底部填满到画布底边，避免环带下方漏出天空。
"""

import math
import os
import random

from PIL import Image

OUT_DIR = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))),
                       "assets", "images", "background")

W = 1024
H = 256
TAU = math.pi * 2.0


def _ensure_dir():
    os.makedirs(OUT_DIR, exist_ok=True)


def _save(img, name):
    path = os.path.join(OUT_DIR, name)
    img.save(path, "PNG", optimize=True)
    print("wrote", path, img.size)


def _hash01(x, y, seed):
    """稳定哈希噪声（不依赖 numpy，保证跨平台复现）。"""
    n = (x * 374761393 + y * 668265263 + seed * 1442695040888963407) & 0xFFFFFFFF
    n = (n ^ (n >> 13)) * 1274126177 & 0xFFFFFFFF
    return ((n ^ (n >> 16)) & 0xFFFF) / 65535.0


def _value_noise_1d(width, freq, seed):
    """可无缝循环的一维值噪声（首尾自动接上），返回 [-1, 1]。"""
    rnd = random.Random(seed)
    pts = [rnd.uniform(-1.0, 1.0) for _ in range(freq)]
    out = []
    for x in range(width):
        t = float(x) / float(width) * freq
        i = int(t) % freq
        f = t - int(t)
        f = f * f * (3.0 - 2.0 * f)          # smoothstep
        a = pts[i]
        b = pts[(i + 1) % freq]
        out.append(a + (b - a) * f)
    return out


def _ridge_profile(kind, seed, base_y, amp):
    """返回 1024 个采样点组成的山脊轮廓高度（像素坐标，越小越高）。

    多倍频值噪声叠加成山形，再按主题调整锐度：
      grass 平缓丘陵；snow 尖锐雪峰；volcano 锯齿火山群。
    """
    octaves = [(2, 1.0), (4, 0.55), (8, 0.32), (16, 0.16), (32, 0.07)]
    acc = [0.0] * W
    total = 0.0
    for i, (freq, weight) in enumerate(octaves):
        layer = _value_noise_1d(W, freq, seed + i * 131)
        for x in range(W):
            acc[x] += layer[x] * weight
        total += weight
    peak = max(1e-6, max(abs(a / total) for a in acc))
    prof = []
    for x in range(W):
        v = (acc[x] / total) / peak          # 归一化到 [-1, 1]，保证轮廓起伏用满振幅
        if kind == "snow":
            v = v * 0.70 + math.copysign(abs(v) ** 0.55, v) * 0.45
        elif kind == "volcano":
            # 脊状噪声：abs 折返让轮廓变成尖利火山群
            ridge = 1.0 - abs(v)
            v = max(-1.0, min(1.0, (2.0 * (ridge ** 0.7) - 1.0) * 1.25))
        else:
            v = v * 0.95
        v = max(-1.0, min(1.0, v))
        prof.append(int(base_y - amp * (0.5 + 0.5 * v)))
    return prof


def _fill_ridge(img, prof, top_val, bottom_val, seed, snow_cap=0):
    """填充山体。底部 22% 做 alpha 渐隐：贴到环带上后与地平线雾带自然融合，
    不会在山脚出现一条"石头被切断"的硬边。"""
    px = img.load()
    for x in range(W):
        top = max(0, min(H - 1, prof[x]))
        for y in range(top, H):
            t = float(y - top) / float(max(1, H - top))
            v = top_val * (1.0 - t) + bottom_val * t
            v += (_hash01(x, y, seed) - 0.5) * 0.035
            if snow_cap and y - top < snow_cap:
                v = max(v, 0.93)
            c = int(max(0.0, min(1.0, v)) * 255)
            fade = 1.0
            if y > H * 0.78:
                fade = max(0.0, (H - y) / (H * 0.22))
            px[x, y] = (c, c, c, int(255 * fade))


def make_ridge(kind, variant, seed):
    img = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    # 远脊（更高、更亮）与近脊（更低、更暗）画在同一张图里，增加图内层次
    far = _ridge_profile(kind, seed + 17, H * 0.62, H * 0.42)
    near = _ridge_profile(kind, seed + 91, H * 0.84, H * 0.30)
    if kind == "snow":
        # 雪地：整体亮度提高，靠染色压成蓝白；顶部留更亮的雪帽
        _fill_ridge(img, far, 0.92, 0.80, seed + 3)
        _fill_ridge(img, near, 0.78, 0.60, seed + 5, snow_cap=12)
    else:
        _fill_ridge(img, far, 0.74, 0.58, seed + 3)
        _fill_ridge(img, near, 0.48, 0.26, seed + 5)
    if kind == "snow":
        # 雪线：远脊顶部也压一层亮边，读起来像远处雪峰
        px = img.load()
        for x in range(W):
            top = max(0, min(H - 1, far[x]))
            for y in range(top, min(H, top + 4)):
                px[x, y] = (240, 240, 240, 255)
    _save(img, "ridge_%s_%s.png" % (kind, variant))


def make_space_rocks(seed, name):
    """星际专用：漂浮碎岩带（不落地），配合星云带做中景。"""
    rnd = random.Random(seed)
    img = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    px = img.load()
    for _ in range(14):
        cx = rnd.uniform(0.0, W)
        cy = rnd.uniform(H * 0.34, H * 0.86)
        rx = rnd.uniform(26.0, 78.0)
        ry = rx * rnd.uniform(0.55, 0.95)
        base = rnd.uniform(0.26, 0.50)
        lobes = [rnd.uniform(0.72, 1.15) for _ in range(7)]
        for dx in range(int(-rx) - 1, int(rx) + 2):
            for dy in range(int(-ry) - 1, int(ry) + 2):
                ang = math.atan2(dy / ry, dx / rx)
                idx = int((ang + math.pi) / TAU * len(lobes)) % len(lobes)
                wobble = lobes[idx]
                nx = dx / (rx * wobble)
                ny = dy / (ry * wobble)
                d = nx * nx + ny * ny
                if d > 1.0:
                    continue
                # 上亮下暗，像被远处恒星侧照
                shade = base - ny * 0.12 + (_hash01(int(cx) + dx, int(cy) + dy, seed) - 0.5) * 0.06
                c = int(max(0.0, min(1.0, shade)) * 255)
                x = int(cx + dx) % W
                y = int(cy + dy)
                if 0 <= y < H:
                    px[x, y] = (c, c, c, 255)
    _save(img, name)


def make_clouds(seed, name, clusters=1):
    """单朵蓬松大云（四周留透明边），给天空 billboard 贴片用：
    每片贴片画一整朵云，相邻贴片互相重叠，就不会出现被贴片边框切断的直角云。"""
    rnd = random.Random(seed)
    img = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    px = img.load()
    slot = float(W) / float(clusters)
    for c in range(clusters):
        cx = slot * (c + 0.5)
        cy = H * 0.52
        main_r = H * 0.30
        for _l in range(9):
            rx = main_r * rnd.uniform(1.0, 2.2)
            ry = rx * rnd.uniform(0.42, 0.62)
            ox = rnd.uniform(-main_r * 1.4, main_r * 1.4)
            oy = rnd.uniform(-main_r * 0.45, main_r * 0.30)
            strength = rnd.uniform(0.45, 0.85)
            for dx in range(int(-rx) - 1, int(rx) + 2):
                for dy in range(int(-ry) - 1, int(ry) + 2):
                    nx = dx / rx
                    ny = dy / ry
                    d = nx * nx + ny * ny
                    if d > 1.0:
                        continue
                    a = (1.0 - d) ** 1.4 * strength
                    x = int(cx + ox + dx)
                    y = int(cy + oy + dy)
                    if not (0 <= x < W and 0 <= y < H):
                        continue
                    r, g, b, old = px[x, y]
                    na = min(1.0, old / 255.0 + a)
                    px[x, y] = (255, 255, 255, int(na * 255))
    _apply_soft_edges(px)
    _save(img, name)


def _apply_soft_edges(px, margin=0.16):
    """四周 alpha 渐隐：贴片边缘不会出现硬切线。"""
    for y in range(H):
        fy = 1.0
        if y < H * margin:
            fy = y / (H * margin)
        elif y > H * (1.0 - margin):
            fy = (H - y) / (H * margin)
        for x in range(W):
            fx = 1.0
            if x < W * margin:
                fx = x / (W * margin)
            elif x > W * (1.0 - margin):
                fx = (W - x) / (W * margin)
            r, g, b, a = px[x, y]
            px[x, y] = (r, g, b, int(a * fy * fx))


def make_aurora(seed):
    rnd = random.Random(seed)
    img = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    px = img.load()
    strands = []
    for i in range(7):
        base = rnd.uniform(H * 0.25, H * 0.70)
        amp = rnd.uniform(6.0, 22.0)
        freq = rnd.uniform(1.0, 3.0)
        phase = rnd.uniform(0.0, TAU)
        width = rnd.uniform(0.05, 0.14)
        tint = (0.35, 0.95, 0.85) if i % 2 == 0 else (0.55, 0.55, 1.0)
        strands.append((base, amp, freq, phase, width, tint))
    for x in range(W):
        u = float(x) / float(W)
        for y in range(H):
            t = float(y) / float(H)
            r = g = b = 0.0
            a = 0.0
            for base, amp, freq, phase, width, tint in strands:
                center = base + math.sin(u * TAU * freq + phase) * amp
                d = abs(y - center) / (H * width)
                v = math.exp(-d * d * 2.0)
                if v <= 0.001:
                    continue
                # 竖向条纹：沿着极光柱上下衰减
                vlen = math.exp(-((t - 0.50) ** 2) / 0.13)
                v *= vlen
                r += tint[0] * v
                g += tint[1] * v
                b += tint[2] * v
                a = max(a, v)
            if a > 0.004:
                px[x, y] = (int(min(1.0, r) * 255), int(min(1.0, g) * 255),
                            int(min(1.0, b) * 255), int(min(1.0, a * 0.9) * 255))
    _apply_soft_edges(px, 0.10)
    _save(img, "aurora_band.png")


def make_nebula(seed):
    rnd = random.Random(seed)
    img = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    px = img.load()
    for _ in range(14):
        cx = rnd.uniform(0.0, W)
        cy = rnd.uniform(H * 0.25, H * 0.80)
        rx = rnd.uniform(90.0, 200.0)
        ry = rx * rnd.uniform(0.18, 0.40)
        col = (rnd.uniform(0.35, 0.75), rnd.uniform(0.20, 0.55), rnd.uniform(0.75, 1.0))
        strength = rnd.uniform(0.18, 0.42)
        for dx in range(int(-rx) - 1, int(rx) + 2):
            for dy in range(int(-ry) - 1, int(ry) + 2):
                nx = dx / rx
                ny = dy / ry
                d = nx * nx + ny * ny
                if d > 1.0:
                    continue
                a = (1.0 - d) ** 2.0 * strength
                x = int(cx + dx) % W
                y = int(cy + dy)
                if not (0 <= y < H):
                    continue
                r, g, b, old = px[x, y]
                na = min(1.0, old / 255.0 + a)
                px[x, y] = (int(min(1.0, r / 255.0 + col[0] * a / max(a, 1e-4) * a) * 255),
                            int(min(1.0, g / 255.0 + col[1] * a) * 255),
                            int(min(1.0, b / 255.0 + col[2] * a) * 255),
                            int(na * 255))
    # 星点
    for _ in range(160):
        x = rnd.randrange(W)
        y = rnd.randrange(H)
        c = rnd.choice([(255, 255, 255), (210, 225, 255), (255, 235, 210)])
        px[x, y] = (c[0], c[1], c[2], rnd.randint(120, 255))
    _apply_soft_edges(px, 0.10)
    _save(img, "nebula_band.png")


def make_horizon_gradient():
    """地平线雾带：主体不透明（当作远处的雾面地面），仅顶端 12% 与底端 8% 做 alpha 渐隐，
    这样接天空的一侧不会有硬边，另一侧在画面外，也无需关心贴图上下朝向。"""
    img = Image.new("RGBA", (16, 256), (0, 0, 0, 0))
    px = img.load()
    for y in range(256):
        t = float(y) / 255.0
        a = 1.0
        if t > 0.88:
            a = max(0.0, (1.0 - t) / 0.12)
        elif t < 0.08:
            a = t / 0.08
        for x in range(16):
            px[x, y] = (255, 255, 255, int(a * 255))
    _save(img, "horizon_gradient.png")


def main():
    _ensure_dir()
    make_ridge("grass", "a", 1001)
    make_ridge("grass", "b", 2002)
    make_ridge("snow", "a", 3003)
    make_ridge("snow", "b", 4004)
    make_ridge("volcano", "a", 5005)
    make_ridge("volcano", "b", 6006)
    make_space_rocks(7007, "ridge_space_a.png")
    make_space_rocks(8008, "ridge_space_b.png")
    make_clouds(9009, "cloud_a.png", clusters=1)
    make_clouds(9010, "cloud_b.png", clusters=2)
    make_aurora(11011)
    make_nebula(12012)
    make_horizon_gradient()


if __name__ == "__main__":
    main()
