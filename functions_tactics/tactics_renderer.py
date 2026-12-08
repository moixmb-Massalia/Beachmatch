# -*- coding: utf-8 -*-
"""
BeachMatch Pro Broadcast 3D Renderer (720x1280 @ 24fps, Parallel Cloud Run Engine).
Adapts the series12 3D arena aesthetic (stadium, floodlights, JAT table, BEACHMATCH boards,
textured 3D sand, net occlusion 1m80/1m70, 3D athletes, parabolic ball & floor zones,
glassmorphic HUD, karaoke subtitles, 3 Golden Rules synthesis, QR outro) for fast dynamic
per-match generation.
"""

from concurrent.futures import ProcessPoolExecutor
import json
import math
import os
import subprocess
import time
import cv2
import imageio_ffmpeg
import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont
import qrcode

from tactics_ai import LOCALES, strip_accents

W, H = 720, 1280
FPS = 24
SCALE = 2.0 / 3.0  # Relative to 1080x1920 master coordinates

# Safe Zone Layout (720x1280)
PANEL_X0, PANEL_Y0 = 28, 210
PANEL_X1, PANEL_Y1 = 692, 992
VP_X0, VP_Y0 = 38, 254
VP_X1, VP_Y1 = 682, 980
VP_W, VP_H = VP_X1 - VP_X0, VP_Y1 - VP_Y0  # 644 x 726

SUB_X0, SUB_Y0 = 28, 1006
SUB_X1, SUB_Y1 = 692, 1130

TEX_PX_M = 60.0
TEX_W = int(16.0 * TEX_PX_M)
TEX_H = int(24.0 * TEX_PX_M)

MODULE_DIR = os.path.dirname(os.path.abspath(__file__))
FONTS_DIR = os.path.join(MODULE_DIR, "fonts")
ASSETS_DIR = os.path.join(MODULE_DIR, "assets")


def _load_font(filename, size):
    candidates = [
        os.path.join(FONTS_DIR, filename),
        os.path.join(r"C:\Windows\Fonts", filename),
        "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf",
        "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf",
    ]
    for path in candidates:
        if os.path.exists(path):
            try:
                return ImageFont.truetype(path, size)
            except Exception:
                continue
    return ImageFont.load_default()


F_BRAND = _load_font("seguibl.ttf", 17)
F_BADGE = _load_font("segoeuib.ttf", 13)
F_TITLE = _load_font("seguibl.ttf", 27)
F_PILL = _load_font("segoeuib.ttf", 14)
F_BOARD_H = _load_font("seguibl.ttf", 18)
F_NOTE_B = _load_font("segoeuib.ttf", 14)
F_NOTE_S = _load_font("seguisb.ttf", 12)
F_CARD_T = _load_font("seguibl.ttf", 19)
F_CARD_B = _load_font("seguisb.ttf", 15)
F_SUB = _load_font("seguibl.ttf", 23)
F_FOOTER = _load_font("seguisb.ttf", 13)
F_OUTRO_H = _load_font("seguibl.ttf", 36)
F_OUTRO_S = _load_font("segoeuib.ttf", 17)
F_OUTRO_B = _load_font("seguisb.ttf", 15)
F_TAG = _load_font("seguibl.ttf", 14)
F_HUD = _load_font("segoeuib.ttf", 11)
F_TACTIQUE = _load_font("segoeuib.ttf", 11)
F_NET_TAG = _load_font("segoeuib.ttf", 10)

WHITE = (255, 255, 255)
SLATE_900 = (15, 23, 42)
GOLD = (245, 158, 11)
GOLD_BRIGHT = (250, 204, 21)
EMERALD = (16, 185, 129)
EMERALD_L = (52, 211, 153)
CORAL = (225, 29, 72)
CORAL_L = (251, 113, 133)
SKY = (14, 165, 233)
SKY_L = (56, 189, 248)
ROSE = (236, 72, 153)
ROSE_L = (244, 114, 182)

COLOR_BY_NAME = {
    "gold": GOLD_BRIGHT,
    "sky": SKY_L,
    "emerald": EMERALD_L,
    "coral": CORAL_L,
}

THEMES_BY_CAT = {
    "dh": {
        "bg_top": (5, 12, 26), "bg_bot": (11, 27, 56),
        "accent1": SKY, "accent1_l": SKY_L, "accent2": GOLD,
        "team_col": SKY, "adv_col": CORAL,
        "net_m": 1.80, "net_str": "1m80", "arena_style": "golden",
    },
    "dd": {
        "bg_top": (18, 8, 28), "bg_bot": (40, 14, 46),
        "accent1": ROSE, "accent1_l": ROSE_L, "accent2": GOLD,
        "team_col": ROSE, "adv_col": CORAL,
        "net_m": 1.70, "net_str": "1m70", "arena_style": "sunny",
    },
    "dx": {
        "bg_top": (5, 22, 20), "bg_bot": (10, 42, 38),
        "accent1": EMERALD, "accent1_l": EMERALD_L, "accent2": GOLD,
        "team_col": EMERALD, "adv_col": CORAL,
        "net_m": 1.70, "net_str": "1m70", "arena_style": "night",
    },
}


def clamp01(x):
    return max(0.0, min(1.0, float(x)))


def ease_out_cubic(x):
    x = clamp01(x)
    return 1.0 - (1.0 - x) ** 3


def ease_in_out_cubic(x):
    x = clamp01(x)
    return 4.0 * x ** 3 if x < 0.5 else 1.0 - ((-2.0 * x + 2.0) ** 3) / 2.0


def ease_out_back(x):
    x = clamp01(x)
    c1, c3 = 1.70158, 2.70158
    return 1.0 + c3 * ((x - 1.0) ** 3) + c1 * ((x - 1.0) ** 2)


def lerp(a, b, t):
    return a + (b - a) * float(t)


def prog_between(t, t0, t1):
    return clamp01((t - t0) / max(1e-6, t1 - t0))


def w2tex(x_m, y_m):
    return ((x_m + 8.0) * TEX_PX_M, (12.0 - y_m) * TEX_PX_M)


def rounded_mask(size, radius):
    m = Image.new("L", size, 0)
    ImageDraw.Draw(m).rounded_rectangle([0, 0, size[0] - 1, size[1] - 1], radius=radius, fill=255)
    return m


def rounded_icon(icon_rgba, size, radius=None):
    im = icon_rgba.resize((size, size), Image.LANCZOS).convert("RGBA")
    r = int(size * 0.24) if radius is None else radius
    out = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    out.paste(im, (0, 0), rounded_mask((size, size), r))
    return out


def draw_vector_check(draw, cx, cy, size, color, width=4):
    draw.line([(cx - size * 0.48, cy + size * 0.04), (cx - size * 0.12, cy + size * 0.42), (cx + size * 0.52, cy - size * 0.36)], fill=color, width=width, joint="curve")


def build_backdrop(theme):
    top_c, bot_c = theme["bg_top"], theme["bg_bot"]
    img = Image.new("RGBA", (W, H), top_c + (255,))
    d = ImageDraw.Draw(img)
    for y in range(0, H, 4):
        f = y / float(H)
        d.rectangle([0, y, W, min(H, y + 4)], fill=tuple(int(lerp(top_c[i], bot_c[i], f)) for i in range(3)) + (255,))
    bokeh = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    bd = ImageDraw.Draw(bokeh)
    acc1, acc2 = theme["accent1"], theme["accent2"]
    bd.ellipse([-105, -55, 415, 455], fill=acc1 + (92,))
    bd.ellipse([320, 95, 840, 625], fill=acc2 + (74,))
    bd.ellipse([-80, 640, 425, 1160], fill=acc2 + (62,))
    bd.ellipse([295, 815, 825, 1345], fill=acc1 + (74,))
    return Image.alpha_composite(img, bokeh.filter(ImageFilter.GaussianBlur(62)))


def add_frosted_panel(base_rgba, blurred_bg, box, radius, accent_rgb, tint_top=40, tint_bot=15, left_bar=False):
    x0, y0, x1, y1 = box
    w, h = x1 - x0, y1 - y0
    sh = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    ImageDraw.Draw(sh).rounded_rectangle([x0 + 3, y0 + 8, x1 + 3, y1 + 11], radius=radius, fill=(2, 6, 18, 150))
    out = Image.alpha_composite(base_rgba, sh.filter(ImageFilter.GaussianBlur(12)))

    crop_blur = blurred_bg.crop((x0, y0, x1, y1)).convert("RGBA")
    frost = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    fd = ImageDraw.Draw(frost)
    for yy in range(0, h, 4):
        a = int(lerp(tint_top, tint_bot, yy / float(max(1, h))))
        fd.rectangle([0, yy, w, min(h, yy + 4)], fill=(235, 244, 255, a))
    fd.rectangle([0, 0, w, h], fill=(8, 17, 34, 92))
    fd.polygon([(0, 0), (int(w * 0.72), 0), (int(w * 0.28), int(h * 0.34)), (0, int(h * 0.20))], fill=(255, 255, 255, 22))
    glass_patch = Image.alpha_composite(crop_blur, frost)

    panel_layer = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    panel_layer.paste(glass_patch, (x0, y0), rounded_mask((w, h), radius))
    pd = ImageDraw.Draw(panel_layer)
    pd.rounded_rectangle([x0, y0, x1, y1], radius=radius, outline=(255, 255, 255, 96), width=2)
    pd.rounded_rectangle([x0 + 2, y0 + 2, x1 - 2, y1 - 2], radius=max(4, radius - 2), outline=accent_rgb + (62,), width=1)
    if left_bar:
        pd.rounded_rectangle([x0 + 2, y0 + 14, x0 + 7, y1 - 14], radius=3, fill=accent_rgb + (245,))
    return Image.alpha_composite(out, panel_layer)


