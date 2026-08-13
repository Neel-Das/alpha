from PIL import Image
import numpy as np

src = "/Users/anirudhadas/Desktop/wolf.png"
im = Image.open(src).convert("RGB")
a = np.asarray(im).astype(float)
h, w, _ = a.shape

# --- Recolor the eye to purple #B35AC8, keeping a bright glint ---
purple = np.array([179.0, 90.0, 200.0])
# tight box around the eye almond only
x0, x1, y0, y1 = 244, 275, 154, 172
lum = a.sum(axis=2) / 3.0
mask = np.zeros((h, w), bool)
mask[y0:y1, x0:x1] = lum[y0:y1, x0:x1] > 185   # only the clearly-bright eye
f = np.clip((lum - 150) / 105.0, 0, 1)[..., None]  # 0 at 150 → 1 at 255
# vivid, saturated purple; lightness follows the original shading
tinted = purple * (0.7 + 0.5 * f)
# small pale-purple glint on the very brightest core
glint = (lum[..., None] > 235)
tinted = np.where(glint, np.array([232.0, 200.0, 245.0]), tinted)
tinted = np.clip(tinted, 0, 255)
a[mask] = tinted[mask]

out = Image.fromarray(a.astype("uint8"))

# --- Square to 1024x1024 on the image's own black, then resize ---
side = max(w, h)
canvas = Image.new("RGB", (side, side), (10, 10, 12))
canvas.paste(out, ((side - w) // 2, (side - h) // 2))
canvas = canvas.resize((1024, 1024), Image.LANCZOS)
canvas.save("/private/tmp/claude-501/-Users-anirudhadas/13992e9a-2550-4faa-8c67-6916fce5508a/scratchpad/wolf_final.png")
print("wrote wolf_final.png", canvas.size)
