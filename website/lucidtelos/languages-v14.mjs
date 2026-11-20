import {readFile} from 'node:fs/promises';

// Names and order verified against https://lucidtelos.com/ on 2026-11-05.
export const languageCatalog=[
  ['en','English','en'],['zh-hant','繁體中文','zh-Hant-TW'],['yue','粵語','yue-Hant-HK'],
  ['zh-hans','简体中文','zh-Hans'],['ja','日本語','ja'],['ko','한국어','ko'],
  ['fr','Français','fr'],['de','Deutsch','de'],['es','Español','es'],['pt','Português','pt'],
  ['it','Italiano','it'],['nl','Nederlands','nl'],['pl','Polski','pl'],['tr','Türkçe','tr'],
  ['ru','Русский','ru'],['uk','Українська','uk'],['id','Bahasa Indonesia','id'],
  ['ms','Bahasa Melayu','ms'],['th','ไทย','th'],['vi','Tiếng Việt','vi']
];

export const languageMenu=({base})=>`<details class="language-menu"><summary aria-label="Language"><svg viewBox="0 0 24 24" aria-hidden="true"><circle cx="12" cy="12" r="9"/><path d="M3 12h18M12 3c2.6 2.7 2.6 15.3 0 18M12 3c-2.6 2.7-2.6 15.3 0 18"/></svg><span data-language-current>粵語</span></summary><ul>${languageCatalog.map(([id,name,tag])=>`<li><a href="${base}/?lang=${id}" lang="${tag}" hreflang="${tag}" data-language-choice="${id}" ${id==='yue'?'aria-current="true"':''}>${name}</a></li>`).join('')}</ul></details>`;

export async function localeBundle(){
  const source=JSON.parse(await readFile(new URL('./locales-v14/source.json',import.meta.url),'utf8'));
  const translations={yue:source.map(r=>r[0]),en:source.map(r=>r[1]),'zh-hant':source.map(r=>r[2]||r[0])};
  for(const [id] of languageCatalog){
    if(translations[id])continue;
    const lines=(await readFile(new URL(`./locales-v14/${id}.txt`,import.meta.url),'utf8')).trim().split('\n');
    const entries=lines.map(line=>{const split=line.indexOf('|');return [Number(line.slice(0,split)),line.slice(split+1)];});
    if(entries.length!==source.length||entries.some(([i,t],n)=>i!==n||!t.trim()))throw new Error(`Incomplete or misordered ${id} copy`);
    translations[id]=entries.map(e=>e[1]);
  }
  return `window.gorillaLocaleCopy=${JSON.stringify({source,translations,catalog:languageCatalog}).replaceAll('<','\\u003c')};`;
}
