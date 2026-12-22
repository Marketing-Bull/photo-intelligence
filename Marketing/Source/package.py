"""Validate and package only public-facing files, without any app data or build cache."""
from pathlib import Path
from html import escape
from hashlib import sha256
from zipfile import ZipFile, ZIP_DEFLATED
import csv, re, os, struct, subprocess, json
os.chdir(Path(__file__).resolve().parents[1])
root=Path('.')
listing=Path('Copy/App-Store-en-US.md').read_text()
fields=dict((s.split('\n')[0],s.split('\n',1)[1].strip()) for s in listing.split('\n## ')[1:])
Path('Copy/Fields').mkdir(exist_ok=True)
for key,limit in [('Name',30),('Subtitle',30),('Promotional text',170),('Keywords',100),('Description',4000)]:
    value=fields[key]
    used=len(value.encode()) if key=='Keywords' else len(value)
    print(key,used,limit)
    assert used<=limit
    (Path('Copy/Fields')/(key.replace(' ','-')+'.txt')).write_text(value)
store=sorted(Path('Store').glob('*.png'))
ads=sorted(Path('Advertising').glob('*.png'))
assert len(store)==5 and len(ads)==20
def png(p):
    with p.open('rb') as f:
        b=f.read(26)
    assert b.startswith(b'\x89PNG')
    return struct.unpack('>II',b[16:24]),b[25]
for p in store+ads:
    dims,kind=png(p)
    expected=(2880,1800) if p in store else tuple(map(int,p.stem.split('-')[1].split('x')))
    assert dims==expected and kind==2,(p,dims,kind)
for folder in ['AppIcon','Light']:
    sizes=[png(p)[0][0] for p in Path('Brand/'+folder+'.iconset').glob('*.png')]
    assert sorted(sizes)==[16,32,32,64,128,256,256,512,512,1024]
for f in Path('Brand').glob('*.icns'):
    assert f.read_bytes()[:4]==b'icns'
movie=Path('Example/One-more-wave.mp4')
stream=json.loads(subprocess.check_output(['ffprobe','-v','error','-show_streams','-of','json',str(movie)]))['streams'][0]
assert (stream['width'],stream['height'],float(stream['duration']))==(1080,1920,10)
def card(p):
    name=p.stem.replace('-','  ·  ').replace('x1','×1').replace('x6','×6')
    return f'<figure><a href="{p}"><img loading="lazy" src="{p}" alt="{name}"></a><figcaption>{name}</figcaption></figure>'
html="""<!doctype html><html lang="en"><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1"><title>Photo Intelligence • Mac launch kit</title>
<style>*{box-sizing:border-box}body{margin:0 auto;background:#071523;color:#fff;font:17px/1.5 "Helvetica Neue",Arial,sans-serif;max-width:1480px;padding:4vw}a{color:#a1f4e8;text-decoration:none}a:hover{text-decoration:underline}nav,.links{display:flex;align-items:center;flex-wrap:wrap;gap:1.5em}nav img{width:250px;margin-right:auto}h1,h2{letter-spacing:-.05em;line-height:1.02;margin:0}h1{font-size:clamp(50px,7vw,108px)}h2{font-size:clamp(34px,4vw,58px);margin:78px 0 28px}i{font-family:Georgia;color:#a1f4e8;font-weight:400}.grid{display:grid;grid-template-columns:repeat(2,minmax(0,1fr));gap:30px 22px}figure{margin:0}figure img,.brand{width:100%;border-radius:14px;display:block}figcaption{font-size:15px;color:#c2ced9;margin-top:10px}figure img{outline:1px solid #ffffff20}.hero{display:grid;grid-template-columns:1fr 44%;align-items:center;gap:3%;margin:30px 0 28px}.hero p{max-width:445px;color:#c2ced9;font-size:20px}.hero>a{display:block;overflow:hidden;aspect-ratio:1.15;border-radius:20px;mask-image:radial-gradient(ellipse 69% 72%,#000 63%,transparent 89%)}.hero img{width:191%;margin-left:-91%;display:block}button{font:inherit;color:#fff;border:1px solid #fff4;border-radius:25px;background:none;padding:8px 17px;cursor:pointer}button[aria-pressed=true]{color:#071523;background:#a1f4e8}.bar{display:flex;gap:9px;flex-wrap:wrap;margin-bottom:24px}.ads{grid-template-columns:repeat(4,minmax(0,1fr))}.story{display:flex;gap:6%;align-items:center;margin:60px 0}.story video{width:28%;border-radius:18px}.story h2{margin-top:0}details{border-top:1px solid #fff3;padding:20px 0}summary{font-weight:bold;cursor:pointer}pre{font:inherit;white-space:pre-wrap;max-width:760px;overflow-wrap:anywhere}footer{padding:42px 0;color:#c2ced9}@media(max-width:760px){.grid,.hero{grid-template-columns:1fr}.hero{gap:22px}.ads{grid-template-columns:1fr 1fr}.story video{width:40%}.story h2{font-size:28px}nav{gap:14px}nav img{width:100%;max-width:300px}}</style>
<nav><img src="Brand/Signature-White.svg" alt="Photo Intelligence"><a href="#store">App Store</a><a href="#ads">Ads</a><a href="#brand">Brand</a><a href="#listing">Copy</a></nav>
<div class="hero"><div><h1>Find that<br><i>one shot.</i></h1><p>Photo Intelligence for Mac<br>Search your library, plan a post and export a reel.</p><a href="README.md">Read the launch guide ↗</a></div><a href="Advertising/Search-1200x628.png"><img src="Advertising/Search-1200x628.png" alt="Search campaign"></a></div>
<h2 id="store">Mac App Store</h2><p>2880 × 1800 · Select any image to open the full-size PNG.</p><div class="grid">"""
html+=''.join(map(card,store))+'</div><h2 id="ads">Advertising</h2><div class="bar">'
for i,(label,dims) in enumerate([('Feed','1080x1350'),('Square','1080x1080'),('Story','1080x1920'),('Link','1200x628'),('Widescreen','1920x1080')]):
    html+=f'<button data-size="{dims}" aria-pressed="{str(i==0).lower()}">{label}</button>'
