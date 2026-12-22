const fs=require('fs'), sharp=require('sharp'),{chromium}=require('playwright');
const {pathToFileURL}=require("url");
const base=pathToFileURL(process.cwd()+'/').href;
const ink='#071523',mint='#a1f4e8',ice='#e5f7f5';
const css=`*{box-sizing:border-box}body{margin:0;overflow:hidden;font-family:"Helvetica Neue",Arial,sans-serif;-webkit-font-smoothing:antialiased}main{position:relative;overflow:hidden;}img{display:block;object-fit:cover}b{font-weight:700;letter-spacing:-.062em}i{font:italic 1.02em/1 Georgia;letter-spacing:-.066em}p{margin:0;font-weight:400;letter-spacing:-.022em;line-height:1.32}.t{line-height:.99;letter-spacing:-.056em;white-space:nowrap}.small{font:500 12px Menlo;letter-spacing:.1em;text-transform:uppercase}.shot{background:#1e1e1e;border-radius:22px;box-shadow:0 0 0 1px #ffffff40,0 32px 54px -14px #02092861,0 8px 20px -2px #06152530;overflow:hidden}.frame{box-shadow:0px 15px 36px -10px #02091d66,0 0 0 1px #ffffff40;overflow:hidden} `;
const pos=(x,y,w,h)=>`position:absolute;left:${x}px;top:${y}px;width:${w}px;${h?'height:'+h+'px;':''}`;
const el=(x,y,w,html,style='',c='')=>`<div class="${c}" style="${pos(x,y,w)}${style}">${html}</div>`;
const photo=(id,x,y,w,h,style='',cl='')=>`<img class="${cl}" style="${pos(x,y,w,h)}${style}" src="${String(id).includes('.')?id:'Source/'+id+'.png'}">`;
const sig=(x,y,w,light=false)=>photo('Brand/Signature-'+(light?'Ink':'White')+'.svg',x,y,w);
const title=(x,y,w,size,a,b,col)=>el(x,y,w,`<b>${a}</b><br><i style="color:${col}">${b}</i>`,`font-size:${size}px`,'t');
const para=(x,y,w,size,copy)=>el(x,y,w,`<p>${copy}</p>`,`font-size:${size}px;opacity:.86`);
const screen=(id,x,y,w,h)=>el(x,y,w,photo(id,0,0,w),`height:${h}px`,'shot');
const darkBG='radial-gradient(ellipse at 96% 12%,#195c6b99,transparent 56%),radial-gradient(ellipse at 83% 103%,#483670aa,transparent 54%),#071523';
const lightBG='radial-gradient(ellipse at 95% 20%,#caf3ee,transparent 60%),linear-gradient(140deg,#faf9f3,#e1e9f8)';
const store=[
 ['Search','Find that','one shot.','Search your Photos library by person, place, date or subject.',[2,0,8],false],
 ['Browse','Choose','your shots.','Tag each moment as an opener, a cutaway or a payoff.',[3,4,5],true],
 ['Draft','Start with','a draft.','Get a shot list and edit the opening line and caption.',[0,1,4],false],
 ['Carousel','Plan a','carousel.','Lock the photos you love and swap in a different shot for any open spot.',[2,6,7],true],
 ['Export','Five shots.','One reel.','Preview your edit and export a vertical MP4 on your Mac.',[0,4,8],false]
];
function strip(ids,x,y,s,light){
return ids.map((id,i)=>photo(id,x+i*(s+8),y,s,s*1.04,`border-radius:10px;`)).join('')+
el(x,y+s*1.04+13,s*3+16,`<div style="width:33%;height:100%;background:${light?'#08695f':mint};margin:auto"></div>`,`opacity:.6;height:2px; background:${light?'#142b4530':'#ffffff45'}`);
}
function storeLayout([id,a,b,sub,ids,light],i){
const tone=light?'#006960':mint;
const h=id==='Draft'?478:568;
const ux=id==='Export'?screen(id,604,112,758,668):screen(id,534,450-h/2,850,h);
return [light?lightBG:darkBG,sig(66,58,270,light)+
title(66,224,460,85,a,b,tone)+para(70,440,395,29,sub)+strip(ids,70,650,121,light)+ux];
}
const adDefs=[
 ['Search','Find that','one shot.','Search your Photos library by place, date or subject on Mac.'],
 ['Reel','Five shots.','One reel.','Make a vertical video from your favorite photos and clips on Mac.'],
 ['Local','Your photos.','Your Mac.','Find shots and plan posts locally. Your originals stay in place.'],
 ['Product','From library','to reel.','Pick your shots and preview a vertical MP4 on Mac.']
];
function fan(cx,cy,s){
return [2,8,0].map((id,j)=>photo(id,cx-s*.5+[-.42,.42,0][j]*s,cy-s*.65+[.03,.04,0][j]*s,s,1.3*s,`border-radius:${s*.06}px;transform:rotate(${[-14,15,-3][j]}deg);border:${s*.014}px solid #f9faf7`,'frame')).join('');
}
function film(x,y,w,h){
return [0,1,4,5,8].map((id,i)=>photo(id,x+i*(w+9),y+[.11,0,.06,0,.11][i]*h,w,h,`border-radius:${w*.1}px`,'frame')).join('');
}
function ad([id,a,b,sub],W,H) {
const light=id==='Reel',wide=W>H,story=H>1600,square=H===W;
const bg=light?lightBG:darkBG,accent=light?'#006960':mint;
let html='';
if(id==='Local'){
 html+=photo(3,0,0,W,H,wide?'object-position:50% 58%':'object-position:17% 50%')+el(0,0,W,'',`height:${H}px;background:linear-gradient(${wide?'90deg':'180deg'},#031122f5 0%,#061322b8 33%,#06132200 80%)`);
}
if(wide){
 
 if(id==='Search')html+=fan(W*.738,H*.508,W*.219);
 if(id==='Reel')html+=el(W*.486,H*.14,W*.55,film(0,H*.035,W*.098,H*.52),'transform-origin:top left;transform:rotate(5deg)');
 if(id==='Product')html+=screen('Export',W*.548,(H-W*.379)/2,W*.43,W*.379);
 html+=sig(W*.055,H*.088,W*.22,light)+title(W*.055,H*.29,W*.49,W*.073,a,b,accent)+para(W*.058,H*.714,W*.36,W*.022,sub);
}else{
 const top=story?258:square?45:65,tx=74,sz=id==='Local'||id==='Product'?138:148;
 const y=top+(square?91:107);
 const art=story?1185:square?809:977;
 if(id==='Search')html+=fan(548,art,story?462:square?310:430);
 if(id==='Reel')html+=film(-22,art-(story?295:square?159:228),218,story?540:square?315:462);
 if(id==='Product'){const w=story?745:square?475:680;html+=screen('Export',(1080-w)/2,art-w*.44,w,w*.88);}
 html+=sig(tx,top,410,light)+title(tx,y,930,sz,a,b,accent)+para(tx+5,y+sz*2+31,817,square?39:42,sub);
}
return [bg,html];
}
(async()=>{
 const browser=await chromium.launch({executablePath:process.env.CHROME});
 const page=await browser.newPage();
 await page.route(/^https?:/,route=>route.abort());
 await page.goto(base+'Source/layout.cjs');
 const render=async(file,w,h,scale,bg,body,light=false)=>{
 await page.setViewportSize({width:w*scale,height:h*scale});
 await page.setContent(`<!doctype html><meta charset=utf-8><base href="${base}"><style>${css}</style><main style="width:${w}px;height:${h}px;transform-origin:0 0;transform:scale(${scale});color:${light?ink:'#fff'};background:${bg}">${body}</main>`);
 await page.evaluate(async()=>{await document.fonts.ready;await Promise.all([...document.images].map(im=>im.decode()));});
 const errors=await page.evaluate(()=>[...document.querySelectorAll('.t, p')].filter(e=>e.scrollWidth>e.offsetWidth+2).map(e=>e.innerText));
 if(errors.length)console.warn(file,errors);
 const snap=await page.screenshot({type:'png'});
 await sharp(snap).removeAlpha().toColourspace('srgb').png().toFile(file+'.png');
 };
 try{
 for(const [i,item] of store.entries())await render('Store/0'+(i+1)+'-'+item[0],1440,900,2,...storeLayout(item,i),item[5]);
 for(const item of adDefs)for(const [w,h] of [[1080,1080],[1080,1350],[1080,1920],[1200,628],[1920,1080]])await render('Advertising/'+item[0]+'-'+w+'x'+h,w,h,1,...ad(item,w,h),item[0]==='Reel');
 await render('Brand/Identity',1440,900,1,darkBG,
    sig(72,70,537)+photo('Brand/Original.png',825,19,267)+photo('Brand/Pearl.png',1080,19,267)+
    title(70,221,720,101,'Find that','one shot.',mint)+
    para(75,480,680,32,'Helvetica Neue Bold with Georgia Italic')+
    el(75,585,720,'PHOTO INTELLIGENCE  /  MAC', 'letter-spacing:.16em;font:18px Menlo')+
    el(846,323,478,sig(32,52,409,true),'border-radius:24px;height:167px;background:#f7fcfc')+
    el(846,503,478,sig(32,52,409),'border-radius:24px;height:167px;background:#071523')+
    [ink,'#006960',mint,ice,'#f8f8f2'].map((color,i)=>el(74+i*256,725,248,color.toUpperCase(),'font:21px Menlo;padding:26px;border-radius:13px;height:93px;display:flex;align-items:center;background:'+color+';color:'+(i<2?'white':ink))).join(''));
 for(const name of ['Signature' ,'Wordmark','Symbol'])for(const color of ['White','Ink']){
 const f='Brand/'+name+'-'+color;
 await sharp(f+'.svg',{density:480}).resize(name==='Symbol'?1024:2400).png().toFile(f+'.png');
 }
 }finally{await browser.close();}
})().catch(e=>{console.error(e);process.exitCode=1});