def build_stage_cache(bg_base, theme):
    blurred = bg_base.filter(ImageFilter.GaussianBlur(18))
    stage = add_frosted_panel(bg_base, blurred, (PANEL_X0, PANEL_Y0, PANEL_X1, PANEL_Y1), 22, theme["accent1"], 40, 14, False)
    stage_sub = add_frosted_panel(stage, blurred, (SUB_X0, SUB_Y0, SUB_X1, SUB_Y1), 16, theme["accent1"], 28, 12, True)
    vp_mask = rounded_mask((VP_W, VP_H), 16)
    return stage_sub, blurred, vp_mask


def build_sand_texture_3d():
    rng = np.random.default_rng(202633)
    low = rng.normal(0.0, 1.0, (72, 48)).astype(np.float32)
    low_u8 = ((low - low.min()) / (low.max() - low.min() + 1e-6) * 255).astype(np.uint8)
    waves = cv2.resize(low_u8, (TEX_W, TEX_H), interpolation=cv2.INTER_CUBIC).astype(np.float32) / 255.0 - 0.5
    grain = rng.normal(0.0, 4.2, (TEX_H, TEX_W)).astype(np.float32)
    sparkle = (rng.random((TEX_H, TEX_W)) > 0.992).astype(np.float32) * 14.0

    yy = np.linspace(0.0, 1.0, TEX_H, dtype=np.float32)[:, None]
    xx = np.linspace(0.0, 1.0, TEX_W, dtype=np.float32)[None, :]
    xm, ym = xx * 16.0 - 8.0, 12.0 - yy * 24.0
    in_c = ((np.abs(xm) <= 4.0) & (np.abs(ym) <= 8.0)).astype(np.float32)
    sun = 1.0 - (0.5 * yy + 0.4 * xx)

    r = 198.0 + 18.0 * in_c + 28.0 * sun + 15.0 * waves + grain + sparkle
    g = 156.0 + 16.0 * in_c + 25.0 * sun + 13.0 * waves + grain * 0.9 + sparkle * 0.85
    b = 98.0 + 12.0 * in_c + 21.0 * sun + 10.0 * waves + grain * 0.75 + sparkle * 0.65

    net_sh = np.exp(-((ym + 0.32) / 0.38) ** 2) * (np.abs(xm) <= 4.4)
    r -= 34.0 * net_sh
    g -= 30.0 * net_sh
    b -= 22.0 * net_sh

    edge_y = np.clip((12.0 - np.abs(ym)) / 0.75, 0.0, 1.0)
    edge_x = np.clip((8.0 - np.abs(xm)) / 0.55, 0.0, 1.0)
    alpha = (edge_y * edge_x * 255.0).astype(np.uint8)
    jat_pad = np.exp(-((xm + 5.65) / 0.85) ** 2 - (ym / 1.35) ** 2)
    r -= 18.0 * jat_pad
    g -= 16.0 * jat_pad
    b -= 12.0 * jat_pad
    rgba = np.dstack([np.clip(r, 0, 255), np.clip(g, 0, 255), np.clip(b, 0, 255), alpha]).astype(np.uint8)
    img = Image.fromarray(rgba)
    d = ImageDraw.Draw(img)

    # Subtle BEACHMATCH etched sand watermark (impossible to remove cleanly)
    f_wm = _load_font("seguibl.ttf", 34)
    for wy in (-4.4, 4.4):
        cx, cy = w2tex(0.0, wy)
        wm = "BEACHMATCH"
        tw = d.textlength(wm, font=f_wm)
        d.text((cx - tw / 2.0, cy - 18), wm, font=f_wm, fill=(125, 78, 18, 46))

    c0, c1 = w2tex(-4.0, 8.0), w2tex(4.0, -8.0)
    d.rectangle([c0[0] + 3, c0[1] + 3, c1[0] + 3, c1[1] + 3], outline=(65, 42, 14, 120), width=5)
    d.rectangle([c0[0], c0[1], c1[0], c1[1]], outline=(252, 252, 248, 252), width=5)
    for xm_p in (-4.0, 4.0):
        for ym_p in (-8.0, 8.0):
            px, py = w2tex(xm_p, ym_p)
            d.ellipse([px - 5, py - 5, px + 5, py + 5], fill=WHITE + (255,), outline=SLATE_900 + (220,), width=2)
    return np.asarray(img)


def build_horizon_sky(vp_w, vp_h, horizon_y, style="golden"):
    arr = np.zeros((vp_h, vp_w, 3), dtype=np.uint8)
    y_idx = np.arange(vp_h, dtype=np.float32)[:, None]
    xx = np.linspace(-1.0, 1.0, vp_w, dtype=np.float32)[None, :]
    hy = max(1.0, min(float(vp_h - 10), float(horizon_y)))
    above = y_idx <= hy
    fa = np.clip(y_idx / max(1.0, hy), 0.0, 1.0)
    fb = np.clip((y_idx - hy) / max(1.0, vp_h - hy), 0.0, 1.0)

    if style == "sunny":
        r = np.where(above, 22.0 + 78.0 * (fa ** 1.7), 18.0 + 48.0 * fb)
        g = np.where(above, 78.0 + 96.0 * (fa ** 1.4), 92.0 - 20.0 * fb)
        b = np.where(above, 152.0 + 74.0 * (fa ** 1.1), 132.0 - 48.0 * fb)
        sea = (~above) & (y_idx <= hy + 38.0)
        r = np.where(sea, 16.0, r)
        g = np.where(sea, 128.0 + 16.0 * np.exp(-((y_idx - hy - 10) / 10.0) ** 2), g)
        b = np.where(sea, 168.0, b)
        glow = np.exp(-((y_idx - hy) / 48.0) ** 2) * np.exp(-(xx - 0.18) ** 2 / 0.35)
        r, g, b = r + 75.0 * glow, g + 70.0 * glow, b + 45.0 * glow
    elif style == "night":
        r = np.where(above, 6.0 + 18.0 * (fa ** 2.0), 12.0 + 14.0 * fb)
        g = np.where(above, 12.0 + 34.0 * (fa ** 1.6), 20.0 + 14.0 * fb)
        b = np.where(above, 32.0 + 58.0 * (fa ** 1.3), 44.0 - 10.0 * fb)
        beam_l = np.exp(-((xx + 0.55 - 0.45 * fa) / 0.24) ** 2) * (0.45 + 0.55 * fa)
        beam_r = np.exp(-((xx - 0.55 + 0.45 * fa) / 0.24) ** 2) * (0.45 + 0.55 * fa)
        beams = np.where(above, beam_l + beam_r, 0.0)
        r, g, b = r + 32.0 * beams, g + 58.0 * beams, b + 88.0 * beams
    else:
        r = np.where(above, 14.0 + 76.0 * (fa ** 2.1), 22.0 + 24.0 * fb)
        g = np.where(above, 26.0 + 58.0 * (fa ** 1.8), 38.0 + 12.0 * fb)
        b = np.where(above, 56.0 + 52.0 * (fa ** 1.3), 68.0 - 20.0 * fb)
        sea = (~above) & (y_idx <= hy + 36.0)
        shimmer = np.exp(-(xx - 0.14) ** 2 / 0.12) * np.exp(-((y_idx - hy - 12.0) / 12.0) ** 2)
        r = np.where(sea, 22.0 + 75.0 * shimmer, r)
        g = np.where(sea, 74.0 + 55.0 * shimmer, g)
        b = np.where(sea, 108.0 + 18.0 * shimmer, b)
        glow = np.exp(-((y_idx - hy) / 62.0) ** 2) * np.exp(-(xx - 0.14) ** 2 / 0.42)
        r, g, b = r + 122.0 * glow, g + 78.0 * glow, b + 28.0 * glow

    arr[:, :, 0] = np.clip(r, 0, 255).astype(np.uint8)
    arr[:, :, 1] = np.clip(g, 0, 255).astype(np.uint8)
    arr[:, :, 2] = np.clip(b, 0, 255).astype(np.uint8)
    return arr


