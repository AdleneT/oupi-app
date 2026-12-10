"""Calcule l'enveloppe de la voix (volume par image, 30 i/s) pour animer la bouche des marionnettes.
    python3 enveloppe.py   -> voix/enveloppes.js
"""
import json, subprocess, pathlib, numpy as np
HERE = pathlib.Path(__file__).resolve().parent
FPS = 30
env = {}
for f in sorted((HERE / 'voix').glob('*.mp3')):
    raw = subprocess.run(['ffmpeg', '-v', 'error', '-i', str(f), '-ac', '1', '-ar', '24000', '-f', 's16le', '-'], capture_output=True).stdout
    a = np.frombuffer(raw, np.int16).astype(np.float32) / 32768
    n = 24000 // FPS
    k = len(a) // n
    rms = np.sqrt((a[:k * n].reshape(k, n) ** 2).mean(1))
    rms = rms / max(1e-6, np.percentile(rms, 97))
    env[f.stem] = [round(float(min(1.2, v)), 3) for v in rms]
(HERE / 'voix' / 'enveloppes.js').write_text('const ENV=' + json.dumps(env) + ';\n')
print({k: len(v) for k, v in env.items()})
