"""Decoupe les vues HD des fiches en couches articulees (marionnettes).
Aucun pixel n'est redessine : chaque couche est un morceau de la reference.
Seules retouches : zones cachees comblees (inpaint + texture voisine), paupieres prises dans la fourrure voisine."""
import json, os, sys
import numpy as np, cv2
from PIL import Image

SRC = (sys.argv[2] if len(sys.argv) > 2 else '_travail') + '/src'
OUT = sys.argv[1] if len(sys.argv) > 1 else 'out'
os.makedirs(OUT, exist_ok=True)

# ---------- configuration (coordonnees dans les decoupes natives src/{id}{vue}.png) ----------
FRONT = {
 'oupi': dict(sprout=('g>r', 150), neck=403, headPivot=(265, 400),
              arms=dict(L=dict(x=165, y0=396, y1=482, piv=(168, 437), r=34), R=dict(x=368, y0=396, y1=482, piv=(365, 437), r=34)),
              bloomer=(270, 540), hip=598, legs=dict(L=(140, 268, (210, 596)), R=(268, 400, (328, 596))),
              eyes=dict(L=(185, 288, 41, 44), R=(352, 286, 42, 44)),
              brows=dict(L=(193, 212, 30, 13), R=(357, 211, 26, 13)),
              mouth=(271, 352, 43, 33)),
 'lala': dict(sprout=('g>r', 125), neck=398, headPivot=(255, 395),
              arms=dict(L=dict(x=163, y0=390, y1=465, piv=(166, 425), r=31), R=dict(x=342, y0=390, y1=465, piv=(339, 425), r=31)),
              bloomer=(255, 540), hip=603, legs=dict(L=(130, 253, (195, 600)), R=(253, 380, (312, 600))),
              eyes=dict(L=(178, 270, 42, 42), R=(340, 268, 42, 42)),
              brows=dict(L=(175, 189, 24, 12), R=(345, 189, 24, 12)),
              mouth=(259, 330, 35, 31)),
 'totu': dict(sprout=('y', 109), neck=433, headPivot=(200, 430),
              arms=dict(L=dict(x=78, y0=436, y1=548, piv=(82, 478), r=36), R=dict(x=325, y0=436, y1=548, piv=(321, 478), r=36)),
              bloomer=(200, 600), hip=672, legs=dict(L=(55, 200, (130, 668)), R=(200, 350, (272, 668))),
              eyes=dict(L=(93, 300, 53, 56), R=(306, 300, 53, 56)),
              brows=dict(L=(85, 193, 24, 13), R=(315, 191, 24, 13)),
              mouth=(203, 364, 44, 30)),
 'ibou': dict(sprout=('g>r', 100), neck=378, headPivot=(225, 372),
              arms=None,
              bloomer=None, hip=None, feet=dict(L=(95, 222, (160, 662)), R=(222, 352, (288, 662)), y=648),
              eyes=dict(L=(150, 268, 44, 41), R=(300, 268, 44, 41)),
              brows=None,
              beak=(230, 300, 27, 37), beakSplit=312, eyeEllipse=True),
}
PROFILE = {  # vue 1 = regarde a gauche, vue 3 = regarde a droite
 'oupi': dict(neck=372, hip=578, bloomer=(150, 500)),
 'lala': dict(neck=386, hip=598, bloomer=(150, 520)),
 'totu': dict(neck=412, hip=645, bloomer=(180, 580)),
 'ibou': dict(neck=376, hip=None, feet=645),
}

# ---------- outils ----------
def load(n):
    im = np.array(Image.open(f'{SRC}/{n}.png').convert('RGBA')).astype(np.float32)
    return im

def ellipse(shape, cx, cy, rx, ry, grow=0):
    m = np.zeros(shape[:2], np.uint8)
    cv2.ellipse(m, (int(cx), int(cy)), (int(rx + grow), int(ry + grow)), 0, 0, 360, 255, -1)
    return m > 0

def feather(mask, r=1.5):
    m = mask.astype(np.float32)
    if r > 0:
        m = cv2.GaussianBlur(m, (0, 0), r)
    return m

def lab(rgb):
    return cv2.cvtColor(np.clip(rgb, 0, 255).astype(np.uint8), cv2.COLOR_RGB2LAB).astype(np.float32)

