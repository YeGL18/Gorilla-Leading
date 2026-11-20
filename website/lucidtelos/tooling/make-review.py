"""Create offline previews of the current page and simple visual direction."""
from pathlib import Path
import base64,re,shutil
R=Path(__file__).resolve().parents[1];P=R/'preview';P.mkdir(exist_ok=True)
def data(path):
 mime={'.png':'image/png','.webp':'image/webp','.jpg':'image/jpeg','.svg':'image/svg+xml'}[path.suffix.lower()]
 return 'data:'+mime+';base64,'+base64.b64encode(path.read_bytes()).decode()
s=(R/'standalone-dist/index.html').read_text()
# Read the active illustration filenames from the build so this review cannot lag a revision.
illustrations=dict(re.findall(r'src="/assets/(feature-(home|parking|drive|replay)-[^"/]+\.svg)"',s))
illustrations={name:R/'standalone-dist/assets'/filename for filename,name in illustrations.items()}
if set(illustrations)!={'home','parking','drive','replay'}:
 raise RuntimeError('Expected all four active product illustrations in the standalone build')
s=s.replace('<link rel="stylesheet" href="/gorilla.css">','<style>'+(R/'standalone-dist/gorilla.css').read_text()+'</style>')
def inline_img(m):
 tag=m.group()
 for match in list(re.finditer(r'/assets/([a-zA-Z0-9_.-]+)',tag)):
  tag=tag.replace(match.group(),data(R/'standalone-dist/assets'/match.group(1)))
 return tag
s=re.sub(r'<img\b[^>]*>',inline_img,s).replace('href="/#explore"','href="#explore"')
for key in ['help','privacy','terms']:
 s=s.replace(f'href="/{key}/"',f'href="https://www.lucidtelos.com/apps/gorilla-leading/{key}/"')
(P/'gorilla-independent.html').write_text(s)
art=lambda n:'<img alt="功能示意" src="'+data(illustrations[n])+'">'
header='''<!doctype html><html lang="zh-Hant"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>Gorilla · 簡化示意與深色漸變</title><style>*{box-sizing:border-box}body{margin:0;color:#e3eadc;background:radial-gradient(ellipse 70% 800px at 85% 10%,#263b2890,transparent 75%),linear-gradient(145deg,#060807,#101710 55%,#080b09);font:15px/1.7 -apple-system,BlinkMacSystemFont,"PingFang TC",sans-serif;min-height:100vh}main{max-width:1200px;margin:auto;padding:45px 30px}h1{font-size:28px;letter-spacing:-.03em;margin:0}p{color:#9ba99a;margin:10px 0}a{color:#c7dab8;text-underline-offset:5px}img{display:block;width:100%;height:auto}.hero{display:grid;grid-template-columns:.7fr 1fr;align-items:center;margin:35px 0 50px;min-height:400px}.hero h2{font-size:35px;line-height:1.4;letter-spacing:-.035em}.grid{display:grid;grid-template-columns:repeat(3,1fr);gap:25px}.grid article{background:linear-gradient(140deg,#ffffff03,#0a0e0b88);border:1px solid #d5e2c815;border-radius:14px}.grid h3{font-size:16px;margin:0;padding:0 25px 23px;font-weight:500;color:#b8cbb0}@media(max-width:760px){main{padding:25px 20px}.hero{display:block;margin-bottom:30px}.hero h2{font-size:28px}.grid{grid-template-columns:1fr}}</style><main><h1>簡化示意，留返空間。</h1><p>黑色、深灰與暗綠漸變。用功能示意講清楚用途。</p><a href="gorilla-independent.html">開啟完整產品頁 ↗</a>'''
body='<section class="hero"><div><h2>由出發，<br>到泊低。</h2><p>記住位置，返去有路可尋。</p></div>'+art('home')+'</section><div class="grid">'
for n,t in [('parking','位置、時間、相片'),('drive','睇清行車資訊'),('replay','沿住時間線回看')]:body+='<article>'+art(n)+'<h3>'+t+'</h3></article>'
header=header.replace('#263b2890','#12d2c20b').replace('#060807,#101710 55%,#080b09','#0d0d10,#141417 55%,#0d0d10')
header=header.replace('#e3eadc','#F5F5F7').replace('#9ba99a','#AEB3BD').replace('#c7dab8','#12D2C2').replace('#b8cbb0','#D6D8DE').replace('#0a0e0b88','#0d0d1088')
header=header.replace('黑色、深灰與暗綠漸變。用功能示意講清楚用途。','近黑與深灰漸變，以 App 青綠、橙色與路線藍點綴。')
(P/'style-review.html').write_text(header+body+'</div></main></html>')
old=P/'proportion-review.html'
if old.exists() and '同尺寸，逐項對照' in old.read_text():
 archive=P/'archive';archive.mkdir(exist_ok=True);shutil.copy2(old,archive/'proportion-review-v5.html')
old.write_text('<!doctype html><meta charset="utf-8"><meta http-equiv="refresh" content="0;url=style-review.html"><title>已更新設計</title><a href="style-review.html">開啟最新簡化設計預覽</a>')
print('Current offline previews saved; rejected comparison archived.')