_ARENA_CACHE = {}


def _get_arena_assets():
    if _ARENA_CACHE:
        return _ARENA_CACHE

    def make_board(w, h, top_col, bot_col, title_txt, sub_txt, pill_col):
        im = Image.new("RGBA", (w, h), (10, 20, 42, 250))
        d = ImageDraw.Draw(im)
        for yy in range(0, h, 3):
            f = yy / float(max(1, h - 1))
            c = (int(lerp(10, 18, f)), int(lerp(22, 38, f)), int(lerp(46, 70, f)), 252)
            d.rectangle([0, yy, w, min(h, yy + 3)], fill=c)
        d.rectangle([0, 0, w, 5], fill=top_col + (255,))
        d.rectangle([0, h - 5, w, h], fill=bot_col + (255,))
        d.rectangle([0, 0, w - 1, h - 1], outline=(255, 255, 255, 110), width=2)
        d.ellipse([14, 14, 58, 58], fill=pill_col + (255,), outline=WHITE + (245,), width=2)
        d.text((23, 24), "BM", font=_load_font("seguibl.ttf", 19), fill=SLATE_900 + (255,))
        f_main = _load_font("seguibl.ttf", 26)
        f_sub = _load_font("segoeuib.ttf", 13)
        d.text((70, 17), title_txt, font=f_main, fill=WHITE + (255,))
        sw = d.textlength(sub_txt, font=f_sub) + 18
        px0 = w - sw - 16
        d.rounded_rectangle([px0, 22, w - 16, 52], radius=10, fill=pill_col + (240,), outline=WHITE + (180,), width=2)
        d.text((px0 + 9, 28), sub_txt, font=f_sub, fill=SLATE_900 + (255,))
        return np.asarray(im)

    banner_main = make_board(384, 72, SKY_L, GOLD, "BEACHMATCH", "PRO TACTICS", SKY_L)
    banner_alt = make_board(384, 72, EMERALD_L, GOLD, "BEACHMATCH", "BEACH TENNIS", GOLD_BRIGHT)

    jat = Image.new("RGBA", (288, 72), (11, 24, 48, 252))
    jd = ImageDraw.Draw(jat)
    jd.rectangle([0, 0, 288, 5], fill=GOLD_BRIGHT + (255,))
    jd.rectangle([0, 67, 288, 72], fill=SKY_L + (255,))
    jd.rectangle([2, 2, 286, 70], outline=(255, 255, 255, 140), width=2)
    fj = _load_font("seguibl.ttf", 22)
    jt = "JAT  ·  BEACHMATCH"
    jw = jd.textlength(jt, font=fj)
    jd.text(((288 - jw) / 2.0, 22), jt, font=fj, fill=WHITE + (255,))

    yy, xx = np.mgrid[0:VP_H, 0:VP_W].astype(np.float32)
    nx = (xx - VP_W * 0.5) / (VP_W * 0.5)
    ny = (yy - VP_H * 0.5) / (VP_H * 0.5)
    rad = np.sqrt(nx * nx + ny * ny)
    vig_a = np.clip((rad - 0.72) / 0.58, 0.0, 1.0) ** 1.7 * 88.0
    vig = np.zeros((VP_H, VP_W, 4), dtype=np.uint8)
    vig[:, :, 0], vig[:, :, 1], vig[:, :, 2] = 4, 8, 18
    vig[:, :, 3] = vig_a.astype(np.uint8)

    _ARENA_CACHE["banner_main"] = banner_main
    _ARENA_CACHE["banner_alt"] = banner_alt
    _ARENA_CACHE["jat_skirt"] = np.asarray(jat)
    _ARENA_CACHE["vignette"] = Image.fromarray(vig)
    return _ARENA_CACHE


def paste_warped_quad(dst_rgba_img, src_arr, quad_4pts):
    tl, tr, br, bl = quad_4pts
    if tl[0] > tr[0]:
        quad_4pts = [tr, tl, bl, br]
    xs = [p[0] for p in quad_4pts]
    ys = [p[1] for p in quad_4pts]
    x0 = max(0, int(math.floor(min(xs))) - 1)
    y0 = max(0, int(math.floor(min(ys))) - 1)
    x1 = min(VP_W, int(math.ceil(max(xs))) + 2)
    y1 = min(VP_H, int(math.ceil(max(ys))) + 2)
    bw, bh = x1 - x0, y1 - y0
    if bw < 6 or bh < 4:
        return
    sh, sw = src_arr.shape[:2]
    src_pts = np.array([[0, 0], [sw - 1, 0], [sw - 1, sh - 1], [0, sh - 1]], dtype=np.float32)
    dst_pts = np.array([[p[0] - x0, p[1] - y0] for p in quad_4pts], dtype=np.float32)
    hmat = cv2.getPerspectiveTransform(src_pts, dst_pts)
    warped = cv2.warpPerspective(src_arr, hmat, (bw, bh), flags=cv2.INTER_LINEAR, borderMode=cv2.BORDER_CONSTANT, borderValue=(0, 0, 0, 0))
    patch = Image.fromarray(warped)
    dst_rgba_img.paste(patch, (x0, y0), patch)


class Camera3D:
    def __init__(self, elev_deg, azim_deg, dist, target, fov_deg=43.0):
        el, az = math.radians(elev_deg), math.radians(azim_deg)
        tx, ty, tz = target
        self.target = np.array([tx, ty, tz], dtype=np.float64)
        self.pos = np.array([
            tx + dist * math.cos(el) * math.sin(az),
            ty - dist * math.cos(el) * math.cos(az),
            tz + dist * math.sin(el),
        ], dtype=np.float64)
        fwd = self.target - self.pos
        fwd /= np.linalg.norm(fwd)
        right = np.cross(fwd, np.array([0.0, 0.0, 1.0]))
        right /= np.linalg.norm(right)
        down = np.cross(fwd, right)
        down /= np.linalg.norm(down)
        self.fwd, self.right, self.down = fwd, right, down
        self.f = (VP_W * 0.5) / math.tan(math.radians(fov_deg * 0.5))
        self.cx, self.cy = VP_W * 0.5, VP_H * 0.5

    def project(self, pts_3d):
        arr = np.asarray(pts_3d, dtype=np.float64)
        single = arr.ndim == 1
        if single:
            arr = arr[None, :]
        rel = arr - self.pos[None, :]
        zc = np.maximum(0.25, rel @ self.fwd)
        u = self.cx + self.f * ((rel @ self.right) / zc)
        v = self.cy + self.f * ((rel @ self.down) / zc)
        return (float(u[0]), float(v[0]), float(zc[0])) if single else (u, v, zc)

    def px_per_m(self, x, y, z):
        _, _, zc = self.project([x, y, z])
        return self.f / max(0.5, zc)

    def depth(self, x, y, z=0.0):
        return float(np.linalg.norm(np.array([x, y, z]) - self.pos))


def draw_net_3d_od(od, cam, net_m=1.80, net_str="1m80"):
    z_bot = max(0.82, net_m - 0.88)
    for px in (-4.28, 4.28):
        u0, v0, _ = cam.project([px, 0.0, 0.0])
        u1, v1, _ = cam.project([px, 0.0, net_m + 0.08])
        wp = max(3, int(cam.px_per_m(px, 0.0, 0.9) * 0.11))
        od.line([(u0, v0), (u1, v1)], fill=(30, 41, 59, 255), width=wp)
        od.ellipse([u1 - wp * 0.7, v1 - wp * 0.7, u1 + wp * 0.7, v1 + wp * 0.7], fill=WHITE + (245,))
    for zm in np.linspace(z_bot, net_m - 0.06, 4):
        ua, va, _ = cam.project([-4.22, 0.0, float(zm)])
        ub, vb, _ = cam.project([4.22, 0.0, float(zm)])
        od.line([(ua, va), (ub, vb)], fill=(20, 32, 52, 160), width=1)
    for xm in np.linspace(-4.2, 4.2, 18):
        ua, va, _ = cam.project([float(xm), 0.0, z_bot])
        ub, vb, _ = cam.project([float(xm), 0.0, net_m - 0.02])
        od.line([(ua, va), (ub, vb)], fill=(22, 34, 56, 140), width=1)
    u_tl, v_tl, _ = cam.project([-4.25, 0.0, net_m + 0.02])
    u_tr, v_tr, _ = cam.project([4.25, 0.0, net_m + 0.02])
    u_br, v_br, _ = cam.project([4.25, 0.0, net_m - 0.06])
    u_bl, v_bl, _ = cam.project([-4.25, 0.0, net_m - 0.06])
    od.polygon([(u_tl, v_tl), (u_tr, v_tr), (u_br, v_br), (u_bl, v_bl)], fill=(255, 255, 255, 248), outline=(30, 41, 59, 220))
    up, vp, _ = cam.project([4.35, 0.0, net_m + 0.05])
    od.rounded_rectangle([up + 4, vp - 20, up + 46, vp - 2], radius=6, fill=(10, 20, 42, 222), outline=(255, 255, 255, 145), width=1)
    od.text((up + 9, vp - 17), net_str, font=F_NET_TAG, fill=WHITE + (245,))


