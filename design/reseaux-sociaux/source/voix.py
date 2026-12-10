"""Génère les répliques des vidéos avec ElevenLabs (clé injectée par le proxy, jamais dans le dépôt).
    python3 voix.py          -> crée voix/<id>.mp3 pour chaque ligne de LINES qui n'existe pas encore
"""
import json, subprocess, sys, pathlib
HERE = pathlib.Path(__file__).resolve().parent
V = {'oupi': ('FGY2WhTYpPnrIDTdsKH5', 1.05, .35), 'lala': ('cgSgspJ2msm6clMCkdW9', 1.0, .45),
     'totu': ('bIHbv24MWmeRgasZH58o', .82, .5), 'ibou': ('pqHfZKP75CvOlQylNhV4', .92, .55)}
LINES = json.load(open(HERE / 'repliques.json'))
for lid, who, txt in LINES:
    out = HERE / 'voix' / f'{lid}.mp3'
    if out.exists() and '-f' not in sys.argv:
        continue
    vid, speed, stab = V[who]
    body = json.dumps({"text": txt, "model_id": "eleven_multilingual_v2", "language_code": "fr",
                       "voice_settings": {"stability": stab, "similarity_boost": .75, "style": .4, "use_speaker_boost": True, "speed": speed}})
    r = subprocess.run(["curl", "-sS", "-m", "90", "-X", "POST", "-H", "xi-api-key: proxy-injected", "-H", "Content-Type: application/json",
                        f"https://api.elevenlabs.io/v1/text-to-speech/{vid}?output_format=mp3_44100_128", "-d", body, "-o", str(out), "-w", "%{http_code}"],
                       capture_output=True, text=True)
    print(lid, r.stdout, r.stderr[:200])
