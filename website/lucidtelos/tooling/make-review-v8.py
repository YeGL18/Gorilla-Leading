"""Package an offline v8 review and stage the complete studio without changing publication/."""
from pathlib import Path
import base64,re,shutil

R=Path(__file__).resolve().parents[1]
P=R/'preview';P.mkdir(exist_ok=True)
S=R/'review-dist'
mime={'.webp':'image/webp','.png':'image/png','.jpg':'image/jpeg','.svg':'image/svg+xml','.ttf':'font/ttf'}
def data(path):return 'data:'+mime[path.suffix]+';base64,'+base64.b64encode(path.read_bytes()).decode()
css=(S/'gorilla.css').read_text()
css=re.sub(r"url\('([^']+)'\)",lambda m:'url("'+data(S/m[1])+'")',css)
for key,name in [('', 'gorilla-v8.html'),('help','gorilla-v8-help.html'),('privacy','gorilla-v8-privacy.html'),('terms','gorilla-v8-terms.html')]:
 html=(S/key/'index.html').read_text()
 html=html.replace('<link rel="stylesheet" href="/gorilla.css">','<style>'+css+'</style>')
 html=re.sub(r'<link rel="preload"[^>]+>','',html)
 html=html.replace('href="/assets/gorilla-icon.png"','href="'+data(S/'assets/gorilla-icon.png')+'"')
 def image(m):
  tag=re.sub(r' (srcset|sizes)="[^"]*"','',m[0])
  return re.sub(r'src="/([^"]+)"',lambda n:'src="'+data(S/n[1])+'"',tag)
 html=re.sub(r'<img\b[^>]*>',image,html)
 html=re.sub(r'<script defer src="/([^"]+)"></script>',lambda m:'<script>'+(S/m[1]).read_text().replace('</script','<\\/script')+'</script>',html)
 for anchor in ['overview','experience']:
  html=html.replace(f'href="/#{anchor}"',f'href="gorilla-v8.html#{anchor}"')
 html=html.replace('href="/"','href="gorilla-v8.html"')
 html=re.sub(r'href="/\?lang=([^"]+)"',r'href="gorilla-v8.html?lang=\1"',html)
 for k in ['help','privacy','terms']:html=html.replace(f'href="/{k}/"',f'href="gorilla-v8-{k}.html"')
 html=html.replace('href="https://www.lucidtelos.com/','href="lucidtelos-v8.html')
 (P/name).write_text(html)

studio=P/'studio-v8'
shutil.copytree(R/'publication',studio,dirs_exist_ok=True)
html=(studio/'index.html').read_text()
pp=re.compile(r'<article\b[^>]*aria-labelledby="pp-title"[^>]*>[\s\S]*?</article>')
before=pp.search(html)[0]
card=(R/'homepage-card-v8.html').read_text().strip()
pattern=re.compile(r'<article\b[^>]*aria-labelledby="gorilla-title"[^>]*>[\s\S]*?</article>')
assert len(pattern.findall(html))==1
html=pattern.sub(lambda _:card,html)
assert pp.search(html)[0]==before
(studio/'index.html').write_text(html)
shutil.copy2(R/'homepage-card-v8.css',studio/'gorilla-home.css')
shutil.copytree(R/'review-compat-dist/apps/gorilla-leading',studio/'apps/gorilla-leading',dirs_exist_ok=True)
for name in ['gorilla-sculpture-v8-800.webp','gorilla-sculpture-v8-1440.webp']:
 (studio/'apps/gorilla-leading/assets'/name).unlink(missing_ok=True)

# The studio review also opens directly from disk, with its original content and script.
offline=html
def inline_style(m):
 path=studio/m[1].lstrip('/')
 sheet=path.read_text()
 def url(n):
  raw=n[2]
  if raw.startswith(('data:','http:','https:','#')):return n[0]
  asset=(studio/raw.lstrip('/')) if raw.startswith('/') else path.parent/raw
  return 'url("'+data(asset)+'")' if asset.is_file() else n[0]
 sheet=re.sub(r'''url\((["']?)([^)'"\s]+)\1\)''',url,sheet)
 return '<style>'+sheet+'</style>'
offline=re.sub(r'<link\b[^>]*rel="stylesheet"[^>]*href="([^"]+)"[^>]*>',inline_style,offline)
def studio_image(m):
 return re.sub(r'src="([^"]+)"',lambda n:'src="'+data(studio/n[1].lstrip('/'))+'"',m[0])
offline=re.sub(r'<img\b[^>]*>',studio_image,offline)
scripts=[]
def studio_script(m):
 scripts.append((studio/m[1].lstrip('/')).read_text().replace('</script','<\\/script'))
 return ''
offline=re.sub(r'<script\b[^>]*src="([^"]+)"[^>]*></script>',studio_script,offline)
offline=offline.replace('</body>',''.join('<script>'+s+'</script>' for s in scripts)+'</body>')
offline=offline.replace('href="https://gorilla.lucidtelos.com/"','href="gorilla-v8.html"')
offline=offline.replace('href="/"','href="lucidtelos-v8.html"')
offline=offline.replace('href="/favicon.svg"','href="'+data(studio/'favicon.svg')+'"')
(P/'lucidtelos-v8.html').write_text(offline)
shutil.copy2(P/'gorilla-v8.html',P/'gorilla-v9.html')
shutil.copy2(P/'lucidtelos-v8.html',P/'lucidtelos-v9.html')
shutil.copy2(P/'gorilla-v8.html',P/'gorilla-v10.html')
shutil.copy2(P/'lucidtelos-v8.html',P/'lucidtelos-v10.html')
v10=P/'gorilla-v10.html'
v10.write_text(re.sub(r'<title>[^<]*</title>','<title>Gorilla · 功能圖解預覽 v10</title>',v10.read_text()))
v11=P/'gorilla-v11.html'
v11.write_text(re.sub(r'<title>[^<]*</title>','<title>Gorilla · 墨綠磨砂配色預覽 v11</title>',v10.read_text()))
shutil.copy2(P/'lucidtelos-v8.html',P/'lucidtelos-v11.html')
v12=P/'gorilla-v12.html'
v12.write_text(re.sub(r'<title>[^<]*</title>','<title>Gorilla · 黑色背景圖解修正 v12</title>',v11.read_text()))
shutil.copy2(P/'lucidtelos-v8.html',P/'lucidtelos-v12.html')
v13=P/'gorilla-v13.html'
v13.write_text(re.sub(r'<title>[^<]*</title>','<title>Gorilla · 三分頁布局預覽 v13</title>',v12.read_text()))
shutil.copy2(P/'lucidtelos-v8.html',P/'lucidtelos-v13.html')
v14=P/'gorilla-v14.html'
v14.write_text(re.sub(r'<title>[^<]*</title>','<title>Gorilla · 動畫與語言預覽 v14</title>',v13.read_text()))
shutil.copy2(P/'lucidtelos-v8.html',P/'lucidtelos-v14.html')
print('Saved linked offline v8 product, support pages and full studio review. Publication roots unchanged.')
