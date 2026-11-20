"""Create portable V17 product/support previews; preserve previous review versions."""
from pathlib import Path
import base64
import re

ROOT=Path(__file__).resolve().parents[1]
SOURCE=ROOT/'review-v17-dist'
OUT=ROOT/'preview'
MIME={'.webp':'image/webp','.png':'image/png','.ttf':'font/ttf','.svg':'image/svg+xml'}

def data(path):
    return 'data:'+MIME[path.suffix]+';base64,'+base64.b64encode(path.read_bytes()).decode()

css=(SOURCE/'gorilla.css').read_text()
css=re.sub(r"url\('([^']+)'\)",lambda m:'url("'+data(SOURCE/m[1])+'")',css)
OUT.mkdir(exist_ok=True)
for page in ['','help','privacy','terms']:
    html=(SOURCE/page/'index.html').read_text()
    html=re.sub(r'<link rel="stylesheet" href="/gorilla.css(?:\?[^"]*)?">',lambda _:'<style>'+css+'</style>',html)
    html=re.sub(r'<link rel="preload"[^>]+>','',html)
    html=html.replace('href="/assets/gorilla-icon.png"','href="'+data(SOURCE/'assets/gorilla-icon.png')+'"')
    html=re.sub(r'<img\b[^>]*>',lambda m:re.sub(r'src="/([^"]+)"',lambda n:'src="'+data(SOURCE/n[1])+'"',m[0]),html)
    html=re.sub(r'<script defer src="/([^"]+)"></script>',lambda m:'<script>'+(SOURCE/m[1].split('?')[0]).read_text().replace('</script','<\\/script')+'</script>',html)
    html=html.replace('href="/"','href="gorilla-v17.html"')
    html=re.sub(r'href="/\?lang=([^"]+)"',r'href="gorilla-v17.html?lang=\1"',html)
    html=re.sub(r'href="/#([^"]+)"',r'href="gorilla-v17.html#\1"',html)
    for route in ['help','privacy','terms']:
        html=html.replace(f'href="/{route}/"',f'href="gorilla-v17-{route}.html"')
    (OUT/('gorilla-v17'+('-'+page if page else '')+'.html')).write_text(html)

comparison='''<!doctype html><html lang="zh-Hant"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>Gorilla · V16 / V17</title><style>*{box-sizing:border-box}body{margin:0;background:#080c14;color:#f5f5f7;font:13px system-ui}header{height:62px;padding:10px 18px;display:flex;align-items:center;gap:10px}strong{margin-right:auto;font-size:14px}button,a{font:inherit;color:inherit;border:1px solid #ffffff30;background:#ffffff09;border-radius:99px;padding:10px 17px;text-decoration:none;cursor:pointer}button[aria-pressed=true]{background:#eee680;color:#101815}iframe{width:100%;height:calc(100dvh - 62px);display:block;border:0}a{font-size:11px}button:focus-visible,a:focus-visible{outline:3px solid #ffd700}@media(max-width:480px){header{padding:10px;gap:7px}strong{font-size:11px}button,a{padding:9px 12px}}</style><header><strong>Gorilla · Design review</strong><button data-version="16" aria-pressed="false">V16</button><button data-version="17" aria-pressed="true">V17</button><a id="separate" href="gorilla-v17.html?lang=yue" target="_blank" rel="noopener">↗</a></header><iframe title="Gorilla 完整預覽" src="gorilla-v17.html?lang=yue"></iframe><script>document.querySelectorAll('button').forEach(b=>b.addEventListener('click',()=>{document.querySelectorAll('button').forEach(x=>x.setAttribute('aria-pressed',String(x===b)));const url='gorilla-v'+b.dataset.version+'.html?lang=yue';document.querySelector('iframe').src=url;document.querySelector('#separate').href=url;}));</script></html>'''
(OUT/'gorilla-versions-v17.html').write_text(comparison)
print('Packaged complete offline V17 and V16/V17 comparison; previous versions unchanged.')
