"""Vẽ app icon (phong cách phẳng + kính lỏng hiện đại).

Nền gradient chéo san hô → hồng → tím; hai quả cầu kính mờ chồng lớp (bóng số),
số 68 (lộc phát) trắng ở giữa và một bóng số vàng nhỏ.

Chạy:  python3 tool/make_icon.py && dart run flutter_launcher_icons
"""

import math
import os

from PIL import Image, ImageChops, ImageDraw, ImageFilter, ImageFont

S = 1024
SS = 2  # vẽ ở 2x rồi thu nhỏ để khử răng cưa
W = S * SS
FONT = '/usr/share/fonts/truetype/liberation/LiberationSans-Bold.ttf'
OUT = os.path.join(os.path.dirname(__file__), '..', 'assets', 'icon')
os.makedirs(OUT, exist_ok=True)


def lerp(a, b, t):
    return tuple(round(a[i] + (b[i] - a[i]) * t) for i in range(len(a)))


def gradient(stops, angle_deg=135):
    """Gradient tuyến tính nhiều điểm dừng theo góc (độ)."""
    small = 256
    img = Image.new('RGB', (small, small))
    px = img.load()
    a = math.radians(angle_deg)
    dx, dy = math.cos(a), math.sin(a)
    proj = [(x * dx + y * dy) for x in (0, small) for y in (0, small)]
    lo, hi = min(proj), max(proj)
    for y in range(small):
        for x in range(small):
            t = ((x * dx + y * dy) - lo) / (hi - lo)
            for i in range(len(stops) - 1):
                t0, c0 = stops[i]
                t1, c1 = stops[i + 1]
                if t <= t1:
                    px[x, y] = lerp(c0, c1, (t - t0) / (t1 - t0) if t1 > t0 else 0)
                    break
            else:
                px[x, y] = stops[-1][1]
    return img.resize((W, W), Image.BICUBIC)


def background():
    bg = gradient([(0, (255, 122, 89)), (.48, (236, 64, 122)), (1, (94, 53, 177))], 120).convert('RGBA')
    # Quầng sáng góc trên trái.
    glow = Image.new('L', (W, W), 0)
    ImageDraw.Draw(glow).ellipse([-W * .35, -W * .45, W * .7, W * .5], fill=150)
    glow = glow.filter(ImageFilter.GaussianBlur(W * .12))
    bg = Image.composite(Image.new('RGBA', (W, W), (255, 214, 170, 255)), bg, glow)
    return bg


def circle_mask(cx, cy, r):
    m = Image.new('L', (W, W), 0)
    ImageDraw.Draw(m).ellipse([cx - r, cy - r, cx + r, cy + r], fill=255)
    return m


def glass_orb(base, cx, cy, r, alpha=70):
    """Quả cầu kính: nền trắng trong, viền sáng, vệt phản chiếu, bóng đổ mềm."""
    # Bóng đổ.
    sh = circle_mask(cx + r * .06, cy + r * .14, r).filter(ImageFilter.GaussianBlur(r * .16))
    base = Image.composite(Image.new('RGBA', (W, W), (60, 10, 80, 255)), base, sh.point(lambda v: v * .35))
    m = circle_mask(cx, cy, r)
    # Thân kính: sáng ở trên, trong ở dưới.
    body = gradient([(0, (255, 255, 255)), (1, (255, 230, 240))], 90).convert('RGBA')
    fade = Image.new('L', (W, W), 0)
    fd = ImageDraw.Draw(fade)
    for i in range(64):
        t = i / 63
        y0 = cy - r + 2 * r * t
        fd.rectangle([0, y0, W, y0 + 2 * r / 63 + 2], fill=round(alpha * (1.25 - .7 * t)))
    base = Image.composite(body, base, ImageChops.multiply(m, fade))
    # Viền sáng.
    ring = Image.new('L', (W, W), 0)
    rd = ImageDraw.Draw(ring)
    rd.ellipse([cx - r, cy - r, cx + r, cy + r], outline=200, width=round(r * .028))
    ring = ring.filter(ImageFilter.GaussianBlur(r * .006))
    base = Image.composite(Image.new('RGBA', (W, W), (255, 255, 255, 255)), base, ring)
    # Vệt phản chiếu cong ở trên trái.
    hl = Image.new('L', (W, W), 0)
    ImageDraw.Draw(hl).arc([cx - r * .78, cy - r * .78, cx + r * .78, cy + r * .78], 200, 250,
                           fill=210, width=round(r * .07))
    hl = hl.filter(ImageFilter.GaussianBlur(r * .02))
    return Image.composite(Image.new('RGBA', (W, W), (255, 255, 255, 255)), base, hl)