def colour_region(im, seed, thr, within=None):
    """pixels proches de la couleur au point seed, connexes au seed."""
    L = lab(im[..., :3]); x, y = seed
    ref = np.median(L[y - 4:y + 5, x - 4:x + 5].reshape(-1, 3), 0)
    d = np.linalg.norm(L - ref, axis=2)
    m = ((d < thr) & (im[..., 3] > 30)).astype(np.uint8)
    if within is not None: m &= within.astype(np.uint8)
    m = cv2.morphologyEx(m, cv2.MORPH_CLOSE, np.ones((7, 7), np.uint8))
    n, lbl = cv2.connectedComponents(m)
    m = lbl == lbl[y, x]
    # boucher les trous
    h, w = m.shape; ff = (m.astype(np.uint8) * 255).copy(); pad = np.zeros((h + 2, w + 2), np.uint8)
    cv2.floodFill(ff, pad, (0, 0), 128); m = m | (ff == 0)
    return m

def detail_mask(im, cx, cy, rx, ry, thr=22):
    """forme d'un element du visage (bouche, sourcil) : pixels qui s'ecartent de la fourrure autour."""
    L = lab(im[..., :3])
    inner = ellipse(im.shape, cx, cy, rx, ry)
    ring = ellipse(im.shape, cx, cy, rx + 9, ry + 9) & ~ellipse(im.shape, cx, cy, rx + 3, ry + 3)
    ref = np.median(L[ring], 0)
    d = np.linalg.norm(L - ref, axis=2)
    m = (inner & (d > thr)).astype(np.uint8)
    m = cv2.morphologyEx(m, cv2.MORPH_CLOSE, np.ones((5, 5), np.uint8))
    n, lbl, st, _ = cv2.connectedComponentsWithStats(m)
    if n > 1:
        keep = np.zeros_like(m, bool)
        big = st[1:, cv2.CC_STAT_AREA].max()
        for i in range(1, n):
            if st[i, cv2.CC_STAT_AREA] > 0.08 * big: keep |= lbl == i
        m = keep
    h, w = m.shape; ff = (m.astype(np.uint8) * 255).copy(); pad = np.zeros((h + 2, w + 2), np.uint8)
    cv2.floodFill(ff, pad, (0, 0), 128); m = m.astype(bool) | (ff == 0)
    return cv2.dilate(m.astype(np.uint8), np.ones((3, 3), np.uint8)) > 0

def eye_mask(im, cx, cy, rx, ry):
    L = lab(im[..., :3])
    inner = ellipse(im.shape, cx, cy, rx, ry, grow=3)
    zone = ellipse(im.shape, cx, cy, rx, ry, grow=16)
    ring = ellipse(im.shape, cx, cy, rx, ry, grow=24) & ~ellipse(im.shape, cx, cy, rx, ry, grow=18)
    ref = np.median(L[ring & (im[..., 3] > 200)], 0)
    d = np.linalg.norm(L - ref, axis=2)
    m = ((zone & (d > 26)) | inner).astype(np.uint8)
    n, lbl = cv2.connectedComponents(m)
    keep = np.isin(lbl, np.unique(lbl[inner & (m > 0)])) & (lbl > 0)
    h, w = keep.shape; ff = (keep.astype(np.uint8) * 255).copy(); pad = np.zeros((h + 2, w + 2), np.uint8)
    cv2.floodFill(ff, pad, (0, 0), 128); keep = keep | (ff == 0)
    return cv2.dilate(keep.astype(np.uint8), np.ones((3, 3), np.uint8)) > 0

