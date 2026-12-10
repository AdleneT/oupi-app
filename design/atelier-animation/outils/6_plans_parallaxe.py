"""Decoupe le parc (sans personnages) en plans de parallaxe : ciel, nuages, papillons, monde, premier plan."""
import sys, json, os
import numpy as np, cv2
from PIL import Image

plate = np.array(Image.open(sys.argv[1]).convert('RGB')).astype(np.float32)
orig = np.array(Image.open(os.path.join(os.path.dirname(__file__), '..', '..', 'reference', 'parc-bande.jpg')).convert('RGB')).astype(np.float32)
OUT = sys.argv[2]; os.makedirs(OUT, exist_ok=True)
H, W = plate.shape[:2]
Y, X = np.mgrid[0:H, 0:W]
r, g, b = plate[..., 0], plate[..., 1], plate[..., 2]

def save(name, rgb, alpha=None, q=88):
    if alpha is None:
        Image.fromarray(np.clip(rgb, 0, 255).astype(np.uint8)).save(f'{OUT}/{name}.webp', 'WEBP', quality=q, method=6)
        return
    a = np.clip(alpha, 0, 1)
    ys, xs = np.where(a > 0.01)
    x0, x1, y0, y1 = xs.min(), xs.max() + 1, ys.min(), ys.max() + 1
    out = np.dstack([np.clip(rgb[y0:y1, x0:x1], 0, 255), a[y0:y1, x0:x1] * 255]).astype(np.uint8)
    Image.fromarray(out, 'RGBA').save(f'{OUT}/{name}.webp', 'WEBP', quality=q, method=6)
    return dict(x=int(x0), y=int(y0), w=int(x1 - x0), h=int(y1 - y0))

meta = {'w': W, 'h': H}

sky = np.ones((H, W), bool)
# ---- nuages detachables (boites) et papillons
CLOUDS = [(400, 95, 630, 235), (1115, 60, 1312, 168), (962, 185, 1072, 255), (250, 222, 392, 335)]
BUTTER = [(428, 200, 462, 232), (355, 232, 388, 262), (458, 258, 490, 285), (485, 238, 518, 272), (536, 283, 562, 308), (508, 304, 534, 328)]
skyfill_mask = np.zeros((H, W), np.uint8)
clouds = []
L = cv2.cvtColor(np.clip(plate, 0, 255).astype(np.uint8), cv2.COLOR_RGB2LAB).astype(np.float32)
butterflies = []
for i, (x0, y0, x1, y1) in enumerate(BUTTER):
    box = np.zeros((H, W), bool); box[y0:y1, x0:x1] = True
    ring = np.zeros((H, W), bool); ring[y0 - 4:y1 + 4, x0 - 4:x1 + 4] = True; ring &= ~box
    ref = np.median(L[ring], 0)
    d = np.linalg.norm(L - ref, axis=2)
    bm = (box & (d > 14)).astype(np.uint8)
    bm = cv2.morphologyEx(bm, cv2.MORPH_CLOSE, np.ones((3, 3), np.uint8))
    if bm.sum() < 20: continue
    alpha = np.clip(cv2.GaussianBlur(bm.astype(np.float32), (0, 0), .7) * 1.4, 0, 1)
    info = save(f'butterfly{i}', orig, alpha)  # pixels d'origine
    butterflies.append(info)
    skyfill_mask |= cv2.dilate(bm, np.ones((9, 9), np.uint8))

# papillons effaces d'abord, puis les nuages sont extraits de cette image propre
plate = cv2.inpaint(np.clip(plate, 0, 255).astype(np.uint8), skyfill_mask * 255, 5, cv2.INPAINT_TELEA).astype(np.float32)
r, g, b = plate[..., 0], plate[..., 1], plate[..., 2]
for i, (x0, y0, x1, y1) in enumerate(CLOUDS):
    box = np.zeros((H, W), bool); box[y0:y1, x0:x1] = True
    border = box & ~cv2.erode(box.astype(np.uint8), np.ones((9, 9), np.uint8)).astype(bool)
    skyb = border & (b > r + 40)
    sky_rgb = np.percentile(plate[skyb], 15, axis=0)
    # nuage : plus rouge (plus blanc) que le ciel local, et neutre ou bleute (pas le feuillage ni la balancoire)
    a_ = np.clip((r - sky_rgb[0] - 30) / 50, 0, 1) * (b > r - 32) * box
    a_ = cv2.GaussianBlur(a_.astype(np.float32), (0, 0), 1.0)
    core = (a_ > .5).astype(np.uint8)
    n3, l3, st3, _ = cv2.connectedComponentsWithStats(core)
    if n3 < 2: continue
    keep = cv2.dilate((l3 == 1 + np.argmax(st3[1:, cv2.CC_STAT_AREA])).astype(np.uint8), np.ones((15, 15), np.uint8)).astype(np.float32)
    a_ = a_ * cv2.GaussianBlur(keep, (0, 0), 5)  # bord doux, aucun voile rectangulaire
    fg = sky_rgb + (plate - sky_rgb) / np.maximum(a_, .2)[..., None]
    info = save(f'cloud{i}', np.clip(fg, 0, 255), a_)
    clouds.append(info)
    skyfill_mask |= cv2.dilate((a_ > .03).astype(np.uint8), np.ones((7, 7), np.uint8))
# ---- fond : le parc entier, nuages detaches et papillons effaces dessous
rgb8 = np.clip(plate, 0, 255).astype(np.uint8)
bg = cv2.inpaint(rgb8, skyfill_mask * 255, 9, cv2.INPAINT_TELEA)
save('bg', bg.astype(np.float32), q=88)

# ---- premier plan : collines floues en bas a gauche et a droite
front = np.zeros((H, W), np.uint8)
cv2.fillPoly(front, [np.array([(0, 536), (100, 556), (200, 584), (300, 612), (400, 638), (500, 662), (600, 681), (0, 681)], np.int32)], 1)
cv2.fillPoly(front, [np.array([(1600, 470), (1500, 492), (1450, 512), (1400, 543), (1350, 588), (1300, 638), (1270, 681), (1600, 681)], np.int32)], 1)
front_a = cv2.GaussianBlur(front.astype(np.float32), (0, 0), 7)
meta['front'] = save('front', plate, front_a, q=86)
meta['clouds'] = clouds; meta['butterflies'] = butterflies
json.dump(meta, open(f'{OUT}/park.json', 'w'), indent=1)
print(json.dumps(meta)[:400])
