# python3 mix.py <audio.json> <audio_dir> <nframes> <out.wav>
import json,sys,subprocess,numpy as np,os
js,adir,nf,out=sys.argv[1],sys.argv[2],int(sys.argv[3]),sys.argv[4]
SR=48000;FPS=30;D=json.load(open(js));T0=D['T0'];dur=nf/FPS;N=int(dur*SR)+SR
cache={}
def load(src,rate):
    k=(src,round(rate,3))
    if k not in cache:
        af=['-af',f'atempo={rate}'] if abs(rate-1)>1e-3 else []
        raw=subprocess.run(['ffmpeg','-loglevel','error','-i',os.path.join(adir,src),*af,'-f','f32le','-ac','2','-ar',str(SR),'-'],capture_output=True,check=True).stdout
        cache[k]=np.frombuffer(raw,np.float32).reshape(-1,2)
    return cache[k]
ev=D['log'];mix=np.zeros((N,2),np.float32)
els={}
for e in ev:
    els.setdefault(e['id'],[]).append(e)
for i,L in els.items():
    vols=[];segs=[];cur=None;meta=None
    for e in L:
        t=(e['t']-T0)/1000
        if e['ev']=='play':
            meta=e;cur=(t,e);vols.append((t,e['vol']))
        elif e['ev']=='pause' and cur:
            segs.append((cur[0],t,cur[1]));cur=None
        elif e['ev']=='vol': vols.append((t,e['vol']))
    if cur: segs.append((cur[0],dur,cur[1]))
    vols.sort(key=lambda x:x[0]);vt=np.array([v[0] for v in vols]);vv=np.array([v[1] for v in vols])
    for (a,b,e) in segs:
        if a>=dur: continue
        buf=load(e['src'],e['rate']);off=int(e['off']/e['rate']*SR) if e['off']>0.001 else 0
        s0=int(a*SR);s1=min(int(b*SR),N)
        L_=s1-s0
        if e['loop']:
            idx=(off+np.arange(L_))%len(buf);seg=buf[idx]
        else:
            seg=buf[off:off+L_]
        if len(seg)==0: continue
        tt=(s0+np.arange(len(seg)))/SR
        g=np.interp(tt,vt,vv).astype(np.float32)
        # 5 ms fade at a cut
        mix[s0:s0+len(seg)]+=seg*g[:,None]
mix=mix[:int(dur*SR)]
pk=np.abs(mix).max();print('peak',pk)
pass
over=np.abs(mix).max(axis=1)>0.9
print('seconds over 0.9:',sorted(set((np.nonzero(over)[0]//SR).tolist()))[:40])
mix.astype('<f4').tofile(out+'.f32')
subprocess.run(['ffmpeg','-loglevel','error','-y','-f','f32le','-ar',str(SR),'-ac','2','-i',out+'.f32','-af','loudnorm=I=-16:TP=-1.5:LRA=11,alimiter=limit=0.89:attack=4:release=60:level=disabled','-c:a','pcm_s16le',out],check=True)
os.remove(out+'.f32');print('ok',len(mix)/SR,'s')
