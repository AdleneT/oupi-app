// node rec.js <h|v> <outdir> [--test 1,5,20] [--sh 0.56]
const {chromium}=require('playwright');const fs=require('fs');
const [orient,out]=process.argv.slice(2);const ti=process.argv.indexOf('--test');
const tests=ti>0?process.argv[ti+1].split(',').map(Number):null;
const shi=process.argv.indexOf('--sh');const sh=shi>0?process.argv[shi+1]:null;
const V=orient==='v',W=V?720:1280,H=V?1280:720,FPS=30;
(async()=>{fs.mkdirSync(out,{recursive:true});
 const b=await chromium.launch();const ctx=await b.newContext({viewport:{width:W,height:H},deviceScaleFactor:1.5});
 const p=await ctx.newPage();const errs=[];p.on('pageerror',e=>errs.push(String(e)));p.on('console',m=>m.type()==='error'&&errs.push(m.text()));
 await p.clock.install({time:0});
 await p.goto('http://127.0.0.1:8765/index.html',{waitUntil:'load'});
 if(V)await p.evaluate(sh=>{const S=+sh||600,T=Math.round((1280-S)/2),d=document.documentElement;d.classList.add('vert');d.style.setProperty('--sh',S+'px');d.style.setProperty('--st',T+'px');
 const a=document.getElementById('vtop'),b=document.getElementById('vbot');a.style.top='0';a.style.height=T+'px';b.style.top=(T+S)+'px';b.style.height=(1280-T-S)+'px';},sh);
 await p.evaluate(()=>document.fonts.ready);await p.waitForTimeout(1500);const now=await p.evaluate(()=>Date.now());await p.clock.pauseAt(now+1000);await p.clock.runFor(300);const T0=await p.evaluate(()=>performance.now());
 await p.evaluate(()=>document.getElementById('go').click());
 let ms=0,endAt=null;const total=tests?Math.max(...tests)*FPS+1:1e9;
 for(let i=0;i<total;i++){
  const tgt=Math.round(i*1000/FPS);if(tgt>ms){await p.clock.runFor(tgt-ms);ms=tgt}
  await p.evaluate(()=>window.__sample());
  if(tests){if(tests.includes(i/FPS))await p.screenshot({path:`${out}/t${String(i/FPS).padStart(4,'0')}.jpg`,type:'jpeg',quality:85})}
  else await p.screenshot({path:`${out}/${String(i).padStart(5,'0')}.jpg`,type:'jpeg',quality:92});
  if(i%30===0){const e=await p.evaluate(()=>!document.getElementById('end').hidden);if(e&&endAt===null)endAt=i;
   if(i%900===0)console.log('frame',i,'end',endAt);}
  if(endAt!==null&&i>=endAt+FPS*3)break;
  if(i>FPS*300)break;
 }
 const log=await p.evaluate(()=>window.__AUD);fs.writeFileSync(`${out}/audio.json`,JSON.stringify({ms,T0,log,errs}));
 const t0=await p.evaluate(()=>0);console.log('done frames',ms,'ms; end at frame',endAt,'errors',errs.slice(0,5));await b.close()})();
