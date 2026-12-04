"""Einfaches App-Logo für Nische: dunkelblaue Kachel, oben hängt die schwarze Notch mit einer kleinen Wellenform.
Aufruf: uv run --with pillow --with numpy python logo.py   → Nische.iconset/ und AppIcon.icns (über iconutil)"""
import numpy as np, subprocess, os
from PIL import Image, ImageDraw, ImageFilter

S = 1024; K = 4; N = S * K          # vierfach gerechnet, dann verkleinert (glatte Kanten)
def superellipse(size, n=5.0):
    y, x = np.mgrid[0:size, 0:size]
    u = (x + 0.5 - size / 2) / (size / 2); v = (y + 0.5 - size / 2) / (size / 2)
    d = np.abs(u) ** n + np.abs(v) ** n
    edge = 2.0 / size * n          # weiche Kante von etwa einem Pixel
    return np.clip((1 - d) / edge + 0.5, 0, 1)

tile = 824 * K; off = (N - tile) // 2
mask = np.zeros((N, N)); mask[off:off + tile, off:off + tile] = superellipse(tile)

# Hintergrund: Verlauf von Blau nach tiefem Nachtblau, oben ein heller Schimmer
y = np.linspace(0, 1, tile)[:, None]; x = np.linspace(0, 1, tile)[None, :]
top = np.array([58, 86, 190.0]); bottom = np.array([14, 18, 52.0])
bg = top[None, None, :] * (1 - y[..., None]) + bottom[None, None, :] * y[..., None]
glow = np.exp(-(((x - 0.5) / 0.55) ** 2 + ((y - 0.05) / 0.5) ** 2))
bg = np.clip(bg + glow[..., None] * np.array([40, 46, 60.0]), 0, 255) * np.ones((tile, tile, 1))

img = np.zeros((N, N, 4)); img[off:off + tile, off:off + tile, :3] = bg; img[..., 3] = mask * 255
base = Image.fromarray(img.astype(np.uint8), "RGBA")

# Notch: hängt mittig von der Oberkante, unten rund, oben mit kleinen Ohren
d = ImageDraw.Draw(base)
w, h = int(tile * 0.60), int(tile * 0.30); cx = N // 2; x0, x1 = cx - w // 2, cx + w // 2; y0 = off; y1 = off + h
r = int(h * 0.36)
notch = Image.new("L", (N, N), 0); nd = ImageDraw.Draw(notch)
nd.rounded_rectangle([x0, y0 - r, x1, y1], radius=r, fill=255)
ear = int(h * 0.16)                # Ohren: Viertelkreis-Ausschnitte links und rechts oben
for sx, ex in ((x0 - ear, x0), (x1, x1 + ear)):
    nd.rectangle([sx, y0, ex, y0 + ear], fill=255)
    cxe = sx if sx < x0 else ex
    nd.ellipse([cxe - ear, y0, cxe + ear, y0 + 2 * ear], fill=0)
notch = Image.fromarray((np.asarray(notch) * (mask > 0.5)).astype(np.uint8))
shadow = notch.filter(ImageFilter.GaussianBlur(10 * K)).point(lambda v: int(v * 0.55))
sh = Image.new("RGBA", (N, N), (0, 0, 0, 0)); sh.putalpha(Image.fromarray((np.asarray(shadow) * mask).astype(np.uint8)))
base = Image.alpha_composite(base, Image.fromarray(np.dstack([np.zeros((N, N, 3), np.uint8), np.roll(np.asarray(sh)[..., 3], 6 * K, axis=0)]), "RGBA"))
black = Image.new("RGBA", (N, N), (0, 0, 0, 255)); black.putalpha(notch)
base = Image.alpha_composite(base, black)

# Wellenform in der Notch: fünf runde Striche, warmes Orange
d = ImageDraw.Draw(base)
heights = [0.30, 0.62, 0.95, 0.55, 0.26]; bw = int(tile * 0.034); gap = int(tile * 0.030)
total = len(heights) * bw + (len(heights) - 1) * gap; bx = cx - total // 2; cy = y0 + int(h * 0.52); hmax = int(h * 0.50)
for i, hh in enumerate(heights):
    bh = max(bw, int(hmax * hh)); xa = bx + i * (bw + gap)
    t = i / (len(heights) - 1); col = (255, int(120 + 60 * t), int(70 - 20 * t), 255)
    d.rounded_rectangle([xa, cy - bh // 2, xa + bw, cy + bh // 2], radius=bw // 2, fill=col)

# Schlagschatten der Kachel
out = Image.new("RGBA", (N, N), (0, 0, 0, 0))
drop = Image.fromarray((mask * 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(14 * K)).point(lambda v: int(v * 0.35))
dl = Image.new("RGBA", (N, N), (0, 0, 0, 0)); dl.putalpha(Image.fromarray(np.roll(np.asarray(drop), 10 * K, axis=0)))
out = Image.alpha_composite(out, dl); out = Image.alpha_composite(out, base)
big = out.resize((S, S), Image.LANCZOS)
os.makedirs("Nische.iconset", exist_ok=True)
for size in (16, 32, 128, 256, 512):
    big.resize((size, size), Image.LANCZOS).save(f"Nische.iconset/icon_{size}x{size}.png")
    big.resize((size * 2, size * 2), Image.LANCZOS).save(f"Nische.iconset/icon_{size}x{size}@2x.png")
big.save("logo.png")
subprocess.run(["iconutil", "-c", "icns", "Nische.iconset", "-o", "AppIcon.icns"], check=True)
print("fertig")