def fill_all(im, regions, dil=7, flat=False):
    """comble toutes les zones d'un coup (bord commun propre), puis ajoute la micro-texture de fourrure voisine."""
    union = np.zeros(im.shape[:2], bool)
    for m, _ in regions: union |= m
    rgb = np.clip(im[..., :3], 0, 255).astype(np.uint8)
    m8 = cv2.dilate(union.astype(np.uint8), np.ones((dil, dil), np.uint8)) * 255
    base = cv2.inpaint(rgb, m8, 4 if dil < 7 else 11, cv2.INPAINT_TELEA).astype(np.float32)
    if flat:  # yeux derriere des lunettes : ton de plumes uni pris autour de l'oeil, leger degrade
        for m, _ in regions:
            ys, xs = np.where(m); cy, cx = ys.mean(), xs.mean(); ry = (ys.max() - ys.min()) / 2; rx = (xs.max() - xs.min()) / 2
            ring = ellipse(im.shape, cx, cy, rx, ry, grow=6) & ~ellipse(im.shape, cx, cy, rx, ry, grow=3)
            ref = np.median(im[..., :3][ring & (im[..., 0] > 150)], 0)
            mm = cv2.dilate(m.astype(np.uint8), np.ones((dil + 2, dil + 2), np.uint8)) > 0
            Yy = np.arange(im.shape[0])[:, None] * np.ones((1, im.shape[1]))
            shade = (1 - 0.10 * np.clip((cy - Yy) / ry, 0, 1))[..., None]
            base = np.where(mm[..., None], ref * shade, base)
    hp = im[..., :3] - cv2.GaussianBlur(im[..., :3], (0, 0), 2.2)
    tex = np.zeros_like(hp)
    for m, (dx, dy) in regions:
        mm = cv2.dilate(m.astype(np.uint8), np.ones((9, 9), np.uint8)) > 0
        tex[mm] = np.roll(np.roll(hp, dy, 0), dx, 1)[mm]
    w = np.clip(feather(cv2.dilate(m8, np.ones((3, 3), np.uint8)) > 0, 1.5) * 1.15, 0, 1)[..., None]
    out = im.copy()
    out[..., :3] = im[..., :3] * (1 - w) + (base + tex * 0.9) * w
    return out

def fill(im, mask, shift):
    """comble mask : inpaint (couleurs voisines) + micro-texture de fourrure copiee a cote."""
    rgb = np.clip(im[..., :3], 0, 255).astype(np.uint8)
    m8 = (cv2.dilate(mask.astype(np.uint8), np.ones((5, 5), np.uint8)) * 255)
    base = cv2.inpaint(rgb, m8, 9, cv2.INPAINT_TELEA).astype(np.float32)
    hp = im[..., :3] - cv2.GaussianBlur(im[..., :3], (0, 0), 2.2)
    dx, dy = shift
    hp_s = np.roll(np.roll(hp, dy, 0), dx, 1)
    out = im.copy()
    w = feather(m8 > 0, 2.0)[..., None]
    out[..., :3] = im[..., :3] * (1 - w) + (base + hp_s * 0.9) * w
    return out

def save(name, rgba, alpha, pivot, z, parts, ox=0, oy=0):
    a = np.clip(alpha, 0, 1) * (rgba[..., 3] / 255.0)
    ys, xs = np.where(a > 0.01)
    if len(xs) == 0: return
    x0, x1, y0, y1 = xs.min(), xs.max() + 1, ys.min(), ys.max() + 1
    out = np.dstack([np.clip(rgba[y0:y1, x0:x1, :3], 0, 255), a[y0:y1, x0:x1] * 255]).astype(np.uint8)
    Image.fromarray(out, 'RGBA').save(f'{OUT}/{name}.webp', 'WEBP', quality=90, method=6)
    parts.append(dict(n=name.split('-', 2)[-1], f=f'{name}.webp', x=int(x0), y=int(y0), w=int(x1 - x0), h=int(y1 - y0),
                      px=float(pivot[0]), py=float(pivot[1]), z=z))

def sprout_mask(im, rule, ymax):
    a = im[..., 3] > 20; h, w = a.shape
    Y = np.arange(h)[:, None] * np.ones((1, w))
    if rule == 'g>r':
        m = a & (Y < ymax) & (im[..., 1] > im[..., 0] + 4)
    else:
        m = a & (Y < ymax)
    m = cv2.morphologyEx(m.astype(np.uint8), cv2.MORPH_OPEN, np.ones((3, 3), np.uint8))
    n, lbl, st, _ = cv2.connectedComponentsWithStats(m)
    if n > 1:
        i = 1 + np.argmax(st[1:, cv2.CC_STAT_AREA]); m = lbl == i
    return m > 0

