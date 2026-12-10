// Photographie chaque visuel de visuels.html à sa taille exacte.
//   node render.js            -> tous les visuels
//   node render.js teasing    -> seulement ceux dont le nom contient « teasing »
// Sortie : ../visuels/<groupe>/<nom>.jpg (et .png pour les avatars).
const {chromium}=require('playwright');
const path=require('path'),fs=require('fs');
const only=process.argv[2]||'';
(async()=>{
  const b=await chromium.launch();
  const p=await b.newPage({viewport:{width:2700,height:1600}});
  const errs=[];p.on('pageerror',e=>errs.push(e.message));p.on('requestfailed',r=>errs.push('échec '+r.url()));
  await p.goto('file://'+path.join(__dirname,'visuels.html'));
  await p.evaluate(()=>document.fonts.ready);await p.waitForTimeout(500);
  const list=await p.$$eval('.d',els=>els.map(e=>[e.dataset.name,e.dataset.group]));
  for(let i=0;i<list.length;i++){const [name,group]=list[i];if(only&&!name.includes(only))continue;
    const dir=path.join(__dirname,'..','visuels',group);fs.mkdirSync(dir,{recursive:true});
    const el=p.locator('.d').nth(i);
    if(name.startsWith('profil-avatar'))await el.screenshot({path:path.join(dir,name+'.png')});
    else await el.screenshot({path:path.join(dir,name+'.jpg'),type:'jpeg',quality:90});
    console.log(group,name)}
  if(errs.length)console.log('ERREURS',errs);
  await b.close();
})();