def draw_athlete_3d_od(od, cam, x_m, y_m, label, jersey_rgb, facing_deg=0.0, swing=0.0, stride=0.0, t_sec=0.0):
    pulse = 1.0 + 0.08 * math.sin(t_sec * 5.0)
    r_ar = 0.60 * pulse
    ur, vr, _ = cam.project([[x_m + r_ar * math.cos(a), y_m + r_ar * math.sin(a), 0.02] for a in np.linspace(0, 2 * math.pi, 18)])
    rpts = list(zip(ur, vr))
    od.polygon(rpts, fill=jersey_rgb + (38,))
    od.line(rpts, fill=jersey_rgb + (205,), width=2)

    ush, vsh, _ = cam.project([[x_m + 0.14 + 0.34 * math.cos(a), y_m - 0.10 + 0.24 * math.sin(a), 0.01] for a in np.linspace(0, 2 * math.pi, 12)])
    od.polygon(list(zip(ush, vsh)), fill=(30, 18, 4, 115))

    ang = math.radians(facing_deg)
    fx, fy = math.sin(ang), math.cos(ang)
    rx, ry = math.cos(ang), -math.sin(ang)
    sc = cam.px_per_m(x_m, y_m, 1.0)
    lw = max(3, int(sc * 0.10))

    st = math.sin(stride) * 0.22
    for side, s_off in ((-1, st), (1, -st)):
        hx, hy = x_m + rx * side * 0.14, y_m + ry * side * 0.14
        u0, v0, _ = cam.project([hx, hy, 0.90])
        u1, v1, _ = cam.project([hx + fx * s_off * 0.6, hy + fy * s_off * 0.6, 0.46])
        u2, v2, _ = cam.project([hx + fx * s_off, hy + fy * s_off, 0.04])
        od.line([(u0, v0), (u1, v1)], fill=(15, 23, 42, 255), width=max(3, int(lw * 1.25)))
        od.line([(u1, v1), (u2, v2)], fill=(234, 182, 138, 255), width=lw)
        sr = max(3, int(sc * 0.08))
        od.ellipse([u2 - sr, v2 - sr * 0.7, u2 + sr, v2 + sr * 0.7], fill=WHITE + (255,), outline=SLATE_900 + (220,), width=1)

    sh_l, sh_r = [x_m - rx * 0.27, y_m - ry * 0.27, 1.44], [x_m + rx * 0.27, y_m + ry * 0.27, 1.44]
    hp_r, hp_l = [x_m + rx * 0.18, y_m + ry * 0.18, 0.88], [x_m - rx * 0.18, y_m - ry * 0.18, 0.88]
    ut, vt, _ = cam.project([sh_l, sh_r, hp_r, hp_l])
    od.polygon(list(zip(ut, vt)), fill=jersey_rgb + (255,), outline=WHITE + (245,))

    uhl, vhl, _ = cam.project([sh_l, [sh_l[0] + fx * 0.22 - rx * 0.08, sh_l[1] + fy * 0.22 - ry * 0.08, 1.15]])
    od.line([(uhl[0], vhl[0]), (uhl[1], vhl[1])], fill=(234, 182, 138, 255), width=max(3, int(lw * 0.9)))

    arm_az = ang + math.radians(35.0 - swing * 75.0)
    ax, ay = math.sin(arm_az), math.cos(arm_az)
    zw = 1.25 + max(0.0, -swing) * 0.38
    hand = [sh_r[0] + ax * 0.34, sh_r[1] + ay * 0.34, zw]
    rh = [hand[0] + ax * 0.22, hand[1] + ay * 0.22, zw + 0.10]
    pala = [rh[0] + ax * 0.24, rh[1] + ay * 0.24, zw + 0.18]
    ua, va, _ = cam.project([sh_r, hand, rh, pala])
    od.line([(ua[0], va[0]), (ua[1], va[1])], fill=(234, 182, 138, 255), width=max(3, int(lw * 0.95)))
    od.line([(ua[1], va[1]), (ua[2], va[2])], fill=(30, 41, 59, 255), width=max(3, int(lw * 0.7)))
    pr = max(5, int(cam.px_per_m(*pala) * 0.21))
    od.ellipse([ua[3] - pr, va[3] - pr * 0.88, ua[3] + pr, va[3] + pr * 0.88], fill=(GOLD_BRIGHT if jersey_rgb != CORAL else WHITE) + (255,), outline=SLATE_900 + (255,), width=2)

    uhd, vhd, _ = cam.project([x_m, y_m, 1.66])
    hr = max(5, int(cam.px_per_m(x_m, y_m, 1.66) * 0.145))
    od.ellipse([uhd - hr, vhd - hr, uhd + hr, vhd + hr], fill=(42, 30, 24, 255), outline=WHITE + (245,), width=2)

    utg, vtg, _ = cam.project([x_m, y_m, 2.08])
    tw = od.textlength(label, font=F_TAG) + 14
    od.rounded_rectangle([utg - tw / 2, vtg - 11, utg + tw / 2, vtg + 11], radius=7, fill=(10, 20, 42, 232), outline=jersey_rgb + (255,), width=2)
    od.text((utg - tw / 2 + 7, vtg - 9), label, font=F_TAG, fill=WHITE + (255,))


def draw_ball_3d_od(od, cam, bx, by, bz, trail=()):
    n = len(trail)
    for idx, (tx, ty, tz) in enumerate(trail):
        f = (idx + 1) / float(n + 1)
        ut, vt, _ = cam.project([tx, ty, tz])
        tr = max(2, int(cam.px_per_m(tx, ty, tz) * 0.11 * f))
        od.ellipse([ut - tr, vt - tr, ut + tr, vt + tr], fill=(250, 204, 21, int(145 * f ** 1.4)))
    ux_s, vy_s, _ = cam.project([bx, by, 0.01])
    sr = max(3, int(cam.px_per_m(bx, by, 0.01) * lerp(0.16, 0.09, clamp01(bz / 3.5))))
    od.ellipse([ux_s - sr, vy_s - sr * 0.55, ux_s + sr, vy_s + sr * 0.55], fill=(32, 18, 4, 130))
    ub, vb, _ = cam.project([bx, by, bz])
    r = max(5, int(cam.px_per_m(bx, by, bz) * 0.165))
    od.ellipse([ub - r, vb - r, ub + r, vb + r], fill=(250, 204, 21, 255), outline=SLATE_900 + (245,), width=2)
    od.pieslice([ub - r + 1, vb - r + 1, ub + r - 1, vb + r - 1], start=210, end=30, fill=(249, 115, 22, 255))


def draw_3d_arc_ribbon(od, cam, pts_3d, accent_rgb, prog=1.0, width=4, t_sec=0.0):
    p = clamp01(prog)
    if p <= 0.02 or len(pts_3d) < 2:
        return
    n_vis = max(2, int(round(p * len(pts_3d))))
    sub = pts_3d[:n_vis]
    # Ground shadow
    ug, vg, _ = cam.project([[q[0], q[1], 0.02] for q in sub])
    od.line(list(zip(ug, vg)), fill=(15, 23, 42, 75), width=max(2, width - 1))
    u, v, _ = cam.project(sub)
    pts2 = list(zip(u, v))
    od.line(pts2, fill=accent_rgb + (90,), width=width + 4)
    od.line(pts2, fill=WHITE + (235,), width=max(2, width - 1))
    x0, y0 = pts2[-2]
    x1, y1 = pts2[-1]
    ang = math.atan2(y1 - y0, x1 - x0)
    hs = 11
    od.polygon([
        (x1 + math.cos(ang) * 4, y1 + math.sin(ang) * 4),
        (x1 - math.cos(ang - 0.55) * hs, y1 - math.sin(ang - 0.55) * hs),
        (x1 - math.cos(ang + 0.55) * hs, y1 - math.sin(ang + 0.55) * hs),
    ], fill=accent_rgb + (250,), outline=WHITE + (230,))


def floor_poly_3d(tex_rgba, pts_m, color_rgb, fill_a=68, border_a=215):
    ov = Image.new("RGBA", (TEX_W, TEX_H), (0, 0, 0, 0))
    d = ImageDraw.Draw(ov)
    qpts = [w2tex(x, y) for x, y in pts_m]
    d.polygon(qpts, fill=color_rgb + (fill_a,))
    d.line(qpts + [qpts[0]], fill=color_rgb + (border_a,), width=5)
    tex_rgba.alpha_composite(ov)