# ---------- vue de face ----------
def front(cid, c, manifest):
    im = load(f'{cid}0'); H, W = im.shape[:2]
    A = im[..., 3] > 8
    Y, X = np.mgrid[0:H, 0:W]
    parts = []; P = f'{cid}-f-'
    taken = np.zeros((H, W), bool)

    sp = sprout_mask(im, *c['sprout'])
    sy = int(np.where(sp)[0].max())
    spx = int(np.median(np.where(sp[sy - 6:sy])[1])) if sp[sy - 6:sy].any() else W // 2
    save(P + 'sprout', im, feather(cv2.dilate(sp.astype(np.uint8), np.ones((3, 3))) > 0, .8), (spx, sy - 4), 1, parts)

    # jambes / pattes
    if c.get('bloomer'):
        bl = colour_region(im, c['bloomer'], 26, within=A)
        body_lo = (Y < c['hip']) | bl
        for side, (x0, x1, piv) in c['legs'].items():
            leg = A & ~body_lo & (X >= x0) & (X < x1)
            ext = A & (X >= x0) & (X < x1) & (Y >= c['hip'] - 28) & ~leg  # recouvrement cache sous la culotte
            m = leg | ext
            save(P + f'leg{side}', im, feather(m, .7), piv, 2, parts)
            taken |= leg
    if c.get('feet'):
        f = c['feet']
        orange = (im[..., 0] > im[..., 1] + 25) & (im[..., 1] > im[..., 2] + 15)
        for side in ('L', 'R'):
            x0, x1, piv = f[side]
            m = A & orange & (Y > f['y']) & (X >= x0) & (X < x1)
            m = cv2.morphologyEx(m.astype(np.uint8), cv2.MORPH_CLOSE, np.ones((5, 5), np.uint8)) > 0
            save(P + f'foot{side}', im, feather(m, .7), piv, 7, parts)
            taken |= m

    # bras (en T sur la fiche)
    if c.get('arms'):
        blm = colour_region(im, c['bloomer'], 26, within=A) if c.get('bloomer') else np.zeros((H, W), bool)
        for side, a in c['arms'].items():
            band = A & ~blm & (Y >= a['y0']) & (Y < a['y1']) & ((X < a['x']) if side == 'L' else (X > a['x']))
            disc = A & ~blm & ellipse(im.shape, *a['piv'], a['r'], a['r'])
            m = band | disc
            save(P + f'arm{side}', im, feather(m, .8), a['piv'], 6, parts)
            taken |= band

    # corps (culotte comprise) : tout ce qui reste sous le cou, avec bande de recouvrement
    body = A & ~taken & (Y >= c['neck'] - 16) & ~sp
    body = cv2.morphologyEx(body.astype(np.uint8), cv2.MORPH_OPEN, np.ones((5, 5), np.uint8)) > 0
    save(P + 'body', im, feather(body, .6), (c['headPivot'][0], (c['hip'] or H - 40)), 3, parts)

    # tete : au-dessus du cou, sans la pousse
    head = A & (Y < c['neck']) & ~sp & ~taken
    soft = feather(head, .6)
    # bas de tete fondu dans la bande de recouvrement
    fade = np.clip((c['neck'] - Y) / 8.0, 0, 1)
    soft = np.where(Y > c['neck'] - 8, soft * fade, soft)
    # elements du visage
    face_masks = {}
    for side, e in c['eyes'].items():
        face_masks['eye' + side] = ((ellipse(im.shape, *e, grow=3) if c.get('eyeEllipse') else eye_mask(im, *e)), (0, int(2 * e[3] + 8)), e)
    if c.get('brows'):
        for side, b in c['brows'].items():
            face_masks['brow' + side] = (detail_mask(im, *b, thr=18), (0, -22), b)
    if c.get('mouth'):
        face_masks['mouth'] = (detail_mask(im, *c['mouth'], thr=20), (int(2 * c['mouth'][2] + 10), 0), c['mouth'])
    if c.get('beak'):
        bx, by, brx, bry = c['beak']
        orange = (im[..., 0] > im[..., 1] + 18) & (im[..., 1] > im[..., 2] + 18)
        bm = ellipse(im.shape, bx, by, brx, bry) & orange
        bm = cv2.morphologyEx(bm.astype(np.uint8), cv2.MORPH_CLOSE, np.ones((5, 5), np.uint8)) > 0
        bm = cv2.dilate(bm.astype(np.uint8), np.ones((3, 3), np.uint8)) > 0
        face_masks['beakTop'] = (bm & (Y < c['beakSplit'] + 3), (0, 0), None)
        face_masks['beakBot'] = (bm & (Y >= c['beakSplit'] - 3), (0, 0), None)
    holes = np.zeros((H, W), bool)
    clean = im.copy()
    clean = fill_all(im, [(m, shift) for k, (m, shift, e) in face_masks.items() if not k.startswith('beak')], dil=3 if c.get('eyeEllipse') else 7, flat=bool(c.get('eyeEllipse')))
    if c.get('beak'):
        # sous le bec : on garde le bec du haut fixe ; la piece du bas s'ouvre sur une bouche sombre
        pass
    save(P + 'head', clean, soft, c['headPivot'], 4, parts)
    for k, (m, shift, e) in face_masks.items():
        if k.startswith('eye'):
            cx, cy, rx, ry = e
            save(P + k, im, feather(m, 1.0), (cx, cy), 5, parts)
            # paupiere : fourrure comblee + ligne de cils
            lid = clean.copy()
            em = ellipse(im.shape, cx, cy, rx + 3, ry + 3)
            lash = np.zeros((H, W), np.uint8)
            cv2.ellipse(lash, (int(cx), int(cy - ry * .15)), (int(rx * .92), int(ry * .75)), 0, 25, 155, 255, max(2, int(rx * .09)))
            lw = feather(lash > 0, 1.0)[..., None]
            ink = np.array([62, 40, 32], np.float32)
            lid[..., :3] = lid[..., :3] * (1 - lw * .9) + ink * lw * .9
            # ombre douce sous le bord de la paupiere
            save(P + 'lid' + k[-1], lid, feather(em, 1.2), (cx, cy - ry - 3), 5.5, parts)
        elif k.startswith('brow'):
            save(P + k, im, feather(m, .8), (e[0], e[1]), 5.6, parts)
        elif k == 'mouth':
            ys = np.where(m)[0]
            save(P + 'mouth', im, feather(m, .9), (e[0], ys.min() + 2), 5.2, parts)
        elif k.startswith('beak'):
            ys = np.where(m)[0]
            save(P + k, im, feather(m, .7), (c['beak'][0], c['beakSplit']), 5.3 if k == 'beakTop' else 5.2, parts)
    manifest.setdefault(cid, {})['front'] = dict(w=W, h=H, parts=sorted(parts, key=lambda p: p['z']))

