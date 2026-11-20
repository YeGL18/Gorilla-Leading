import {readFile,stat} from 'node:fs/promises';
import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {localeBundle17} from '../locales-v17.mjs';

const read=path=>readFile(new URL('../'+path,import.meta.url),'utf8');
const baseline=JSON.parse(await read('tooling/v17-baseline-preservation.json'));
for(const [path,hash] of Object.entries(baseline)){
 const bytes=await readFile(new URL('../'+path,import.meta.url));
 assert.equal(createHash('sha256').update(bytes).digest('hex'),hash,`Retained file changed: ${path}`);
}
const bundle=await localeBundle17();
const data=JSON.parse(bundle.slice('window.gorillaLocaleCopy='.length,-1));
assert.equal(data.catalog.length,20);
for(const [id] of data.catalog)assert.equal(data.translations[id].length,data.source.length,id);
for(const [root,origin,base] of [['review-v17-dist','https://gorilla.lucidtelos.com',''],['review-v17-compat-dist/apps/gorilla-leading','https://www.lucidtelos.com','/apps/gorilla-leading']]){
 for(const page of ['','help','privacy','terms']){
  const html=await read(root+'/'+(page?page+'/':'')+'index.html');
  const url=origin+base+'/'+(page?page+'/':'');
  assert.ok(html.includes(`rel="canonical" href="${url}"`));
  assert.ok(html.includes(`property="og:url" content="${url}"`));
  assert.ok(html.includes('mailto:lucidtelos.gorilla@gmail.com'));
  assert.ok(!html.includes('support@lucidtelos.com'));
  const ids=[...html.matchAll(/\bid="([^"]+)"/g)].map(m=>m[1]);
  assert.equal(ids.length,new Set(ids).size,'Duplicate ID');
  for(const match of html.matchAll(/(?:src|href)="([^"]+)"/g)){
   const path=match[1].split(/[?#]/)[0];if(!path.startsWith(base+'/')||path.includes('://'))continue;
   let suffix=path.slice(base.length).replace(/^\//,'');
   if(!suffix||suffix.endsWith('/'))suffix+='index.html';
   await stat(new URL('../'+root+'/'+suffix,import.meta.url));
  }
  if(!page){
   assert.equal([...html.matchAll(/data-theme-choice=/g)].length,4);
   assert.equal([...html.matchAll(/<img\b[^>]*\/v17\//g)].length,3);
   assert.equal([...html.matchAll(/role="tabpanel"/g)].length,3);
   assert.ok(!html.includes('id="daylight-hour"'));
   assert.equal((html.match(/data-floating-letter/g)||[]).length,7);
   assert.ok(!html.includes('phone back'));
   assert.equal((html.match(/class="capability-art"/g)||[]).length,12);
   assert.equal((html.match(/class="theme-symbol /g)||[]).length,4);
   assert.ok(html.includes('data-driving-timer'));
   assert.ok(!html.includes('01:33:59'));
   assert.ok(html.includes('/glass.js'));
   assert.ok(html.includes('/driving.js'));
  }
 }
}
for(const page of ['','help','privacy','terms']){
 const html=await read('preview/gorilla-v17'+(page?'-'+page:'')+'.html');
 assert.ok(!html.includes('<script defer src='),'Offline script dependency');
 assert.ok(!html.includes('src="/assets/'),'Offline image dependency');
 assert.ok(!html.includes('href="/help/"'),'Offline support route');
}
console.log(`PASS V17: ${Object.keys(baseline).length} retained files unchanged; 20 complete locales, two canonical builds, links/assets, four themes, three screenshots, offline previews.`);