def draw_3d_player_spotlight(od, cam, x_m, y_m, accent_rgb, pulse_p, t_sec, micro_tag="", tag_z=2.48):
    if pulse_p <= 0.04:
        return
    r = 0.72 + 0.14 * math.sin(t_sec * 8.0)
    pts = [[x_m + r * math.cos(a), y_m + r * math.sin(a), 0.03] for a in np.linspace(0, 2 * math.pi, 20)]
    ur, vr, _ = cam.project(pts)
    od.line(list(zip(ur, vr)), fill=accent_rgb + (int(220 * pulse_p),), width=3)
    if micro_tag:
        ut, vt, _ = cam.project([x_m, y_m, tag_z])
        ut = max(54, min(VP_W - 54, ut))
        vt = max(24, min(VP_H - 24, vt))
        tw = od.textlength(micro_tag, font=F_HUD) + 14
        od.rounded_rectangle([ut - tw / 2, vt - 11, ut + tw / 2, vt + 11], radius=8, fill=(10, 20, 42, int(238 * pulse_p)), outline=accent_rgb + (int(255 * pulse_p),), width=2)
        od.text((ut - tw / 2 + 7, vt - 8), micro_tag, font=F_HUD, fill=accent_rgb + (int(255 * pulse_p),))


def draw_3d_wind_streaks(od, cam, t_sec):
    for idx in range(10):
        u0 = ((t_sec * 0.9 + idx * 0.19) % 1.4) - 0.2
        xm = lerp(-5.0, 5.0, u0)
        ym = -6.0 + (idx % 5) * 3.0
        zm = 1.6 + (idx % 3) * 0.45
        p0 = cam.project([xm, ym, zm])[:2]
        p1 = cam.project([xm + 1.4, ym + 0.5, zm])[:2]
        od.line([p0, p1], fill=(224, 242, 254, 115), width=2)


def draw_stadium_back_3d(ov_img, od, cam, arena_assets, t_sec):
    # Floodlight masts
    for px, py in ((-7.8, 12.2), (-3.1, 13.4), (3.1, 13.4), (7.8, 12.2)):
        u0, v0, _ = cam.project([px, py, 0.0])
        u1, v1, _ = cam.project([px, py, 5.8])
        od.line([(u0, v0), (u1, v1)], fill=(36, 52, 78, 235), width=max(2, int(cam.px_per_m(px, py, 3.0) * 0.09)))
        ul, vl, _ = cam.project([px - 0.48, py, 5.8])
        ur, vr, _ = cam.project([px + 0.48, py, 5.8])
        od.line([(ul, vl), (ur, vr)], fill=(220, 234, 248, 245), width=4)
        od.ellipse([u1 - 8, v1 - 5, u1 + 8, v1 + 5], fill=(255, 248, 220, 125))

    # Tiered spectator stands
    rng = np.random.default_rng(7701)
    crowd_cols = [(82, 164, 212), (218, 158, 72), (196, 86, 110), (74, 178, 146), (214, 222, 236)]
    tiers = [
        (10.55, 11.40, 0.35, 0.80, -6.9, 6.9, 13),
        (11.45, 12.30, 0.88, 1.32, -7.1, 7.1, 14),
    ]
    for r_idx, (y0, y1, z_deck, z_seat, x0, x1, n_pep) in enumerate(tiers):
        fr_pts = [[x0, y0, z_deck - 0.35], [x1, y0, z_deck - 0.35], [x1, y0, z_deck], [x0, y0, z_deck]]
        uf, vf, _ = cam.project(fr_pts)
        od.polygon(list(zip(uf, vf)), fill=(16, 28, 52, 242), outline=(44, 68, 104, 180))
        dk_pts = [[x0, y0, z_deck], [x1, y0, z_deck], [x1, y1, z_deck], [x0, y1, z_deck]]
        ud, vd, _ = cam.project(dk_pts)
        od.polygon(list(zip(ud, vd)), fill=(30, 48, 78, 238), outline=(58, 86, 126, 165))
        ym_s = 0.5 * (y0 + y1)
        for j in range(n_pep):
            f = (j + 0.5 + (0.2 if r_idx % 2 else -0.2)) / float(n_pep)
            xm_s = lerp(x0 + 0.4, x1 - 0.4, clamp01(f))
            bob = 0.04 * math.sin(t_sec * 2.5 + j + r_idx)
            col = crowd_cols[int(rng.integers(0, len(crowd_cols)))]
            sc = cam.px_per_m(xm_s, ym_s, z_seat)
            ub, vb, _ = cam.project([
                [xm_s - 0.18, ym_s, z_seat + 0.52 + bob], [xm_s + 0.18, ym_s, z_seat + 0.52 + bob],
                [xm_s + 0.14, ym_s, z_seat], [xm_s - 0.14, ym_s, z_seat],
            ])
            od.polygon(list(zip(ub, vb)), fill=col + (225,))
            uh, vh, _ = cam.project([xm_s, ym_s, z_seat + 0.68 + bob])
            hr = max(3, int(sc * 0.12))
            od.ellipse([uh - hr, vh - hr, uh + hr, vh + hr], fill=(214, 166, 130, 235))

    # 3 BEACHMATCH back banners
    for x_l, x_r, key in ((-6.60, -2.25, "banner_alt"), (-2.15, 2.15, "banner_main"), (2.25, 6.60, "banner_alt")):
        q = [
            cam.project([x_l, 10.05, 0.88])[:2], cam.project([x_r, 10.05, 0.88])[:2],
            cam.project([x_r, 10.05, 0.0])[:2], cam.project([x_l, 10.05, 0.0])[:2],
        ]
        paste_warped_quad(ov_img, arena_assets[key], q)
    return ImageDraw.Draw(ov_img)


def draw_jat_table_3d(ov_img, od, cam, arena_assets):
    front_q = [
        cam.project([-4.86, -1.06, 0.80])[:2], cam.project([-4.86, 1.06, 0.80])[:2],
        cam.project([-4.86, 1.06, 0.0])[:2], cam.project([-4.86, -1.06, 0.0])[:2],
    ]
    paste_warped_quad(ov_img, arena_assets["jat_skirt"], front_q)
    od = ImageDraw.Draw(ov_img)
    top_q = [cam.project([x, y, 0.82])[:2] for x, y in ((-5.78, -1.10), (-4.84, -1.10), (-4.84, 1.10), (-5.78, 1.10))]
    od.polygon(top_q, fill=(238, 245, 255, 250), outline=(25, 42, 72, 235))
    return od


def draw_side_board_3d(ov_img, cam, arena_assets, x_wall, y0, y1, is_left, key):
    if is_left:
        q = [
            cam.project([x_wall, y1, 0.68])[:2], cam.project([x_wall, y0, 0.68])[:2],
            cam.project([x_wall, y0, 0.0])[:2], cam.project([x_wall, y1, 0.0])[:2],
        ]
    else:
        q = [
            cam.project([x_wall, y0, 0.68])[:2], cam.project([x_wall, y1, 0.68])[:2],
            cam.project([x_wall, y1, 0.0])[:2], cam.project([x_wall, y0, 0.0])[:2],
        ]
    paste_warped_quad(ov_img, arena_assets[key], q)
    return ImageDraw.Draw(ov_img)


def _sample_player_keys(keys, u):
    segs = len(keys) - 1
    scaled = min(segs - 1e-4, max(0.0, u * segs))
    idx = int(math.floor(scaled))
    lt = ease_in_out_cubic(scaled - idx)
    x = lerp(keys[idx][0], keys[idx + 1][0], lt)
    y = lerp(keys[idx][1], keys[idx + 1][1], lt)
    dx = keys[idx + 1][0] - keys[idx][0]
    dy = keys[idx + 1][1] - keys[idx][1]
    return x, y, math.hypot(dx, dy)


def _make_arc_3d(shot, steps=22):
    p0, p1 = shot["from"], shot["to"]
    pts = []
    for i in range(steps + 1):
        f = i / float(steps)
        xm = lerp(p0[0], p1[0], f)
        ym = lerp(p0[1], p1[1], f)
        zm = max(0.06, lerp(p0[2], p1[2], f) + shot["arc_h"] * math.sin(f * math.pi))
        pts.append((xm, ym, zm))
    return pts


