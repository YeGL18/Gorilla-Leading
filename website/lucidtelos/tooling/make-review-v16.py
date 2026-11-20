"""Package the independent V16 review. Never write V14, V15 or publication outputs."""
from pathlib import Path
import base64,re

ROOT=Path(__file__).resolve().parents[1]
SOURCE=ROOT/'review-v16-dist'
PREVIEW=ROOT/'preview'
mime={'.webp':'image/webp','.png':'image/png','.ttf':'font/ttf','.svg':'image/svg+xml'}
def data(path):return 'data:'+mime[path.suffix]+';base64,'+base64.b64encode(path.read_bytes()).decode()
css=(SOURCE/'gorilla.css').read_text()
css=re.sub(r"url\('([^']+)'\)",lambda m:'url("'+data(SOURCE/m[1])+'")',css)
for key in ['','help','privacy','terms']:
    html=(SOURCE/key/'index.html').read_text()
    title='Gorilla · V16 墨藍暖橙設計預覽' if not key else f'Gorilla V16 · {key}'
    html=re.sub(r'<title>[^<]*</title>','<title>'+title+'</title>',html)
    html=html.replace('<link rel="stylesheet" href="/gorilla.css">','<style>'+css+'</style>')
    html=re.sub(r'<link rel="preload"[^>]+>','',html)
    html=html.replace('href="/assets/gorilla-icon.png"','href="'+data(SOURCE/'assets/gorilla-icon.png')+'"')
    def image(match):
        tag=re.sub(r' (srcset|sizes)="[^"]*"','',match[0])
        return re.sub(r'src="/([^"]+)"',lambda m:'src="'+data(SOURCE/m[1])+'"',tag)
    html=re.sub(r'<img\b[^>]*>',image,html)
    html=re.sub(r'<script defer src="/([^"]+)"></script>',lambda m:'<script>'+(SOURCE/m[1]).read_text().replace('</script','<\\/script')+'</script>',html)
    html=html.replace('href="/"','href="gorilla-v16.html"')
    html=re.sub(r'href="/\?lang=([^"]+)"',r'href="gorilla-v16.html?lang=\1"',html)
    html=re.sub(r'href="/#([^"]+)"',r'href="gorilla-v16.html#\1"',html)
    for route in ['help','privacy','terms']:
        html=html.replace(f'href="/{route}/"',f'href="gorilla-v16-{route}.html"')
    name='gorilla-v16'+('-'+key if key else '')+'.html'
    (PREVIEW/name).write_text(html)
print('Saved full offline V16 product and support previews. V14 untouched.')