# ---------- profils ----------
def profile(cid, v, c, manifest):
    im = load(f'{cid}{v}'); H, W = im.shape[:2]
    A = im[..., 3] > 8; Y, X = np.mgrid[0:H, 0:W]
    parts = []; P = f'{cid}-p{v}-'
    taken = np.zeros((H, W), bool)
    if c.get('bloomer'):
        bl = colour_region(im, c['bloomer'], 26, within=A)
        leg = A & ~((Y < c['hip']) | bl)
        n, lbl, st, _ = cv2.connectedComponentsWithStats(leg.astype(np.uint8))
        if n > 1: leg = lbl == 1 + np.argmax(st[1:, cv2.CC_STAT_AREA])
        xs = np.where(leg)[1]; piv = (float(np.median(xs)), c['hip'] - 6)
        ext = A & (Y >= c['hip'] - 28) & (X >= xs.min()) & (X <= xs.max()) & ~leg
        save(P + 'leg', im, feather(leg | ext, .7), piv, 2, parts)
        taken |= leg
    if c.get('feet'):
        orange = (im[..., 0] > im[..., 1] + 25) & (im[..., 1] > im[..., 2] + 15)
        f = A & orange & (Y > c['feet'])
        f = cv2.morphologyEx(f.astype(np.uint8), cv2.MORPH_CLOSE, np.ones((5, 5), np.uint8)) > 0
        xs = np.where(f)[1]
        save(P + 'leg', im, feather(f, .7), (float(np.median(xs)), c['feet'] + 5), 7, parts)
        taken |= f
    body = A & ~taken & (Y >= c['neck'] - 18)
    save(P + 'body', im, feather(body, .6), (W / 2, H - 60), 3, parts)
    head = A & (Y < c['neck']) & ~taken
    fade = np.clip((c['neck'] - Y) / 8.0, 0, 1)
    soft = feather(head, .6); soft = np.where(Y > c['neck'] - 8, soft * fade, soft)
    xs = np.where(A[c['neck'] - 4])[0]
    save(P + 'head', im, soft, (float(xs.mean()) if len(xs) else W / 2, c['neck']), 4, parts)
    manifest[cid][f'p{v}'] = dict(w=W, h=H, parts=sorted(parts, key=lambda p: p['z']))

manifest = {}
for cid, c in FRONT.items():
    front(cid, c, manifest)
    for v in (1, 3):
        profile(cid, v, PROFILE[cid], manifest)
json.dump(manifest, open(f'{OUT}/rig.json', 'w'), indent=1)
print('ok', sum(len(v['parts']) for c in manifest.values() for v in c.values()), 'couches')