def render_3d_scene_frame(sand_base_arr, theme, schema, seg, t_sec, lighting, cam_override=None):
    u = prog_between(t_sec, seg["t0"], seg["t1"])
    rally = schema["rally"]
    c = rally["cam"]
    cam = cam_override or Camera3D(
        lerp(c["elev_start"], c["elev_end"], u),
        lerp(c["azim_start"], c["azim_end"], u),
        lerp(c["dist_start"], c["dist_end"], u),
        (0.0, 0.4, 0.75),
        43.0,
    )

    tex = Image.fromarray(sand_base_arr)
    if rally.get("target_poly"):
        floor_poly_3d(tex, rally["target_poly"], EMERALD)
    if rally.get("danger_poly"):
        floor_poly_3d(tex, rally["danger_poly"], CORAL)

    src_pts = np.array([w2tex(-4.0, -8.0), w2tex(4.0, -8.0), w2tex(4.0, 8.0), w2tex(-4.0, 8.0)], dtype=np.float32)
    dst_pts = np.array([cam.project([xm, ym, 0.0])[:2] for xm, ym in ((-4.0, -8.0), (4.0, -8.0), (4.0, 8.0), (-4.0, 8.0))], dtype=np.float32)
    hmat = cv2.getPerspectiveTransform(src_pts, dst_pts)
    warped = cv2.warpPerspective(np.asarray(tex), hmat, (VP_W, VP_H), flags=cv2.INTER_LINEAR, borderMode=cv2.BORDER_CONSTANT, borderValue=(0, 0, 0, 0))

    _, v_hor, _ = cam.project([0.0, 450.0, 0.0])
    vp = Image.fromarray(build_horizon_sky(VP_W, VP_H, v_hor, style=lighting)).convert("RGBA")
    vp = Image.alpha_composite(vp, Image.fromarray(warped))

    ov = Image.new("RGBA", (VP_W, VP_H), (0, 0, 0, 0))
    od = ImageDraw.Draw(ov)
    arena_assets = _get_arena_assets()
    od = draw_stadium_back_3d(ov, od, cam, arena_assets, t_sec)

    athletes = []
    for pl in rally["players"]:
        px, py, mv = _sample_player_keys(pl["keys"], u)
        facing = 0.0 if pl["team"] == 0 else 180.0
        swing = -0.35 * math.sin(u * math.pi * 3.0)
        stride = u * 16.0 if mv > 0.25 else 0.0
        athletes.append({
            "x": px, "y": py, "label": pl["name"],
            "color": theme["team_col"] if pl["team"] == 0 else theme["adv_col"],
            "facing": facing, "swing": swing, "stride": stride,
        })

    shots = rally["shots"]
    active_shot = shots[-1]
    for s in shots:
        if s["t0_frac"] <= u <= s["t1_frac"]:
            active_shot = s
            break
    sp = prog_between(u, active_shot["t0_frac"], active_shot["t1_frac"])
    arc_pts = _make_arc_3d(active_shot, steps=22)
    idx_b = min(len(arc_pts) - 1, max(0, int(round(sp * (len(arc_pts) - 1)))))
    bx, by, bz = arc_pts[idx_b]
    trail = tuple(arc_pts[max(0, idx_b - k)] for k in (4, 3, 2, 1) if idx_b - k >= 0) if 0.03 < sp < 0.98 else ()

    items = [("net", cam.depth(0.0, 0.0, 0.9), None), ("jat", cam.depth(-5.25, 0.0, 0.7), None)]
    for ath in athletes:
        items.append(("ath", cam.depth(ath["x"], ath["y"], 0.9), ath))
    items.append(("ball", cam.depth(bx, by, bz), (bx, by, bz, trail)))
    for y0, y1, key in ((4.8, 9.6, "banner_main"), (0.0, 4.6, "banner_alt"), (-5.4, -0.2, "banner_main")):
        items.append(("board_side", cam.depth(6.35, 0.5 * (y0 + y1), 0.34), (6.35, y0, y1, False, key)))
    for y0, y1, key in ((3.2, 9.4, "banner_main"), (-5.6, -2.1, "banner_alt")):
        items.append(("board_side", cam.depth(-6.35, 0.5 * (y0 + y1), 0.34), (-6.35, y0, y1, True, key)))

    items.sort(key=lambda it: it[1], reverse=True)
    for kind, _, pl in items:
        if kind == "net":
            draw_net_3d_od(od, cam, net_m=theme["net_m"], net_str=theme["net_str"])
        elif kind == "ath":
            draw_athlete_3d_od(od, cam, pl["x"], pl["y"], pl["label"], pl["color"], pl["facing"], pl["swing"], pl["stride"], t_sec)
        elif kind == "ball":
            draw_ball_3d_od(od, cam, pl[0], pl[1], pl[2], pl[3])
        elif kind == "jat":
            od = draw_jat_table_3d(ov, od, cam, arena_assets)
        elif kind == "board_side":
            od = draw_side_board_3d(ov, cam, arena_assets, *pl)

    # Ribbon & spotlight
    rib_col = COLOR_BY_NAME.get(active_shot["color"], GOLD_BRIGHT)
    draw_3d_arc_ribbon(od, cam, arc_pts, rib_col, prog=sp, width=4, t_sec=t_sec)
    spot = rally.get("spotlight")
    if spot and u > 0.32:
        sa = athletes[min(len(athletes) - 1, max(0, int(spot["player_idx"])))]
        draw_3d_player_spotlight(od, cam, sa["x"], sa["y"], theme["accent1_l"], min(1.0, (u - 0.32) * 3.0), t_sec, spot.get("tag", ""))
    if rally.get("wind"):
        draw_3d_wind_streaks(od, cam, t_sec)

    out = Image.alpha_composite(vp, ov)
    return Image.alpha_composite(out, arena_assets["vignette"])


def build_subtitle_chunks(timeline):
    chunks = []
    for seg in timeline["segments"]:
        words, raw_text = seg["words"], seg["text"]
        if not words:
            continue
        cur, cc_len = [], 0
        for w in words:
            wt = w["text"].strip()
            if cur and (len(cur) >= 5 or cc_len + len(wt) + 1 > 28):
                chunks.append({"t0": cur[0]["abs_start"] - 0.05, "t1": cur[-1]["abs_end"] + 0.14, "words": cur})
                cur, cc_len = [], 0
            cur.append(w)
            cc_len += len(wt) + 1
        if cur:
            chunks.append({"t0": cur[0]["abs_start"] - 0.05, "t1": seg["t1"] + 0.16, "words": cur})

    td = ImageDraw.Draw(Image.new("RGBA", (10, 10)))
    sw = td.textlength(" ", font=F_SUB)
    for ch in chunks:
        ws = ch["words"]
        widths = [td.textlength(w["text"], font=F_SUB) for w in ws]
        tot_w = sum(widths) + sw * max(0, len(ws) - 1)
        lines = []
        if tot_w <= 575 or len(ws) <= 2:
            lines.append((list(zip(ws, widths)), tot_w))
        else:
            bk, bdiff = len(ws) // 2, 1e9
            for k in range(1, len(ws)):
                w1, w2 = sum(widths[:k]) + sw * (k - 1), sum(widths[k:]) + sw * (len(ws) - k - 1)
                if max(w1, w2) <= 590 and abs(w1 - w2) < bdiff:
                    bdiff, bk = abs(w1 - w2), k
            l1, l2 = list(zip(ws[:bk], widths[:bk])), list(zip(ws[bk:], widths[bk:]))
            lines.append((l1, sum(x[1] for x in l1) + sw * max(0, len(l1) - 1)))
            lines.append((l2, sum(x[1] for x in l2) + sw * max(0, len(l2) - 1)))
        ch["lines"], ch["sw"] = lines, sw
    return chunks