def star(d, cx, cy, r, fill, waist=.12):
    """Ngôi sao 4 cánh lấp lánh: 4 đỉnh nhọn nối bằng đường cong lõm (Bezier bậc 2)."""
    tips = [(r, 0), (0, r), (-r, 0), (0, -r)]
    pts = []
    for k in range(4):
        (x0, y0), (x1, y1) = tips[k], tips[(k + 1) % 4]
        # Điểm điều khiển gần tâm → cạnh lõm vào.
        qx, qy = (x0 + x1) * waist, (y0 + y1) * waist
        for i in range(24):
            t = i / 24
            x = (1 - t) ** 2 * x0 + 2 * (1 - t) * t * qx + t * t * x1
            y = (1 - t) ** 2 * y0 + 2 * (1 - t) * t * qy + t * t * y1
            pts.append((cx + x, cy + y))
    d.polygon(pts, fill=fill)


def solid_ball(base, cx, cy, r):
    sh = circle_mask(cx + r * .1, cy + r * .2, r).filter(ImageFilter.GaussianBlur(r * .25))
    base = Image.composite(Image.new('RGBA', (W, W), (90, 20, 60, 255)), base, sh.point(lambda v: v * .45))
    ball = gradient([(0, (255, 236, 150)), (.55, (255, 196, 46)), (1, (245, 130, 20))], 120).convert('RGBA')
    base = Image.composite(ball, base, circle_mask(cx, cy, r))
    hl = circle_mask(cx - r * .32, cy - r * .36, r * .28).filter(ImageFilter.GaussianBlur(r * .12))
    return Image.composite(Image.new('RGBA', (W, W), (255, 255, 255, 255)), base, hl.point(lambda v: v * .8))


def foreground(base, scale=1.0):
    c = W / 2

    def P(x, y):  # toạ độ chuẩn hoá 0..1 → pixel, co quanh tâm
        return c + (x - .5) * W * scale, c + (y - .5) * W * scale

    def R(r):
        return r * W * scale

    x, y = P(.38, .4)
    base = glass_orb(base, x, y, R(.2), alpha=55)
    x, y = P(.55, .57)
    base = glass_orb(base, x, y, R(.27), alpha=85)
    # Ngôi sao trắng có quầng sáng.
    sx, sy = P(.55, .57)
    # Số 68 (lộc phát) trắng, có quầng sáng.
    font = ImageFont.truetype(FONT, round(R(.25)))
    mask = Image.new('L', (W, W), 0)
    ImageDraw.Draw(mask).text((sx, sy), '68', font=font, fill=255, anchor='mm')
    glow = mask.filter(ImageFilter.GaussianBlur(R(.035)))
    base = Image.composite(Image.new('RGBA', (W, W), (255, 240, 250, 255)), base, glow.point(lambda v: v * .6))
    base = Image.composite(Image.new('RGBA', (W, W), (255, 255, 255, 255)), base, mask)
    d = ImageDraw.Draw(base)
    # Lấp lánh nhỏ.
    x, y = P(.33, .33)
    star(d, x, y, R(.06), (255, 255, 255, 235))
    x, y = P(.8, .3)
    star(d, x, y, R(.045), (255, 255, 255, 210))
    # Bóng số vàng.
    x, y = P(.77, .78)
    base = solid_ball(base, x, y, R(.085))
    return base


def save(img, name):
    img.resize((S, S), Image.LANCZOS).save(os.path.join(OUT, name))
    print('saved', name)


bg = background()
save(foreground(bg.copy()), 'app_icon.png')
save(bg, 'app_icon_background.png')
# Lớp trước cho adaptive icon Android: nền trong suốt, co vào vùng an toàn.
fg = foreground(Image.new('RGBA', (W, W), (0, 0, 0, 0)), scale=.68)
save(fg, 'app_icon_foreground.png')