html+='</div><div class="grid ads">'+''.join(map(card,ads))+'''</div>
<script>const buttons=[...document.querySelectorAll('button')];for(const b of buttons)b.onclick=()=>{buttons.forEach(x=>x.setAttribute('aria-pressed',x===b));document.querySelectorAll('.ads figure').forEach(f=>f.hidden=!f.querySelector('img').src.endsWith(b.dataset.size+'.png'))};buttons[0].click()</script>
<p><a href="Copy/Advertising.md">Campaign captions and alternative text ↗</a></p>
<div class="story"><video controls playsinline muted preload="metadata" src="Example/One-more-wave.mp4"></video><div><h2>One more <i>wave.</i></h2><p>Five stills and an opening title, exported by Photo Intelligence.</p><a href="Example/One-more-wave.mp4" download>Save the sample reel ↓</a></div></div>
<h2 id="brand">Brand</h2><img class="brand" src="Brand/Identity.png" alt="Logo, type and colors"><p class="links"><a href="Brand/Signature-White.svg">White logo</a><a href="Brand/Signature-Ink.svg">Ink logo</a><a href="Brand/Pearl.png">Light icon</a><a href="Brand/Original.png">Dark icon</a><a href="Brand/Photo-Intelligence-Light.icns">Light ICNS</a><a href="Brand/Photo-Intelligence.icns">Dark ICNS</a></p>
<h2 id="listing">Listing copy</h2><p>English (US) · <a href="Copy/App-Store-en-US.md">Open all fields ↗</a></p>'''
for key,v in fields.items():
    html+=f'<details open><summary>{key}</summary><pre>{escape(v)}</pre><a href="Copy/Fields/{key.replace(" ","-")}.txt">Plain text ↗</a></details>'
html+='<footer>Illustrative sample media · Mac launch kit</footer></html>'
assert all(Path(url).is_file() for url in re.findall('(?:src|href)="([^"#]+)"',html))
Path('Gallery.html').write_text(html)
files=[Path('README.md'),Path('Gallery.html')]+[p for d in ['Copy','Store','Advertising','Brand','Example'] for p in sorted(Path(d).rglob('*')) if p.is_file() and not p.name.startswith('.')]
with open('Manifest.csv','w') as f:
    out=csv.writer(f)
    out.writerow(['File','Pixels','Bytes','SHA256'])
    for p in files:
        out.writerow([p,'x'.join(map(str,png(p)[0])) if p.suffix=='.png' else '',p.stat().st_size,sha256(p.read_bytes()).hexdigest()])
dest=Path('../deliverables/Photo-Intelligence-Launch-Kit.zip')
with ZipFile(dest,'w',ZIP_DEFLATED,compresslevel=3) as z:
    for p in files+[Path('Manifest.csv')]:
        z.write(p,'Photo Intelligence/'+str(p))
with ZipFile(dest) as z:
    assert z.testzip() is None
    print('Verified',len(z.namelist()),'files',dest.stat().st_size,'bytes')

# Keep the complete local archive and publish byte-identical parts for GitHub.
parts = dest.parent / 'Launch-Kit'
parts.mkdir(exist_ok=True)
with dest.open('rb') as source:
    count = 0
    while chunk := source.read(7_900_000):
        count += 1
        (parts / f'{dest.name}.{count:03d}').write_bytes(chunk)
for part in parts.glob(dest.name + '.[0-9][0-9][0-9]'):
    if int(part.suffix[1:]) > count:
        part.unlink()
(parts / 'SHA256SUMS').write_text(f'{sha256(dest.read_bytes()).hexdigest()}  {dest.name}\n')