def _draw_chrome(ov_d, frame_rgba, icon_sq, theme, loc, header_title, pill_txt, seg_idx, n_segs, progs, seg_lt, chunks, t_sec, outro_start, format_badge):
    acc = theme["accent1"]
    frame_rgba.alpha_composite(icon_sq, (30, 84))
    ov_d.text((74, 89), "BEACHMATCH", font=F_BRAND, fill=WHITE + (255,))
    ov_d.rounded_rectangle([198, 90, 290, 112], radius=8, fill=(14, 28, 56, 205), outline=acc + (190,), width=2)
    ov_d.text((206, 94), loc["badge_tactique"], font=F_TACTIQUE, fill=acc + (255,))

    rw = ov_d.textlength(format_badge, font=F_BADGE) + 32
    bx0, by0, bx1, by1 = 690 - rw, 86, 690, 116
    ov_d.rounded_rectangle([bx0, by0, bx1, by1], radius=11, fill=(14, 28, 56, 220), outline=GOLD + (180,), width=2)
    ov_d.ellipse([bx0 + 10, by0 + 10, bx0 + 20, by0 + 20], fill=acc + (255,), outline=WHITE + (220,), width=1)
    ov_d.text((bx0 + 26, by0 + 7), format_badge, font=F_BADGE, fill=WHITE + (255,))

    sy = int((1.0 - ease_out_cubic(min(1.0, seg_lt / 0.25))) * 8)
    at = int(255 * ease_out_cubic(min(1.0, seg_lt / 0.18)))
    tw = ov_d.textlength(header_title, font=F_TITLE)
    ov_d.text(((W - tw) / 2.0 + 1, 126 + sy + 1), header_title, font=F_TITLE, fill=(0, 0, 0, int(145 * at / 255)))
    ov_d.text(((W - tw) / 2.0, 126 + sy), header_title, font=F_TITLE, fill=WHITE + (at,))
    pw = ov_d.textlength(pill_txt, font=F_PILL) + 28
    px0 = (W - pw) / 2.0
    ov_d.rounded_rectangle([px0, 160 + sy, px0 + pw, 188 + sy], radius=12, fill=(12, 24, 48, int(215 * at / 255)), outline=acc + (at,), width=2)
    ov_d.text((px0 + 14, 165 + sy), pill_txt, font=F_PILL, fill=acc + (at,))

    gap = 8
    sw = (PANEL_X1 - PANEL_X0 - gap * (n_segs - 1)) / float(max(1, n_segs))
    for i in range(n_segs):
        sx0 = PANEL_X0 + i * (sw + gap)
        ov_d.rounded_rectangle([sx0, 196, sx0 + sw, 202], radius=3, fill=(255, 255, 255, 44))
        p = clamp01(progs[i])
        if p > 0.01:
            ov_d.rounded_rectangle([sx0, 196, sx0 + max(6, sw * p), 202], radius=3, fill=(EMERALD if p >= 0.99 else acc) + (255,))

    ft = loc["footer"]
    ov_d.text(((W - ov_d.textlength(ft, font=F_FOOTER)) / 2.0, 1146), ft, font=F_FOOTER, fill=(186, 202, 224, 215))

    if t_sec < outro_start - 0.08:
        active = next((c for c in chunks if c["t0"] <= t_sec <= c["t1"]), None)
        if active:
            lines, spw = active["lines"], active["sw"]
            lh = 32
            sy0 = (SUB_Y0 + SUB_Y1) / 2.0 - (len(lines) * lh) / 2.0 - 2
            kw_set = loc["keywords"]
            for li, (items, lw) in enumerate(lines):
                cx = (SUB_X0 + SUB_X1) / 2.0 - lw / 2.0 + 4
                cy = sy0 + li * lh
                for w, ww in items:
                    wt = w["text"]
                    wn = strip_accents(wt)
                    is_c = (w["abs_start"] - 0.04) <= t_sec <= (w["abs_end"] + 0.08)
                    is_p = t_sec > (w["abs_end"] + 0.08)
                    col = GOLD_BRIGHT + (255,) if is_c else (theme["accent1_l"] + (255,) if is_p and wn in kw_set else (WHITE + (255,) if is_p else (205, 218, 236, 255)))
                    ov_d.text((cx + 1, cy + 1), wt, font=F_SUB, fill=(0, 0, 0, 175))
                    ov_d.text((cx, cy), wt, font=F_SUB, fill=col)
                    cx += ww + spw


def _draw_synthesis(frame_rgba, theme, loc, golden_rules, syn_t0, t_sec):
    ov = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    od = ImageDraw.Draw(ov)
    od.rounded_rectangle([VP_X0, VP_Y0, VP_X1, VP_Y1], radius=16, fill=(6, 13, 28, 198))
    acc = theme["accent1"]
    d_fr = ImageDraw.Draw(frame_rgba)
    ttl = loc["synthesis_title"]
    tw = d_fr.textlength(ttl, font=F_BOARD_H)
    d_fr.text(((PANEL_X0 + PANEL_X1 - tw) / 2.0, 218), ttl, font=F_BOARD_H, fill=WHITE + (255,))
    d_fr.rounded_rectangle([W * 0.5 - min(tw * 0.4, 100), 244, W * 0.5 + min(tw * 0.4, 100), 246], radius=1, fill=acc + (215,))

    cols = [SKY_L, EMERALD_L, GOLD_BRIGHT]
    y_start = 285
    for idx, item in enumerate(golden_rules[:3]):
        t_show = syn_t0 + 0.18 + idx * 0.65
        p = ease_out_back(prog_between(t_sec, t_show, t_show + 0.35))
        if p <= 0.04:
            continue
        a = int(255 * clamp01(p * 1.35))
        sx = int((1.0 - clamp01(p)) * 28)
        cy0, cy1 = y_start + idx * 156, y_start + idx * 156 + 134
        cx0, cx1 = 62 + sx, 658 + sx
        col = cols[idx % 3]
        od.rounded_rectangle([cx0, cy0, cx1, cy1], radius=16, fill=(13, 25, 48, int(238 * a / 255)), outline=col + (a,), width=2)
        od.rounded_rectangle([cx0 + 2, cy0 + 14, cx0 + 8, cy1 - 14], radius=3, fill=col + (a,))
        od.rounded_rectangle([cx0 + 22, cy0 + 18, cx0 + 66, cy0 + 58], radius=12, fill=col + (a,))
        nt = f"0{idx + 1}"
        od.text((cx0 + 44 - od.textlength(nt, font=F_CARD_T) / 2, cy0 + 25), nt, font=F_CARD_T, fill=WHITE + (a,))
        od.text((cx0 + 82, cy0 + 27), item["title"], font=F_CARD_T, fill=WHITE + (a,))
        draw_vector_check(od, cx0 + 36, cy0 + 96, 10, col + (a,), width=4)
        od.text((cx0 + 56, cy0 + 86), item["desc"], font=F_CARD_B, fill=(216, 228, 244, a))

    p_cta = ease_out_back(prog_between(t_sec, syn_t0 + 1.8, syn_t0 + 2.3))
    if p_cta > 0.04:
        a = int(255 * clamp01(p_cta * 1.4))
        bx0, by0, bx1, by1 = 62, 780, 658, 868
        od.rounded_rectangle([bx0, by0, bx1, by1], radius=16, fill=(16, 36, 66, int(245 * a / 255)), outline=GOLD + (a,), width=2)
        od.text((90, by0 + 18), loc["save_cta_top"], font=F_NOTE_B, fill=GOLD_BRIGHT + (a,))
        od.text((90, by0 + 46), loc["save_cta_sub"], font=F_NOTE_S, fill=WHITE + (a,))

    return Image.alpha_composite(frame_rgba, ov)


def _render_outro(bg_base, blurred_bg, icon_rgba, qr_img, theme, loc, match_format, local_t):
    acc = theme["accent1"]
    frame = add_frosted_panel(bg_base, blurred_bg, (52, 434, 668, 1030), 24, acc, 44, 16, False)
    s_in = ease_out_back(min(1.0, local_t / 0.42))
    a_in = int(255 * ease_out_cubic(min(1.0, local_t / 0.25)))

    d = ImageDraw.Draw(frame)
    isz = max(44, int(126 * s_in))
    ico = rounded_icon(icon_rgba, isz, radius=max(10, int(isz * 0.24)))
    ix, iy = (W - isz) // 2, 230 - isz // 2
    frame.alpha_composite(ico, (ix, iy))
    d.rounded_rectangle([ix - 2, iy - 2, ix + isz + 2, iy + isz + 2], radius=max(12, int(isz * 0.24) + 2), outline=acc + (a_in,), width=2)

    t1 = "BEACHMATCH"
    d.text(((W - d.textlength(t1, font=F_OUTRO_H)) / 2.0, 320), t1, font=F_OUTRO_H, fill=WHITE + (a_in,))
    t2 = f"{loc['format'][match_format]} ({theme['net_str']})"
    d.text(((W - d.textlength(t2, font=F_OUTRO_S)) / 2.0, 372), t2, font=F_OUTRO_S, fill=theme["accent1_l"] + (a_in,))

    badge_txt = loc["outro_badge"]
    bw = d.textlength(badge_txt, font=F_BADGE) + 32
    bx0 = (W - bw) / 2.0
    d.rounded_rectangle([bx0, 466, bx0 + bw, 500], radius=12, fill=EMERALD + (a_in,))
    d.text((bx0 + 16, 474), badge_txt, font=F_BADGE, fill=WHITE + (a_in,))

    l1 = loc["outro_next"]
    d.text(((W - d.textlength(l1, font=F_OUTRO_S)) / 2.0, 528), l1, font=F_OUTRO_S, fill=WHITE + (a_in,))
    l2 = loc["outro_l2"]
    d.text(((W - d.textlength(l2, font=F_OUTRO_B)) / 2.0, 562), l2, font=F_OUTRO_B, fill=(214, 226, 242, a_in))

    qr_box = 204
    qbx, qby = (W - qr_box) // 2, 616
    d.rounded_rectangle([qbx, qby, qbx + qr_box, qby + qr_box], radius=18, fill=WHITE + (a_in,))
    frame.alpha_composite(qr_img.resize((172, 172), Image.NEAREST).convert("RGBA"), (qbx + 16, qby + 16))

    c1 = loc["outro_c1"]
    d.text(((W - d.textlength(c1, font=F_OUTRO_S)) / 2.0, 848), c1, font=F_OUTRO_S, fill=GOLD_BRIGHT + (a_in,))
    c2 = loc["outro_c2"]
    d.text(((W - d.textlength(c2, font=F_OUTRO_B)) / 2.0, 882), c2, font=F_OUTRO_B, fill=(214, 226, 242, a_in))
    c3 = "Web  ·  iOS  ·  Android"
    d.text(((W - d.textlength(c3, font=F_BADGE)) / 2.0, 940), c3, font=F_BADGE, fill=EMERALD_L + (a_in,))
    return frame


