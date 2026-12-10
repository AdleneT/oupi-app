"""Detecte les personnages d'origine dans l'image du parc (rembg, modele isnet-general-use)."""
import os, sys
import numpy as np
from PIL import Image
from rembg import remove, new_session
REF = os.path.join(os.path.dirname(__file__), '..', '..', 'reference')
W = sys.argv[1] if len(sys.argv) > 1 else '_travail'
os.makedirs(W + '/park', exist_ok=True)
s = new_session('isnet-general-use')
im = Image.open(f'{REF}/parc-bande.jpg').convert('RGB')
BOX = {'lala': (315, 250, 510, 510), 'oupi': (610, 105, 1000, 615), 'totu': (1050, 170, 1215, 450), 'ibou': (1205, 315, 1425, 590)}
for k, b in BOX.items():
    m = np.array(remove(im.crop(b), session=s, only_mask=True, post_process_mask=True))
    Image.fromarray(m).save(f'{W}/park/m_{k}.png')
