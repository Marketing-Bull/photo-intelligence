const {chromium}=require('playwright'),{pathToFileURL}=require('url'),assert=require('node:assert/strict');
(async()=>{
const browser=await chromium.launch({executablePath:process.env.CHROME});
try{
const page=await browser.newPage();
await page.goto(pathToFileURL(process.cwd()+'/Gallery.html').href);
for(const width of [1366,390]){
 await page.setViewportSize({width,height:854});
 for(const b of await page.locator('button').all()){
  await b.click();
  assert.equal(await page.locator('.ads figure:visible').count(),4);
  assert.equal(await page.evaluate(()=>document.body.scrollWidth),width);
 }
}
await page.evaluate(()=>Promise.all([...document.images].map(i=>{i.loading='eager';return i.decode()})));
await page.setViewportSize({width:1280,height:900});
await page.reload();await page.evaluate(()=>window.scrollTo(0,0));
await page.screenshot({path:'../.build/press/gallery.png'});
console.log('Gallery links, assets, ad filters and dimensions passed.');
const v=page.locator('video');
console.log(await v.evaluate(async video=>{if(!video.canPlayType('video/mp4; codecs="avc1.640028"'))return 'Renderer has no H.264 decoder';await video.play();return video.duration}));
}finally{await browser.close()}
})().catch(e=>{console.error(e);process.exitCode=1});
