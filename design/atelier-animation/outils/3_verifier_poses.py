"""Recompose les couches (pose de repos = identite, et poses de test) pour verifier les raccords."""
import json, sys, math
from PIL import Image, ImageDraw
D = sys.argv[1] if len(sys.argv) > 1 else 'out'
M = json.load(open(f'{D}/rig.json'))

def place(canvas, p, pose, ox, oy):
    im = Image.open(f"{D}/{p['f']}")
    t = pose.get(p['n'], {})
    r = t.get('r', 0); sx = t.get('sx', 1); sy = t.get('sy', 1); dx = t.get('x', 0); dy = t.get('y', 0)
    # parent: head children follow head
    par = t.get('parent')
    w, h = im.size
    if sx != 1 or sy != 1:
        im = im.resize((max(1, round(w * sx)), max(1, round(h * sy))), Image.LANCZOS)
    # position of pivot within scaled image
    px = (p['px'] - p['x']) * sx; py = (p['py'] - p['y']) * sy
    big = Image.new('RGBA', (im.width * 3, im.height * 3), (0, 0, 0, 0))
    big.paste(im, (im.width, im.height))
    cx, cy = im.width + px, im.height + py
    big = big.rotate(-r, resample=Image.BICUBIC, center=(cx, cy))
    X = ox + p['px'] + dx - cx; Y = oy + p['py'] + dy - cy
    canvas.alpha_composite(big, (int(round(X)), int(round(Y))))

def render(cid, view, pose, bg=(110, 150, 200)):
    v = M[cid][view]
    c = Image.new('RGBA', (v['w'] + 200, v['h'] + 60), bg + (255,))
    for p in v['parts']:
        if p['n'].startswith('lid') and p['n'] not in pose: continue
        place(c, p, pose, 100, 30)
    return c

FACEKIDS = ('eyeL', 'eyeR', 'lidL', 'lidR', 'browL', 'browR', 'mouth', 'beakTop', 'beakBot')
def front_pose(cid, head_r=0, arm=0, mouth_sy=1, lids=None):
    pose = {'armL': {'r': -arm}, 'armR': {'r': arm}}
    if mouth_sy != 1: pose['mouth'] = {'sy': mouth_sy}
    if lids is not None:
        pose['lidL'] = {'sy': lids}; pose['lidR'] = {'sy': lids}
    return pose

rows = []
for cid in M:
    ims = [render(cid, 'front', {}),
           render(cid, 'front', front_pose(cid, arm=55, mouth_sy=.25, lids=1)),
           render(cid, 'front', front_pose(cid, arm=-25, mouth_sy=1.3, lids=.5)),
           render(cid, 'p1', {}), render(cid, 'p3', {'leg': {'r': 18}})]
    W = sum(i.width for i in ims); H = max(i.height for i in ims)
    r = Image.new('RGBA', (W, H), (255, 255, 255, 255)); x = 0
    for i in ims: r.paste(i, (x, 0)); x += i.width
    rows.append(r)
W = max(r.width for r in rows); H = sum(r.height for r in rows)
sheet = Image.new('RGBA', (W, H), 'white'); y = 0
for r in rows: sheet.paste(r, (0, y)); y += r.height
sheet.convert('RGB').save(f'{D}/check.jpg', quality=85)
# a la meme echelle pour comparer : original vs recompose
for cid in M:
    orig = Image.open(f'{sys.argv[2] if len(sys.argv) > 2 else "_travail"}/src/{cid}0.png').convert('RGBA'); v = M[cid]['front']
    rec = render(cid, 'front', {}).crop((100, 30, 100 + v['w'], 30 + v['h']))
    bg = Image.new('RGBA', orig.size, (110, 150, 200, 255)); bg.alpha_composite(orig)
    import numpy as np
    d = np.abs(np.array(bg).astype(int) - np.array(rec).astype(int))[..., :3].max(2)
    print(cid, 'ecart moyen', round(d.mean(), 2), 'pixels >40 :', int((d > 40).sum()))
print(sheet.size)
