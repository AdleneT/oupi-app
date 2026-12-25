import sys,re
src,dst=sys.argv[1],sys.argv[2]
h=open(src,encoding='utf-8').read()
h=h.replace('<link rel="preconnect" href="https://fonts.googleapis.com">','')
h=re.sub(r'<link href="https://fonts.googleapis.com[^>]*>','',h)
h=h.replace('https://cdnjs.cloudflare.com/ajax/libs/gsap/3.12.5/gsap.min.js','gsap.min.js')
assert 'cdnjs' not in h and 'googleapis' not in h
hook=r'''<style>
@font-face{font-family:Fredoka;src:url(Fredoka.ttf);font-weight:300 700}
@font-face{font-family:Nunito;src:url(Nunito.ttf);font-weight:200 1000}
html,body{margin:0;overflow:hidden;background:#0A0C22}
header,.epbar,footer{display:none!important}
section.band{padding:0!important}section.band~section{display:none!important}.wrap{max-width:none!important}
.stage{position:fixed!important;left:0;top:var(--st,0px);width:100vw!important;height:var(--sh,100vh)!important;max-height:none!important;min-height:0!important;aspect-ratio:auto!important;border-radius:0!important;box-shadow:none!important}
html.vert body{background:linear-gradient(#141A33,#26305A 55%,#141A33)}
html.vert .stage{border-radius:0!important}
html.vert #subs{font-size:22px}html.vert #prompt{font-size:22px}
#vtop,#vbot{display:none}
html.vert #vtop,html.vert #vbot{display:flex;position:fixed;left:0;right:0;flex-direction:column;align-items:center;justify-content:center;text-align:center;color:#F4EFE6;font-family:Fredoka,sans-serif}
#vtop h1{margin:0;font:700 64px/1.05 Fredoka,sans-serif;color:#FFE6A0;text-shadow:0 0 24px rgba(255,210,90,.55),0 4px 0 #6B3A1E}
#vtop p,#vbot p{margin:12px 0 0;font:600 27px Fredoka,sans-serif;opacity:.9}
#vbot b{font:700 42px Fredoka,sans-serif;color:#FFE6A0}
</style>
<script>
window.__AUD=[];window.__EL={};let __n=0;
const P=HTMLMediaElement.prototype;
P.play=function(){if(!this.__id){this.__id=++__n;window.__EL[this.__id]=this}
 __AUD.push({ev:'play',id:this.__id,src:(this.getAttribute('src')||this.src).split('/').pop(),t:performance.now(),off:this.currentTime,rate:this.playbackRate,loop:this.loop,vol:this.volume});return Promise.resolve()};
P.pause=function(){if(this.__id)__AUD.push({ev:'pause',id:this.__id,t:performance.now()})};
window.__sample=function(){const t=performance.now();for(const id in __EL){const a=__EL[id];if(a.__lv!==a.volume){a.__lv=a.volume;__AUD.push({ev:'vol',id:+id,t,vol:a.volume})}}};
</script>'''
h=h.replace('</head>',hook+'\n</head>',1)
h=h.replace('<body>','<body><div id="vtop"><h1>La Pousse<br>Magique de Noël</h1><p>avec Oupi, Lala, Totu et Papi Ibou</p></div><div id="vbot"><b>Oupi et ses amis</b><p>Bientôt disponible</p></div>',1)
open(dst,'w',encoding='utf-8').write(h)
