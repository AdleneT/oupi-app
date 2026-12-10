import os, sys
REF = os.path.join(os.path.dirname(__file__), '..', '..', 'reference')
W = sys.argv[1] if len(sys.argv) > 1 else '_travail'
import numpy as np, cv2
from PIL import Image
im=np.array(Image.open(REF+'/parc-bande.jpg').convert('RGB')).astype(np.float32)
H,W=im.shape[:2]
SHIFT={'lala':(260,0),'oupi':(-420,30),'totu':(-200,60),'ibou':(-260,40)}
out=im.copy()
union=np.zeros((H,W),np.uint8)
regions=[]
BOX={'lala':(315,250,510,510),'oupi':(610,105,1000,615),'totu':(1050,170,1215,450),'ibou':(1205,315,1425,590)}
for k,b in BOX.items():
    m=np.zeros((H,W),np.uint8);mm=np.array(Image.open(f'{W}/park/m_{k}.png'))
    m[b[1]:b[3],b[0]:b[2]]=(mm>60).astype(np.uint8)
    ff=(m*255).copy();pad=np.zeros((H+2,W+2),np.uint8);cv2.floodFill(ff,pad,(0,0),128);m=m|(ff==0)
    if k=='ibou':  # aile levee mal detectee : enveloppe convexe (aile + creux comblés)
        cnts,_=cv2.findContours(m.astype(np.uint8),cv2.RETR_EXTERNAL,cv2.CHAIN_APPROX_SIMPLE)
        hull=cv2.convexHull(np.vstack(cnts));cv2.fillPoly(m,[hull],1)
    m=cv2.dilate(m,cv2.getStructuringElement(cv2.MORPH_ELLIPSE,(15,15)))
    regions.append((m>0,SHIFT[k]));union|=m
# structure : inpaint multi-echelle (grossier puis fin)
rgb=np.clip(im,0,255).astype(np.uint8)
small=cv2.resize(rgb,(W//4,H//4),interpolation=cv2.INTER_AREA)
msmall=cv2.dilate(cv2.resize(union*255,(W//4,H//4),interpolation=cv2.INTER_NEAREST),np.ones((3,3),np.uint8))
coarse=cv2.inpaint(small,msmall,6,cv2.INPAINT_TELEA)
coarse=cv2.resize(coarse,(W,H),interpolation=cv2.INTER_CUBIC).astype(np.float32)
fine=cv2.inpaint(rgb,union*255,6,cv2.INPAINT_TELEA).astype(np.float32)
# pres du bord : fin ; au coeur : grossier (evite les trainees)
dist=cv2.distanceTransform(union,cv2.DIST_L2,5)
t=np.clip(dist/30,0,1)[...,None]
base=fine*(1-t)+cv2.GaussianBlur(coarse,(0,0),3)*t
hp=im-cv2.GaussianBlur(im,(0,0),2.0)
tex=np.zeros_like(hp)
gx=cv2.Sobel(cv2.GaussianBlur(im.mean(2),(0,0),1.5),cv2.CV_32F,1,0);gy=cv2.Sobel(cv2.GaussianBlur(im.mean(2),(0,0),1.5),cv2.CV_32F,0,1)
edge=np.sqrt(gx*gx+gy*gy)
calm=np.clip(1-(edge-20)/40,0,1)[...,None]  # pas de texture prise sur des contours (evite les fantomes)
hpc=np.clip(hp,-7,7)*calm
for m,(dx,dy) in regions:
    tex[m]=np.roll(np.roll(hpc,dy,0),dx,1)[m]
green=np.clip((base[...,1]-base[...,2]-5)/25,0,1)[...,None]  # grain seulement dans l'herbe, jamais dans le ciel
tex=tex*green
w=np.clip(cv2.GaussianBlur(union.astype(np.float32),(0,0),2)*1.2,0,1)[...,None]
out=im*(1-w)+(base+tex)*w
Image.fromarray(np.clip(out,0,255).astype(np.uint8)).save(W+'/park/clean.png')
np.save(W+'/park/union.npy',union)
