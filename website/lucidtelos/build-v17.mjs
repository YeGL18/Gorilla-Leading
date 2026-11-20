import {mkdir,copyFile,writeFile,readFile} from 'node:fs/promises';
import {dirname} from 'node:path';
import {createHash} from 'node:crypto';
import {pages} from './content.mjs';
import {localeBundle17} from './locales-v17.mjs';
import {homeMarkup,navMarkup,footerMarkup} from './product-v17.mjs';
import {languageCatalog} from './languages-v14.mjs';

const rawBase=process.env.GORILLA_BASE??'';
const base=rawBase==='/'?'':rawBase.replace(/\/+$/,'');
if(base&&!/^\/(?:[a-zA-Z0-9_-]+\/?)+$/.test(base))throw new Error('Invalid GORILLA_BASE');
const origin=new URL(process.env.GORILLA_ORIGIN??'https://gorilla.lucidtelos.com').origin;
const root=(process.env.GORILLA_OUT??'review-v17-dist').replace(/\/+$/,'');
const out=`${root}${base}`;
const studio='https://www.lucidtelos.com/';
const beta='https://testflight.apple.com/join/eFYTTma6';
const settings={base,beta,studio};
const esc=v=>String(v).replaceAll('&','&amp;').replaceAll('<','&lt;').replaceAll('>','&gt;').replaceAll('"','&quot;');
const revision=createHash('sha256').update((await Promise.all(['gorilla-v17.css','gorilla-v17.js','driving-v17.js','glass-v17.js','themes-v17.js','ambient-gpu-v17.js','language-menu-v17.js','micro-v17.js','language-v17.js'].map(p=>readFile(p)))).map(b=>b.toString()).join('')).digest('hex').slice(0,12);
const frame=(title,description,path,body)=>`<!doctype html><html lang="zh-Hant-HK" data-theme="orb"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1,viewport-fit=cover"><meta name="theme-color" content="#030611"><meta name="color-scheme" content="dark light"><title>${esc(title)}</title><meta name="description" content="${esc(description)}"><link rel="canonical" href="${origin}${base}${path}"><meta property="og:title" content="${esc(title)}"><meta property="og:description" content="${esc(description)}"><meta property="og:type" content="website"><meta property="og:url" content="${origin}${base}${path}"><meta property="og:image" content="${origin}${base}/assets/gorilla-icon.png"><link rel="icon" href="${base}/assets/gorilla-icon.png"><link rel="preload" href="${base}/assets/fonts/manrope-variable.ttf" as="font" type="font/ttf" crossorigin><link rel="stylesheet" href="${base}/gorilla.css?v=${revision}"><script defer src="${base}/languages.js?v=${revision}"></script><script defer src="${base}/language.js?v=${revision}"></script><script defer src="${base}/language-menu.js?v=${revision}"></script><script defer src="${base}/ambient-gpu.js?v=${revision}"></script><script defer src="${base}/themes.js?v=${revision}"></script><script defer src="${base}/gorilla.js?v=${revision}"></script><script defer src="${base}/driving.js?v=${revision}"></script><script defer src="${base}/micro.js?v=${revision}"></script><script defer src="${base}/glass.js?v=${revision}"></script></head><body class="v17"><canvas id="ambient-canvas" aria-hidden="true"></canvas><a class="skip" href="#main">跳至內容</a>${navMarkup({...settings,home:path==='/'})}<main id="main">${body}</main>${footerMarkup(settings)}</body></html>`;
const assets=['gorilla-icon.png','fonts/manrope-variable.ttf','licenses/manrope-OFL.txt','licenses/phosphor-icons.txt','licenses/liquid-glass-MIT.txt','v17/screen-parking.webp','v17/screen-instruments.webp','v17/screen-replay.webp'];
for(const asset of assets){await mkdir(dirname(`${out}/assets/${asset}`),{recursive:true});await copyFile(`assets/${asset}`,`${out}/assets/${asset}`);}
for(const [source,name] of [['gorilla-v17.css','gorilla.css'],['gorilla-v17.js','gorilla.js'],['driving-v17.js','driving.js'],['glass-v17.js','glass.js'],['themes-v17.js','themes.js'],['ambient-gpu-v17.js','ambient-gpu.js'],['language-v17.js','language.js'],['language-menu-v17.js','language-menu.js'],['micro-v17.js','micro.js']])await copyFile(source,`${out}/${name}`);
await writeFile(`${out}/languages.js`,await localeBundle17());
const contact='lucidtelos.gorilla@gmail.com';
const documents=new Map();
for(const [id,name,tag] of languageCatalog){
 const prefix=id==='en'?'':id+'/';
 const homePath=`/${prefix}`;
 const languageLink=html=>html.replace(/href="[^"\n]*\?lang=([a-z-]+)"/g,(_,lang)=>`href="${base}/${lang==='en'?'':lang+'/'}"`);
 const configure=(html,isDocument=false)=>{
  let localized=html.replace('<html lang="zh-Hant-HK"',`<html data-default-language="${id}" ${isDocument?`data-document-language="${tag}"`:''} lang="${tag}"`);
  // Navigation stays in the selected language; language-menu links remain choices.
  for(const route of ['','help/','privacy/','terms/','#showcase'])localized=localized.replaceAll(`href="${base}/${route}"`,`href="${base}/${prefix}${route}"`);
  return languageLink(localized);
 };
 await mkdir(`${out}/${prefix}`,{recursive:true});
 await writeFile(`${out}/${prefix}index.html`,configure(frame('Gorilla Leading · 每一程，都記得。','泊車、快相、目的地預測、行車資訊與行程回看。體驗 Gorilla 的四款視覺主題。',homePath,homeMarkup(settings))));
 for(const [key,page] of Object.entries(pages)){
  const saved=await readFile(`tooling/live-v17-before/${id==='en'?'':id+'--'}${key}.html`,'utf8');
  const raw=saved.match(/<main[^>]*>([\s\S]*?)<\/main>/)?.[1];
  if(!raw)throw new Error(`Missing preserved article: ${id}/${key}`);
  const title=saved.match(/<title>([^<]+)<\/title>/)[1];
  const article=raw.replaceAll('support@lucidtelos.com',contact).replace(/href="\/(?!\/)/g,`href="${base}/`);
  documents.set(`${id}/${key}`,article);
  const body=`<div class="preserved-document shell" lang="${tag}">${article}</div>`;
  let html=configure(frame(title,page.intro,`/${prefix}${key}/`,body),true);
  // Keep support-language choices on the same article rather than sending the
  // reader to the product homepage when changing language.
  html=html.replace(/(<a href=")([^"?]+)(" lang="[^" ]+" hreflang="[^" ]+" data-language-choice="([^"]+)")/g,(_,a,url,b,lang)=>`${a}${base}/${lang==='en'?'':lang+'/'}${key}/${b}`);
  await mkdir(`${out}/${prefix}${key}`,{recursive:true});
  await writeFile(`${out}/${prefix}${key}/index.html`,html);
 }
}
await copyFile(`${out}/assets/gorilla-icon.png`,`${out}/favicon.png`);
await writeFile(`${out}/robots.txt`,`User-agent: *\nAllow: /\nSitemap: ${origin}${base}/sitemap.xml\n`);
const urls=languageCatalog.flatMap(([id])=>['','help/','privacy/','terms/'].map(page=>`${origin}${base}/${id==='en'?'':id+'/'}${page}`));
await writeFile(`${out}/sitemap.xml`,`<?xml version="1.0" encoding="UTF-8"?><urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">${urls.map(url=>`<url><loc>${url}</loc></url>`).join('')}</urlset>`);
await writeFile(`${out}/404.html`,frame('Gorilla Leading · 404','Gorilla Leading','/404.html',`<section class="document-heading shell"><h1>404</h1><a class="button button-primary" href="${base}/">Gorilla Leading ${'→'}</a></section>`));
console.log(`Built V17 in ${out}/; V16 and publication roots unchanged.`);
