import {icon} from './icons-v8.mjs';
import {languageMenu} from './languages-v14.mjs';
import {overviewArt,overviewCopy} from './overview-art-v10.mjs';
import {featureCatalog} from './features-v9.mjs';
import {compactFeatureDetails} from './locales-v17.mjs';

const themes = [['orb','光球'],['time','時程'],['knight','黑武士'],['m3','M3 Concept']];
const themeSymbols={
 orb:'<circle cx="12" cy="12" r="8" fill="#BEBC3F"/><circle cx="21" cy="15" r="8" fill="#5CAEB7" fill-opacity=".88"/><circle cx="15" cy="23" r="7" fill="#0098FF" fill-opacity=".84"/>',
 time:'<path d="M5 22H27" stroke="#EACFA4" stroke-width="2.2" stroke-linecap="round"/><path d="M8 19a8 8 0 0 1 16 0" fill="#F4BF75"/><g stroke="#F4BF75" stroke-width="2" stroke-linecap="round"><path d="M16 4V7M5 10l2 2M27 10l-2 2"/></g><path d="M9 27h14" stroke="#94B7DC" stroke-width="2" stroke-linecap="round"/>',
 knight:'<path d="M23 22a11 11 0 0 1-15-15A11 11 0 1 0 23 22Z" fill="#D8E0E9"/><path d="m24 5 .7 2.3L27 8l-2.3.7L24 11l-.7-2.3L21 8l2.3-.7Z" fill="#FFC46D"/>',
 m3:'<path d="M3 25 11 7h6L9 25Z" fill="#EF363B"/><path d="m12 25 8-18h5l-8 18Z" fill="#DDD11B"/><path d="m20 25 8-18h3l-8 18Z" fill="#00172D" stroke="#7695AD" stroke-width=".6"/>'
};
export const themeChoices = () => `<div class="theme-choices" role="group" aria-label="視覺主題">${themes.map(([id,name])=>`<button type="button" data-theme-choice="${id}" aria-pressed="${id==='orb'}"><span class="theme-symbol symbol-${id}" aria-hidden="true"><svg viewBox="0 0 32 32" fill="none">${themeSymbols[id]}</svg></span><span>${name}</span></button>`).join('')}</div>`;

export const navMarkup = ({base,beta,studio,home}) => `<header class="topbar shell"><div class="glass nav"><a class="brand" href="${home?'#main':`${base}/`}" aria-label="Gorilla Leading"><img src="${base}/assets/gorilla-icon.png" width="38" height="38" alt=""><span>Gorilla</span></a><nav aria-label="主選單"><a class="nav-explore" href="${base}/#showcase">探索功能</a><a class="nav-help" href="${base}/help/">幫助</a>${languageMenu({base})}<a class="button nav-beta" href="${beta}"><span>加入測試</span>${icon('arrow-up-right')}</a></nav></div></header>`;

const showcasedDetails={
 park:'可以記低泊車位置、入場時間、樓層同車位，亦可以保存車位相片及使用文字辨識，方便返去搵車。',
 drive:'即時時速、G 值同駕駛動作，',
 replay:'已記錄嘅行程可以沿時間線播放，查看路線、時速、海拔及行程統計，亦可以回看加速、剎車同轉彎事件。'
};
const capabilityCard=({id,icon:glyph,detail})=>{
 const [title,description]=overviewCopy[id];
 const cardId=`feature-${id}`;
 return `<article class="capability" id="${cardId}" data-feature="${id}">
  <div class="capability-flip">
   <div class="capability-faces">
    <div class="capability-face capability-front glass">
     <span class="capability-art">${overviewArt(id,{motion:true})}</span>
     <span class="capability-copy"><strong id="${cardId}-title">${title}</strong><span>${description}</span></span>
     <span class="capability-plus" aria-hidden="true">${icon('plus')}</span>
    </div>
    <div class="capability-face capability-back glass" id="${cardId}-details" aria-hidden="true">
     <div class="capability-copy"><strong>${title}</strong><p id="${cardId}-description">${compactFeatureDetails[id]?.yue||detail||showcasedDetails[id]}${id==='drive'?' <span>加上自己鍾意嘅外觀，睇得舒服。</span>':''}</p></div>
     <span class="capability-back-icon" aria-hidden="true">${icon(glyph)}</span>
     <span class="capability-return" aria-hidden="true">${icon('arrow-right')}</span>
    </div>
   </div>
  </div>
  <button type="button" class="capability-toggle" aria-labelledby="${cardId}-title" aria-controls="${cardId}-details" aria-expanded="false"></button>
 </article>`;
};
const faqs = [
 ['點樣安裝 Gorilla？','Gorilla 目前透過 TestFlight 提供 iOS 公開測試。先安裝 Apple TestFlight，再開啟本頁嘅測試連結。測試名額及可用版本以 TestFlight 顯示為準。'],
 ['定位、相片同通知可以自己揀？','可以。各項授權由你決定，相關功能會按所需權限運作。你可以先閱讀私隱政策，了解每項功能點樣使用資料。'],
 ['行程回看有咩內容？','已記錄嘅行程可以沿時間線播放，查看路線、時速、海拔及行程統計，亦可以回看加速、剎車同轉彎事件。']
];
const screenData = [
 {id:'park',title:'泊車記憶',icon:'car',heading:['泊低架車，','放低要記嘅嘢。'],copy:['幾點入場、停喺邊層、邊個車位？','位置同相片留低咗，返去有跡可尋。'],list:['保存位置、樓層與車位','記低泊車時間','相片與文字辨識'],image:'screen-parking.webp',diagram:'parking'},
 {id:'drive',title:'行車資訊',icon:'speedometer',heading:['當下嘅行車資訊，','清楚放喺眼前。'],copy:['即時時速、G 值同駕駛動作，','加上自己鍾意嘅外觀，睇得舒服。'],list:['時速與 G 值','加速、剎車、轉彎動作','交通相機接近提醒'],image:'screen-instruments.webp',diagram:'driving'},
 {id:'replay',title:'行程回看',icon:'path',heading:['行過嘅路，','慢慢睇返。'],copy:['由路線到速度、海拔同駕駛事件，','沿住時間線，回看一程嘅細節。'],list:['路線播放與位置跟隨','速度、海拔與行程統計','拖動時間線回看'],image:'screen-replay.webp',diagram:'replay'}
];

