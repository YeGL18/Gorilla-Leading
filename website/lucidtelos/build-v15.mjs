import {mkdir,copyFile,writeFile,readFile,rm} from 'node:fs/promises';
import {dirname} from 'node:path';
import {pages} from './content.mjs';
import {localeBundle} from './languages-v14.mjs';
import {homeMarkup,navMarkup,footerMarkup} from './product-v15.mjs';

const configuredBase=process.env.GORILLA_BASE??'/apps/gorilla-leading';
const base=configuredBase==='/'?'':configuredBase.replace(/\/+$/,'');
if(base&&!/^\/(?:[a-zA-Z0-9_-]+\/?)+$/.test(base))throw new Error('GORILLA_BASE must be empty or a clean absolute URL path');
const origin=new URL(process.env.GORILLA_ORIGIN??'https://www.lucidtelos.com').origin;
const root=(process.env.GORILLA_OUT??'review-v15-compat-dist').replace(/\/+$/,'');
const out=`${root}${base}`;
const studio='https://www.lucidtelos.com/';
const beta='https://testflight.apple.com/join/eFYTTma6';
const esc=v=>v.replaceAll('&','&amp;').replaceAll('<','&lt;').replaceAll('>','&gt;').replaceAll('"','&quot;');
const settings={base,beta,studio};
const frame=(title,description,path,body)=>`<!doctype html><html lang="zh-Hant-HK"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1,viewport-fit=cover"><meta name="theme-color" content="#f4f5f8"><meta name="color-scheme" content="light"><title>${esc(title)}</title><meta name="description" content="${esc(description)}"><link rel="canonical" href="${origin}${base}${path}"><meta property="og:title" content="${esc(title)}"><meta property="og:description" content="${esc(description)}"><meta property="og:type" content="website"><meta property="og:url" content="${origin}${base}${path}"><meta property="og:image" content="${origin}${base}/assets/gorilla-icon.png"><link rel="icon" href="${base}/assets/gorilla-icon.png"><link rel="preload" href="${base}/assets/fonts/manrope-variable.ttf" as="font" type="font/ttf" crossorigin><link rel="stylesheet" href="${base}/gorilla.css"><script defer src="${base}/assets/vendor/gsap-3.15.1.min.js"></script><script defer src="${base}/assets/vendor/ScrollTrigger-3.15.1.min.js"></script><script defer src="${base}/scene-motion.js"></script><script defer src="${base}/languages.js"></script><script defer src="${base}/language.js"></script><script defer src="${base}/gorilla.js"></script></head><body class="v15"><a class="skip" href="#main">跳至內容</a>${navMarkup({...settings,home:path==='/'})}<main id="main">${body}</main>${footerMarkup(settings)}</body></html>`;

const assets=['gorilla-icon.png','parking-memory-scene-v9-960.webp','parking-memory-scene-v9-1536.webp','fonts/manrope-variable.ttf','vendor/gsap-3.15.1.min.js','vendor/ScrollTrigger-3.15.1.min.js','licenses/gsap.txt','licenses/manrope-OFL.txt','licenses/react-bits.txt','licenses/phosphor-icons.txt'];
for(const name of assets){await mkdir(dirname(`${out}/assets/${name}`),{recursive:true});await copyFile(`assets/${name}`,`${out}/assets/${name}`);}
for(const name of ['gorilla-sculpture-v8-800.webp','gorilla-sculpture-v8-1440.webp'])await rm(`${out}/assets/${name}`,{force:true});
await writeFile(`${out}/gorilla.css`,`${await readFile('gorilla-v8.css','utf8')}\n${await readFile('overview-v10.css','utf8')}\n${await readFile('scenes-v13.css','utf8')}\n${await readFile('polish-v14.css','utf8')}\n${await readFile('gorilla-v15.css','utf8')}`);
await copyFile('gorilla-v15.js',`${out}/gorilla.js`);
await copyFile('scene-motion-v14.js',`${out}/scene-motion.js`);
await copyFile('language-v14.js',`${out}/language.js`);
await writeFile(`${out}/languages.js`,await localeBundle());
await writeFile(`${out}/index.html`,frame('Gorilla Leading · 每一程，都記得。','泊車、快相、目的地預測、香港咪錶、行程回看與更多駕駛功能，一眼睇晒。','/',homeMarkup(settings)));
for(const [key,page] of Object.entries(pages)){
  await mkdir(`${out}/${key}`,{recursive:true});
  const sections=page.sections.map(([title,raw],i)=>{let text=raw;if(key==='privacy'&&title==='本網站與支援電郵')text=raw.replace('網站託管商 OpenAI 及其服務供應商','網站託管商 Cloudflare 及其服務供應商');return `<section id="section-${i+1}"><h2>${esc(title)}</h2><p>${esc(text)}</p></section>`;}).join('');
  const providers=key==='privacy'?'<section><h2>服務政策參考</h2><p><a href="https://www.apple.com/legal/privacy/">Apple 私隱政策</a> · <a href="https://www.cloudflare.com/privacypolicy/">Cloudflare 私隱政策</a> · <a href="https://policies.google.com/privacy">Google 私隱政策</a> · <a href="https://sunrise-sunset.org/privacy">Sunrise-Sunset.org</a></p></section>':key==='terms'?'<section><h2>Apple 授權協議</h2><p><a href="https://www.apple.com/legal/internet-services/itunes/dev/stdeula/">Apple 標準使用者授權協議</a></p></section>':'';
  const toc=page.sections.map(([title],i)=>`<a href="#section-${i+1}">${esc(title)}</a>`).join('');
  const body=`<section class="document-heading section"><a class="back-link" href="${base}/">← Gorilla Leading</a><p class="label">${esc(page.english)}</p><h1>${esc(page.title)}</h1><p class="zh">${esc(page.intro)}</p><p class="small-note">原內容更新於 2026 年 10 月 25 日 · 網站遷移至 LucidTelos</p></section><div class="document section"><aside aria-label="頁內目錄">${toc}</aside><article>${sections}${providers}<a class="text-link" href="${base}/">← 返回 Gorilla Leading</a></article></div>`;
  await writeFile(`${out}/${key}/index.html`,frame(`${page.title} · Gorilla Leading`,page.intro,`/${key}/`,body));
}
await writeFile(`${out}/404.html`,frame('搵唔到呢一頁 · Gorilla Leading','返回 Gorilla Leading 繼續探索。','/404.html',`<section class="document-heading shell"><h1>呢條路，未有頁面。</h1><p class="zh">可以返回產品頁，或者去幫助中心搵答案。</p><p class="small-note"><a class="button button-primary" href="${base}/">返回 Gorilla</a></p></section>`));
console.log(`Built independent V15 review in ${out}/ (canonical: ${origin}${base}/)`);