def _render_frame_chunk_worker(args):
    (
        chunk_idx,
        fi_start,
        fi_end,
        ts_path,
        poster_path,
        plan,
        tl,
        match_format,
        conditions,
        lang,
        share_url,
    ) = args

    theme = THEMES_BY_CAT.get(match_format, THEMES_BY_CAT["dh"])
    loc = LOCALES.get(lang, LOCALES["fr"])
    lighting = "night" if conditions == "indoor" else theme["arena_style"]
    format_badge = f"{loc['format'][match_format]} · {theme['net_str']}"

    bg_base = build_backdrop(theme)
    stage_sub, blurred_bg, vp_mask = build_stage_cache(bg_base, theme)
    sand_3d = build_sand_texture_3d()

    icon_path = os.path.join(ASSETS_DIR, "app_icon.png")
    if os.path.exists(icon_path):
        icon_rgba = Image.open(icon_path).convert("RGBA")
    else:
        icon_rgba = Image.new("RGBA", (128, 128), SKY + (255,))
    icon_sq = rounded_icon(icon_rgba, 36, radius=9)

    qr = qrcode.QRCode(version=2, error_correction=qrcode.constants.ERROR_CORRECT_M, box_size=10, border=2)
    qr.add_data(share_url)
    qr.make(fit=True)
    qr_img = qr.make_image(fill_color="#0F172A", back_color="#FFFFFF").convert("RGB")

    segs = tl["segments"]
    schemas = plan["schemas"]
    n_segs = len(schemas)
    syn_start = float(tl["synthesis_start"])
    include_syn = bool(tl["include_synthesis"])
    outro_start = float(tl["outro_start"])
    chunks = build_subtitle_chunks(tl)
    ffmpeg_exe = imageio_ffmpeg.get_ffmpeg_exe()

    cmd = [
        ffmpeg_exe, "-y",
        "-f", "rawvideo", "-vcodec", "rawvideo", "-pix_fmt", "rgb24",
        "-s", f"{W}x{H}", "-r", str(FPS), "-i", "-",
        "-an",
        "-c:v", "libx264", "-preset", "veryfast", "-crf", "24", "-pix_fmt", "yuv420p",
        "-f", "mpegts", ts_path,
    ]
    proc = subprocess.Popen(cmd, stdin=subprocess.PIPE, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)

    poster_target_fi = int(round((segs[0]["t0"] + segs[0]["dur"] * 0.55) * FPS))
    for fi in range(fi_start, fi_end):
        t = fi / float(FPS)
        if t >= outro_start:
            rgb_img = _render_outro(bg_base, blurred_bg, icon_rgba, qr_img, theme, loc, match_format, t - outro_start).convert("RGB")
        else:
            # Determine active segment or synthesis
            frame = stage_sub.copy()
            ov_hud = Image.new("RGBA", (W, H), (0, 0, 0, 0))
            od_hud = ImageDraw.Draw(ov_hud)

            if include_syn and t >= syn_start:
                ps = prog_between(t, syn_start, outro_start)
                cam_syn = Camera3D(26.0, lerp(-16.0, 18.0, ps), 19.5, (0.0, 0.8, 0.6), 42.0)
                vp_img = render_3d_scene_frame(sand_3d, theme, schemas[-1], segs[-1], t, lighting, cam_override=cam_syn)
                frame.paste(vp_img, (VP_X0, VP_Y0), vp_mask)
                frame = _draw_synthesis(frame, theme, loc, plan["goldenRules"], syn_start, t)
                _draw_chrome(
                    od_hud, frame, icon_sq, theme, loc,
                    plan["matchTitle"][:30], loc["synthesis_title"],
                    n_segs - 1, n_segs, [1.0] * n_segs, t - syn_start, chunks, t, outro_start, format_badge,
                )
            else:
                seg_idx = 0
                for i in range(n_segs):
                    nxt = segs[i + 1]["t0"] - 0.10 if i < n_segs - 1 else syn_start
                    if t < nxt:
                        seg_idx = i
                        break
                seg = segs[seg_idx]
                sc = schemas[seg_idx]
                seg_lt = max(0.0, t - seg["t0"])
                progs = [
                    1.0 if i < seg_idx else (prog_between(t, segs[i]["t0"] - 0.10, segs[i + 1]["t0"] - 0.10 if i < n_segs - 1 else syn_start) if i == seg_idx else 0.0)
                    for i in range(n_segs)
                ]
                vp_img = render_3d_scene_frame(sand_3d, theme, sc, seg, t, lighting)
                frame.paste(vp_img, (VP_X0, VP_Y0), vp_mask)
                d_fr = ImageDraw.Draw(frame)
                bt = sc["board_title"]
                btw = d_fr.textlength(bt, font=F_BOARD_H)
                d_fr.text(((PANEL_X0 + PANEL_X1 - btw) / 2.0, 218), bt, font=F_BOARD_H, fill=WHITE + (255,))
                d_fr.rounded_rectangle([W * 0.5 - min(btw * 0.4, 100), 244, W * 0.5 + min(btw * 0.4, 100), 246], radius=1, fill=theme["accent1"] + (215,))

                _draw_chrome(
                    od_hud, frame, icon_sq, theme, loc,
                    sc["title"], sc["badge"],
                    seg_idx, n_segs, progs, seg_lt, chunks, t, outro_start, format_badge,
                )
            frame = Image.alpha_composite(frame, ov_hud)
            rgb_img = frame.convert("RGB")

        if poster_path and fi == poster_target_fi:
            rgb_img.save(poster_path, format="JPEG", quality=88)

        proc.stdin.write(rgb_img.tobytes())

    proc.stdin.close()
    ret = proc.wait()
    if ret != 0:
        raise RuntimeError(f"Worker chunk {chunk_idx} failed (ffmpeg exit {ret})")
    return chunk_idx, ts_path


def render_tactical_video(
    plan,
    tl,
    mix_wav,
    out_mp4,
    poster_jpg,
    match_format="dh",
    conditions="calm",
    lang="fr",
    share_url="https://beach-tennis-216f4.web.app",
    max_workers=None,
):
    t_start = time.time()
    total_frames = int(round(float(tl["total_duration"]) * FPS))
    workers = max_workers or min(4, max(1, os.cpu_count() or 2))
    if total_frames < 120:
        workers = 1

    work_dir = os.path.dirname(out_mp4)
    os.makedirs(work_dir, exist_ok=True)
    ffmpeg_exe = imageio_ffmpeg.get_ffmpeg_exe()

    segs = tl["segments"]
    poster_target_fi = min(total_frames - 1, max(0, int(round((segs[0]["t0"] + segs[0]["dur"] * 0.55) * FPS))))
    step = math.ceil(total_frames / float(workers))
    tasks = []
    for c_idx in range(workers):
        fi0 = c_idx * step
        fi1 = min(total_frames, (c_idx + 1) * step)
        if fi0 >= fi1:
            break
        ts_path = os.path.join(work_dir, f"chunk_{c_idx}.ts")
        chunk_poster = poster_jpg if (fi0 <= poster_target_fi < fi1) else None
        tasks.append((
            c_idx, fi0, fi1, ts_path, chunk_poster,
            plan, tl, match_format, conditions, lang, share_url,
        ))

    if len(tasks) == 1:
        _render_frame_chunk_worker(tasks[0])
        ts_files = [tasks[0][3]]
    else:
        ts_files = [None] * len(tasks)
        with ProcessPoolExecutor(max_workers=len(tasks)) as pool:
            for c_idx, p in pool.map(_render_frame_chunk_worker, tasks):
                ts_files[c_idx] = p

    concat_arg = "concat:" + "|".join(ts_files)
    res = subprocess.run(
        [
            ffmpeg_exe, "-y",
            "-i", concat_arg,
            "-i", mix_wav,
            "-c:v", "copy",
            "-c:a", "aac", "-b:a", "160k", "-ar", "44100",
            "-shortest", "-movflags", "+faststart",
            out_mp4,
        ],
        stdout=subprocess.DEVNULL,
        stderr=subprocess.PIPE,
    )
    if res.returncode != 0:
        raise RuntimeError(f"FFmpeg final mux failed: {res.stderr.decode('utf-8', 'ignore')[-800:]}")

    for p in ts_files:
        try:
            if p and os.path.exists(p):
                os.remove(p)
        except Exception:
            pass

    return {
        "out_mp4": out_mp4,
        "poster_jpg": poster_jpg,
        "size_mb": round(os.path.getsize(out_mp4) / (1024 * 1024), 2),
        "duration_sec": round(float(tl["total_duration"]), 2),
        "render_sec": round(time.time() - t_start, 2),
    }
