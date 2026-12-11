// Fabrique les vidéos verticales 1080x1920 à partir de video.html (image par image) + les voix ElevenLabs.
//   node video.js                 -> toutes les vidéos
//   node video.js oupi-presente   -> une seule
//   node video.js lancement --test 2.5,6  -> seulement des images fixes à ces instants (vérification)
//   ajouter --h pour la version horizontale 1920x1080 (YouTube) -> ../videos/horizontal/<nom>.mp4
const {chromium}=require('playwright');
const path=require('path'),fs=require('fs'),os=require('os'),{execFileSync}=require('child_process');
const ALL=['oupi-presente','lala-presente','totu-presente','ibou-presente','lancement'];
const args=process.argv.slice(2);const ti=args.indexOf('--test');const test=ti>=0?args[ti+1].split(',').map(Number):null;
const names=args.filter((a,i)=>!a.startsWith('--')&&(ti<0||i!==ti+1));
const H=args.includes('--h');const VW=H?1920:1080,VH=H?1080:1920;
const LINES=Object.fromEntries(JSON.parse(fs.readFileSync(path.join(__dirname,'repliques.json'))).map(([k,,t])=>[k,t]));
const OUT=path.join(__dirname,'..','videos',H?'horizontal':'');fs.mkdirSync(OUT,{recursive:true});
(async()=>{
  const b=await chromium.launch();
  for(const name of (names.length?names:ALL)){
    const p=await b.newPage({viewport:{width:VW,height:VH}});
    const errs=[];p.on('pageerror',e=>errs.push(e.message));p.on('requestfailed',r=>errs.push('échec '+r.url()));
    await p.goto('file://'+path.join(__dirname,'video.html'));await p.evaluate(()=>document.fonts.ready);await p.waitForTimeout(300);
    const info=await p.evaluate(([n,l,o])=>setup(n,l,o),[name,LINES,H?'h':'v']);
    const N=Math.ceil(info.total*30);
    const tmp=fs.mkdtempSync(path.join(os.tmpdir(),'oupi-'));
    if(test){
      // les instants demandés : on joue toutes les images avant (la bouche est lissée d'une image à l'autre)
      const want=new Set(test.map(s=>Math.round(s*30)));
      for(let i=0;i<=Math.max(...want);i++){await p.evaluate(i=>frame(i),i);if(want.has(i))await p.screenshot({path:path.join(OUT,`_test-${name}-${(i/30).toFixed(1)}.jpg`),type:'jpeg',quality:80})}
      console.log(name,'test',errs);await p.close();continue}
    for(let i=0;i<N;i++){await p.evaluate(i=>frame(i),i);await p.screenshot({path:path.join(tmp,`f${String(i).padStart(5,'0')}.jpg`),type:'jpeg',quality:92})}
    await p.close();
    const a=['-y','-v','error','-framerate','30','-i',path.join(tmp,'f%05d.jpg')];
    info.audio.forEach(([k])=>a.push('-i',path.join(__dirname,'voix',k+'.mp3')));
    const fl=info.audio.map(([k,s],j)=>`[${j+1}:a]adelay=${Math.round(s*1000)}:all=1[a${j}]`).join(';')+';'+info.audio.map((_,j)=>`[a${j}]`).join('')+`amix=inputs=${info.audio.length}:normalize=0,apad[aout]`;
    a.push('-filter_complex',fl,'-map','0:v','-map','[aout]','-t',(N/30).toFixed(2),'-c:v','libx264','-preset','medium','-crf','21','-pix_fmt','yuv420p','-c:a','aac','-b:a','160k','-movflags','+faststart',path.join(OUT,name+'.mp4'));
    execFileSync('ffmpeg',a,{stdio:'inherit'});
    fs.rmSync(tmp,{recursive:true});
    console.log(name,N,'images',errs.length?errs:'');
  }
  await b.close();
})();