const replayGraphic=()=>`<svg class="route-diagram" viewBox="0 0 560 180" fill="none" aria-hidden="true"><path class="map-road" d="M-20 134C85 134 54 44 160 44S244 140 331 140s58-92 154-92h95"/><path class="route-outline" d="M23 134C85 134 54 44 160 44S244 140 331 140s58-92 154-92h48"/><path id="v17-route" class="route-core" d="M23 134C85 134 54 44 160 44S244 140 331 140s58-92 154-92h48"/><circle cx="23" cy="134" r="8" class="route-start"/><circle cx="533" cy="48" r="8" class="route-end"/><g class="route-dot"><circle r="13" fill="white"/><circle r="8" fill="#0a84ff"/></g></svg>`;

export const homeMarkup = ({base,beta}) => `
<section class="hero shell" aria-labelledby="hero-title">
 <div class="hero-copy"><p class="eyebrow"><i aria-hidden="true"></i><span>iOS · 透過 TestFlight 安裝</span></p><h1 id="hero-title"><span>每一程，都記得。</span></h1><p class="hero-description"><span>泊車、快相、目的地預測，</span><br><span>到行程回看，一路細節放埋一齊。</span></p><div class="actions"><a class="button button-primary" href="${beta}">加入 iOS 測試 ${icon('arrow-up-right')}</a><a class="text-link" href="#showcase">睇全部功能 ${icon('arrow-right')}</a></div><div class="theme-bar" aria-labelledby="themes-title"><div class="theme-bar-inner glass"><div class="theme-intro"><p class="eyebrow" id="themes-title">視覺主題</p></div>${themeChoices()}</div></div></div>
 <div class="hero-scene" aria-label="功能圖解"><div class="glass hero-gauge"><div class="gauge-top"><span>${icon('speedometer')}<span>行車資訊</span></span><span class="live-mark">Gorilla</span></div><div class="gauge-number" role="img" aria-label="0 km/h"><span class="gauge-digits" aria-hidden="true">${[10,1].map(place=>`<span class="gauge-digit" data-place="${place}"><span class="digit-strip"><span class="digit-current">0</span></span></span>`).join('')}</span></div><div class="gauge-unit">km/h</div><div class="dot-track" aria-hidden="true">${Array.from({length:17},(_,i)=>`<i style="--i:${i}"></i>`).join('')}</div><div class="gauge-footer"><span>時速與 G 值</span><span>功能圖解</span></div></div><div class="glass parked-token">${icon('car')}<span>開車中</span><span class="parking-timer" data-driving-timer>0:00:00</span></div><div class="glass route-token">${icon('path')}<span>行程回看</span></div></div>
</section>



<section class="showcase shell" id="showcase" aria-labelledby="showcase-title"><div class="section-heading"><div><p class="eyebrow">Gorilla · iOS</p><h2 id="showcase-title"><span>一路嘅細節，</span><br><span>有個地方記住。</span></h2></div></div>
 <div class="showcase-layout glass"><div class="showcase-tabs" role="tablist" aria-label="探索 Gorilla 功能">${screenData.map((x,i)=>`<button id="tab-${x.id}" role="tab" aria-selected="${i===0}" aria-controls="panel-${x.id}" tabindex="${i===0?0:-1}" data-showcase="${x.id}">${icon(x.icon)}<span>${x.title}</span></button>`).join('')}</div>
 ${screenData.map((x,i)=>`<section class="showcase-panel" id="panel-${x.id}" role="tabpanel" aria-labelledby="tab-${x.id}" ${i?'hidden':''}><div class="showcase-copy"><p class="eyebrow section-number">0${i+1}</p><h3>${x.title}</h3><p class="panel-summary">${overviewCopy[x.id][1]}</p>${x.id==='replay'?replayGraphic():x.id==='drive'?`<div class="mini-force" aria-hidden="true"><span class="force-cross"></span><span class="force-orbit"></span><i></i><span class="force-caption">0.12 G</span></div>`:`<div class="memory-detail" aria-hidden="true"><span class="memory-p">P</span><div><span>Gorilla</span><strong>B2 <small>· A18</small></strong></div>${icon('camera')}</div>`}</div><figure class="screen-presentation"><div class="screen-frame"><img src="${base}/assets/v17/${x.image}" width="600" height="1304" alt="${x.title}" loading="lazy" decoding="async"></div><figcaption>iOS · Gorilla Leading</figcaption></figure></section>`).join('')}
 </div><p class="capture-note">畫面截圖保留當時嘅外觀。</p>
</section>

<section class="everyday shell" id="overview" aria-labelledby="everyday-title"><div class="section-heading"><div><p class="eyebrow">Gorilla Leading</p><h2 id="everyday-title"><span>由出發到泊低，</span><br><span>功能一眼睇晒。</span></h2></div><p>揀一項，睇吓點幫到你。</p></div><div class="everyday-grid">${featureCatalog.map(capabilityCard).join('')}</div></section>

<section class="privacy shell" id="data"><div class="glass privacy-panel"><div class="privacy-symbol">${overviewArt('data')}</div><div class="privacy-copy"><p class="eyebrow">Gorilla Leading</p><h2>資料管理</h2><p>紀錄、備份同裝置診斷。</p><a class="text-link" href="${base}/privacy/">私隱政策 ${icon('arrow-up-right')}</a></div><div class="privacy-details"><div><svg class="icon" viewBox="0 0 32 32" fill="none" aria-hidden="true"><path d="M7 4h13l5 5v19H7zM19 4v7h6M11 16h10M11 21h10" stroke="currentColor" stroke-width="2.5" stroke-linejoin="round" stroke-linecap="round"/></svg><span>到訪記錄</span></div><div><svg class="icon" viewBox="0 0 32 32" fill="none" aria-hidden="true"><path d="M25 13a10 10 0 1 0 0 8M25 5v8h-8M16 10v7l4 3" stroke="currentColor" stroke-width="2.6" stroke-linejoin="round" stroke-linecap="round"/></svg><span>備份與還原</span></div><div>${icon('shield-check')}<span>私隱政策</span></div></div></div></section>

<section class="questions shell" aria-labelledby="questions-title"><div class="section-heading"><h2 id="questions-title">出發前，問清楚。</h2><a class="text-link" href="${base}/help/">幫助 ${icon('arrow-up-right')}</a></div><div class="faq-list">${faqs.map(([q,a])=>`<details><summary>${q}<span>${icon('plus')}</span></summary><p>${a}</p></details>`).join('')}</div></section>

<section class="closing shell"><div class="closing-word" aria-hidden="true"><span data-floating-letter>G</span><span data-floating-letter>o</span><span data-floating-letter>r</span><span data-floating-letter>i</span><span data-floating-letter>l</span><span data-floating-letter>l</span><span data-floating-letter>a</span></div><h2>下一程，帶埋佢。</h2><p><span>泊低嘅位置，行過嘅路。</span><br><span>日常每一程，細節都有位置。</span></p><a class="button button-primary" href="${beta}">加入 iOS 測試 ${icon('arrow-up-right')}</a><p class="small-note">TestFlight 測試版 · 名額及版本供應以 TestFlight 為準</p></section>
<nav class="mobile-dock glass" aria-label="主選單"><a href="#showcase">${icon('speedometer')}<span>探索功能</span></a><a href="${base}/help/">${icon('list')}<span>幫助</span></a><a href="${beta}">${icon('arrow-up-right')}<span>加入測試</span></a></nav>`;

export const footerMarkup=({base,studio})=>`<footer class="footer shell"><a class="footer-brand" href="${studio}">Gorilla Leading<span>LucidTelos ${icon('arrow-up-right')}</span></a><nav aria-label="頁尾"><a href="${base}/help/">幫助</a><a href="${base}/privacy/">私隱政策</a><a href="${base}/terms/">使用條款</a><a href="mailto:lucidtelos.gorilla@gmail.com">lucidtelos.gorilla@gmail.com</a></nav><p>© 2026 LucidTelos</p></footer>`;
