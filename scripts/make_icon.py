"""Draws Cue's app icon (Resources/Cue.icns + docs/icon.png). Run: python3 scripts/make_icon.py"""
from PIL import Image, ImageDraw, ImageFilter, ImageChops
import os, sys

S = 2048                      # draw big, then scale down for smooth edges
root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

def lerp(a, b, t): return tuple(int(a[i] + (b[i] - a[i]) * t) for i in range(len(a)))

def rounded_mask(size, box, r):
    m = Image.new("L", size, 0)
    ImageDraw.Draw(m).rounded_rectangle(box, r, fill=255)
    return m

canvas = Image.new("RGBA", (S, S), (0, 0, 0, 0))

# Body: macOS icon grid (824/1024 of the canvas), squircle-ish corners.
pad = int(S * 100 / 1024)
box = (pad, pad, S - pad, S - pad)
radius = int(S * 185 / 1024)
body_mask = rounded_mask((S, S), box, radius)

# Drop shadow
shadow = Image.new("RGBA", (S, S), (0, 0, 0, 0))
sh_mask = rounded_mask((S, S), (box[0], box[1] + 24, box[2], box[3] + 24), radius)
shadow.putalpha(sh_mask.point(lambda v: v * 0.55))
shadow = shadow.filter(ImageFilter.GaussianBlur(40))
canvas = Image.alpha_composite(canvas, shadow)

# Background: deep indigo at the top to near-black at the bottom.
bg = Image.new("RGBA", (S, S))
d = ImageDraw.Draw(bg)
top, bottom = (40, 30, 92), (8, 7, 18)
for y in range(S):
    t = min(max((y - pad) / (S - 2 * pad), 0), 1)
    d.line([(0, y), (S, y)], fill=lerp(top, bottom, t ** 0.8) + (255,))

# Purple light blooming under the notch
glow = Image.new("RGBA", (S, S), (0, 0, 0, 0))
gd = ImageDraw.Draw(glow)
cx, cy = S // 2, int(S * 0.50)
gd.ellipse((cx - 560, cy - 260, cx + 560, cy + 260), fill=(118, 92, 255, 210))
glow = glow.filter(ImageFilter.GaussianBlur(170))
bg = Image.alpha_composite(bg, glow)

# The notch
nw, nh = int(S * 0.60), int(S * 0.33)
nx0, ny0 = (S - nw) // 2, pad
notch = Image.new("RGBA", (S, S), (0, 0, 0, 0))
nd = ImageDraw.Draw(notch)
nd.rounded_rectangle((nx0, ny0 - 200, nx0 + nw, ny0 + nh), 120, fill=(0, 0, 0, 255))
# soft glow at the bottom inside the notch
inner = Image.new("RGBA", (S, S), (0, 0, 0, 0))
ImageDraw.Draw(inner).ellipse((cx - 330, ny0 + nh - 90, cx + 330, ny0 + nh + 150), fill=(110, 85, 255, 255))
inner = inner.filter(ImageFilter.GaussianBlur(70))
notch_mask = notch.split()[3]
inner.putalpha(ImageChops.multiply(inner.split()[3], notch_mask))
notch = Image.alpha_composite(notch, inner)
bg = Image.alpha_composite(bg, notch)

# Camera dot
d = ImageDraw.Draw(bg)
d.ellipse((cx - 26, ny0 + 52, cx + 26, ny0 + 104), fill=(28, 28, 40, 255))
d.ellipse((cx - 11, ny0 + 67, cx + 11, ny0 + 89), fill=(52, 60, 96, 255))

# Lines of "text" in the notch: first dim (already read), then bright.
lines = [(0.62, 70), (0.86, 255), (0.48, 235)]
y = ny0 + 175
for frac, alpha in lines:
    w = int(nw * frac * 0.78)
    d.rounded_rectangle((cx - w // 2, y, cx + w // 2, y + 46), 23, fill=(255, 255, 255, alpha))
    y += 96

# Subtle top highlight on the body edge
hl = Image.new("RGBA", (S, S), (0, 0, 0, 0))
ImageDraw.Draw(hl).rounded_rectangle(box, radius, outline=(255, 255, 255, 40), width=6)
bg = Image.alpha_composite(bg, hl)

bg.putalpha(ImageChops.multiply(bg.split()[3], body_mask))
canvas = Image.alpha_composite(canvas, bg)

icon = canvas.resize((1024, 1024), Image.LANCZOS)
os.makedirs(os.path.join(root, "Resources"), exist_ok=True)
os.makedirs(os.path.join(root, "docs"), exist_ok=True)
icon.save(os.path.join(root, "docs", "icon.png"))
icon.save(os.path.join(root, "Resources", "Cue.icns"),
          sizes=[(16, 16), (32, 32), (64, 64), (128, 128), (256, 256), (512, 512), (1024, 1024)])
print("wrote Resources/Cue.icns and docs/icon.png")
