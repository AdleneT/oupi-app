import os, sys
REF = os.path.join(os.path.dirname(__file__), '..', '..', 'reference') + '/'
W = sys.argv[1] if len(sys.argv) > 1 else '_travail'
os.makedirs(W + '/src', exist_ok=True)
from PIL import Image, ImageDraw, ImageFilter
import numpy as np
from rembg import remove,new_session
s=new_session('isnet-general-use')
CUTS={'oupi':('oupi-turnaround.jpg',[(0,542),(542,805),(805,1262),(1262,1535)]),
      'totu':('totu-turnaround.jpg',[(33,476),(476,827),(827,1238),(1238,1600)]),
      'lala':('lala-turnaround.jpg',[(0,524),(524,804),(804,1251),(1251,1536)]),
      'ibou':('papi-ibou-turnaround.jpg',[(0,480),(480,800),(800,1208),(1208,1536)])}
for n,(f,cuts) in CUTS.items():
    im=Image.open(REF+f).convert('RGB');H=im.height
    for i,(x0,x1) in enumerate(cuts):
        c=im.crop((x0,0,x1,H))
        m=remove(c,session=s,only_mask=True,post_process_mask=True).convert('L')
        a=np.array(m).astype(float)
        solid=(a>110).astype('uint8')*255
        pm=Image.fromarray(solid,'L');pad=Image.new('L',(pm.width+4,pm.height+4),0);pad.paste(pm,(2,2))
        ImageDraw.floodfill(pad,(0,0),128);holes=np.array(pad)[2:-2,2:-2]==0
        a[holes]=255
        # keep only largest blob region: drop stray bits from neighbours via bbox of main mass
        a[a<25]=0
        rgb=np.array(c).astype(float)
        # de-fringe: pull edge colours away from the cream background
        bg=np.array([250,246,240.]);al=a[...,None]/255
        fg=np.where(al>0.05,(rgb-bg*(1-al))/np.maximum(al,0.05),rgb)
        fg=np.clip(fg,0,255)
        out=np.dstack([fg,a]).astype('uint8');o=Image.fromarray(out,'RGBA');o=o.crop(o.getbbox())
        
        o.save(f'{W}/src/{n}{i}.png');print(n,i,o.size,int(holes.sum()))
