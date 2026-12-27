"""Draws the logo and the small icon: a pinwheel and a ring in the nine class colours.

usage: python3 sim/tools/logo.py <repo root>
writes: logo.png (512), ClassEverything/Media/Logo.tga (256), Icon.tga (64)
"""
import math, os, sys
from PIL import Image, ImageChops, ImageDraw, ImageFilter

# In the order of the rainbow, so that neighbours go together.
CLASSES = ['C69B6D', 'FF7C0A', 'FFF468', 'AAD372', '3FC7EB', '0070DD', '8788EE', 'F48CBA', 'FFFFFF']
N, C = 2048, 1024
rgb = lambda h: tuple(int(h[i:i + 2], 16) for i in (0, 2, 4))
mix = lambda a, b, t: tuple(round(x + (y - x) * t) for x, y in zip(a, b))

def pt(r, deg):
    a = math.radians(deg - 90)
    return C + C * r * math.cos(a), C + C * r * math.sin(a)

def layer(shapes, glow=0):
    """Flat shapes [(points, colour)] over their own soft glow."""
    out = Image.new('RGBA', (N, N))
    for pts, col in shapes:
        m = Image.new('L', (N, N))
        ImageDraw.Draw(m).polygon(pts, fill=255)
        if glow:
            g = Image.new('RGBA', (N, N), col)
            g.putalpha(m.filter(ImageFilter.GaussianBlur(glow)).point(lambda v: v * 0.55))
            out = Image.alpha_composite(out, g)
        s = Image.new('RGBA', (N, N), col)
        s.putalpha(m)
        out = Image.alpha_composite(out, s)
    return out

def disc(r):
    m = Image.new('L', (N, N))
    k = C * r
    ImageDraw.Draw(m).ellipse((C - k, C - k, C + k, C + k), fill=255)
    return m

def arc(r0, r1, a0, a1):
    n = 40
    return [pt(r1, a0 + (a1 - a0) * i / n) for i in range(n + 1)] + [pt(r0, a1 - (a1 - a0) * i / n) for i in range(n + 1)]

def blade(at, r0, r1, sweep, width, lo=-1.0, hi=1.0):
    """A curved blade from the middle outward; lo and hi cut a strip out of its width."""
    n, a, b = 60, [], []
    for i in range(n + 1):
        t = i / n
        r, mid = r0 + (r1 - r0) * t, at + sweep * t ** 1.25
        w = width * math.sin(math.pi * min(1, t ** 0.62)) ** 0.9
        a.append(pt(r, mid + w * lo))
        b.append(pt(r, mid + w * hi))
    return a + b[::-1]

def star(points, long, short):
    return [pt(long[i // 2 % len(long)] if i % 2 == 0 else short, i * 180 / points) for i in range(points * 2)]

def draw(small):
    img = Image.new('RGBA', (N, N))
    # Dark glass, lighter in the middle.
    r = 0.93 if small else 0.88
    glass = Image.radial_gradient('L').resize((N, N))
    glass = Image.merge('RGB', [glass.point(lambda v, a=a, b=b: a + (b - a) * min(1, v / 175)) for a, b in ((44, 9), (38, 8), (74, 20))])
    img.paste(glass, (0, 0), disc(r))
    if not small:
        d = ImageDraw.Draw(img)
        d.ellipse((C - C * .735, C - C * .735, C + C * .735, C + C * .735), outline=(96, 88, 150, 255), width=5)
        for i in range(72):
            if i % 2 == 0:
                d.line((pt(.735, i * 5), pt(.785 if i % 8 else .80, i * 5)), fill=(120, 112, 175, 255), width=7 if i % 8 == 0 else 4)
    ring, blades, shine = [], [], []
    step = 360 / len(CLASSES)
    for i, h in enumerate(CLASSES):
        c, at = rgb(h), i * step
        gap = 3.2 if small else 2.2
        ring.append((arc(.80 if small else .855, .985 if small else .935, at - step / 2 + gap / 2, at + step / 2 - gap / 2), c))
        args = (at - 22, .10, .73 if small else .68, 44, 17 if small else 14)
        blades.append((blade(*args), mix(c, (20, 14, 40), .10)))
        shine.append((blade(*args, lo=.05, hi=.62), mix(c, (255, 255, 255), .45)))
    img = Image.alpha_composite(img, layer(ring, 0 if small else 26))
    img = Image.alpha_composite(img, layer(blades, 0 if small else 20))
    if not small:
        img = Image.alpha_composite(img, layer(shine))
    # The star in the middle.
    glow = Image.new('RGBA', (N, N), (225, 235, 255))
    glow.putalpha(disc(.17 if small else .13).filter(ImageFilter.GaussianBlur(70)).point(lambda v: v * .9))
    img = Image.alpha_composite(img, glow)
    k = 1.25 if small else 1
    return Image.alpha_composite(img, layer([(star(8, (.27 * k, .14 * k), .045 * k), (255, 255, 255))]))

def shrink(img, size):
    # Colour weighted by alpha, or the clear pixels darken the edges.
    a = img.getchannel('A')
    pre = Image.merge('RGBA', [ImageChops.multiply(ch, a) for ch in img.split()[:3]] + [a]).resize((size, size), Image.LANCZOS)
    px = pre.load()
    for y in range(size):
        for x in range(size):
            r, g, b, al = px[x, y]
            if al:
                px[x, y] = tuple(min(255, round(v * 255 / al)) for v in (r, g, b)) + (al,)
    return pre

if __name__ == '__main__':
    root = sys.argv[1]
    media = os.path.join(root, 'ClassEverything', 'Media')
    big = draw(False)
    shrink(big, 512).save(os.path.join(root, 'logo.png'), optimize=True)
    shrink(big, 256).save(os.path.join(media, 'Logo.tga'))
    shrink(draw(True), 64).save(os.path.join(media, 'Icon.tga'))
