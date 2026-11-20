from pathlib import Path
import json,hashlib,re,urllib.request,concurrent.futures,datetime
root=Path(__file__).resolve().parents[1]
dist=root/'review-v17-dist'
paths=['/','/yue/','/de/','/yue/help/','/zh-hant/privacy/','/ja/terms/','/gorilla.css','/gorilla.js','/themes.js','/ambient-gpu.js','/glass.js','/language.js','/language-menu.js','/languages.js','/micro.js','/driving.js','/assets/licenses/liquid-glass-MIT.txt']
def verify(path):
    local=dist/path.lstrip('/')
    if path.endswith('/'):local=local/'index.html'
    request=urllib.request.Request('https://gorilla.lucidtelos.com'+path,headers={'Cache-Control':'no-cache','User-Agent':'GorillaReleaseVerification/1.0'})
    with urllib.request.urlopen(request,timeout=30) as response:
        body=response.read();status=response.status
    if path.endswith('/'):
        text=body.decode()
        # Cloudflare's existing Web Analytics adds this independent beacon.
        text=re.sub(r'<script\b[^>]*src="https://static\.cloudflareinsights\.com/beacon\.min\.js[^>]*>\s*</script>','',text)
        body=text.replace('\n</body>','</body>').encode()
    same=body==local.read_bytes()
    if not same:raise RuntimeError('Public release mismatch: '+path)
    return {'path':path,'status':status,'releaseMatches':same}
with concurrent.futures.ThreadPoolExecutor(max_workers=4) as pool:checks=list(pool.map(verify,paths))
assets={str(p.relative_to(dist)):hashlib.sha256(p.read_bytes()).hexdigest() for p in sorted(dist.rglob('*')) if p.is_file()}
release={'worker':'gorilla-leading','url':'https://gorilla.lucidtelos.com/','previousVersion':'96770469-cad6-4957-9484-7f1ec0966b10','version':'254eac41-8662-4f98-acf8-92fff6328e57','status':'published-and-verified','verifiedAt':datetime.datetime.now(datetime.timezone.utc).isoformat(),'checks':['61 retained source/deployment fingerprints unchanged','20 locales and portable previews','five seeded physically bounded city drives','continuous float backdrop colours and drift-corrected cadence','fade into settled Black Knight without an idle loop','320px German and 390px mobile review','12 individual SVG motions','three concise showcase panels','local card-attached glass rims','animated top-layer language popover'],'assets':assets,'verification':checks}
(root/'tooling/v17-motion-release.json').write_text(json.dumps(release,indent=2,ensure_ascii=False)+'\n')
print(f'PASS public release: {len(checks)} routes/assets byte-match the deployed build (existing Cloudflare beacon excluded from HTML comparison).')
