import { mkdir, copyFile, writeFile } from 'node:fs/promises';
import { pages } from './content.mjs';

if (process.env.GORILLA_DESIGN === 'v8') {
  await import('./build-v8.mjs');
} else {

// Default output preserves the studio's existing product and support URLs.
// An empty base produces a separate deployable root for gorilla.lucidtelos.com.
const configuredBase = process.env.GORILLA_BASE ?? '/apps/gorilla-leading';
const base = configuredBase === '/' ? '' : configuredBase.replace(/\/+$/, '');
if (base && !/^\/(?:[a-zA-Z0-9_-]+\/?)+$/.test(base)) throw new Error('GORILLA_BASE must be empty or a clean absolute URL path');
const origin = new URL(process.env.GORILLA_ORIGIN ?? 'https://www.lucidtelos.com').origin;
const outputRoot = (process.env.GORILLA_OUT ?? 'dist').replace(/\/+$/, '');
const studio = 'https://www.lucidtelos.com/';
const beta = 'https://testflight.apple.com/join/eFYTTma6';
const escape = value => value.replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;').replaceAll('"', '&quot;');
const footer = `<footer class="footer"><a class="footer-brand" href="${studio}">Gorilla Leading<span>A LucidTelos app ↗</span></a><div><a href="${base}/help/">幫助</a><a href="${base}/privacy/">私隱政策</a><a href="${base}/terms/">使用條款</a><a href="${studio}">LucidTelos ↗</a></div><p>© 2026 LucidTelos · 理解你的路。</p></footer>`;
const frame = (title, description, path, body) => `<!doctype html>
<html lang="zh-Hant-HK"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1,viewport-fit=cover"><title>${escape(title === 'Gorilla Leading' ? title : `${title} — Gorilla Leading`)}</title><meta name="description" content="${escape(description)}"><meta name="theme-color" content="#080b09"><meta name="color-scheme" content="dark"><link rel="canonical" href="${origin}${base}${path}"><meta property="og:title" content="${escape(title)}"><meta property="og:description" content="${escape(description)}"><meta property="og:type" content="website"><meta property="og:url" content="${origin}${base}${path}"><meta property="og:image" content="${origin}${base}/assets/gorilla-icon.png"><link rel="icon" href="${base}/assets/gorilla-icon.png"><link rel="stylesheet" href="${base}/gorilla.css"></head><body>
<a class="skip" href="#main">跳至內容</a><header class="nav"><a class="nav-mark" href="${studio}" aria-label="Gorilla Leading · 返回 LucidTelos"><img src="${base}/assets/gorilla-icon.png" width="38" height="38" alt=""><span>Gorilla Leading<small>A LucidTelos app ↗</small></span></a><nav aria-label="主選單"><a class="nav-explore" href="${base}/#explore">認識 Gorilla</a><a href="${base}/help/">幫助</a><a class="nav-beta" href="${beta}">加入測試 <span aria-hidden="true">↗</span></a></nav></header><main id="main">${body}</main>${footer}</body></html>`;

// Minimal diagrams explain each capability; they do not imitate an app screen.
const productVisual = (name, alt, caption, eager = false) => {
  const height = name === 'home' ? 620 : 580;
  return `<figure class="product-visual product-visual--${name}"><img src="${base}/assets/feature-${name}-v7.svg" alt="${escape(alt)}" width="800" height="${height}" ${eager ? 'fetchpriority="high"' : 'loading="lazy"'} decoding="async"><figcaption>${caption}<span>功能示意</span></figcaption></figure>`;
};

const home = `
<section class="product-hero section"><div class="hero-copy"><a class="back-link" href="${studio}#work">← LucidTelos · 所有作品</a><p class="beta-label"><span></span> iOS · TestFlight 公開測試</p><h1>記得點出發，<br><span>亦記得停喺邊。</span></h1><p class="hero-en">Every drive. <br>Every little detail.</p><p class="hero-description">泊車位置、行車資訊、行程回看。<br>散落一路嘅細節，Gorilla 幫你放埋一齊。</p><div class="hero-actions"><a class="button button-primary" href="${beta}">加入 iOS 測試 <span>↗</span></a><a class="text-link" href="#explore">認識 Gorilla <span>↓</span></a></div><p class="small-note">透過 TestFlight 安裝。名額與版本供應以 TestFlight 為準。</p></div><div class="hero-art">${productVisual('home', '簡潔路線示意，由出發點連到圓方停車場示範地點', '由出發，到泊低。', true)}</div></section>
<nav class="journey-nav section" aria-label="探索功能"><a href="#park"><span class="journey-icon parking-icon">P</span><span><small>01 / PARK</small>泊低，記住細節</span><span class="journey-arrow">↗</span></a><a href="#drive"><span class="journey-icon drive-icon">↗</span><span><small>02 / DRIVE</small>出發，睇清當下</span><span class="journey-arrow">↗</span></a><a href="#replay"><span class="journey-icon replay-icon">↺</span><span><small>03 / REPLAY</small>行過，慢慢睇返</span><span class="journey-arrow">↗</span></a></nav>
<section id="explore" class="explore-intro section"><p class="eyebrow">YOUR EVERYDAY DRIVING COMPANION</p><h2>由出發，到搵返架車。<br><span>一路嘅小事，都有位置。</span></h2></section>
<section id="park" class="feature-section park-section"><div class="feature-inner section"><div class="feature-copy"><p class="feature-label"><span>01</span> PARKING MEMORY</p><h2>泊低架車，<br>唔使記晒一切。</h2><p class="feature-description">幾點入場、停喺邊層、邊個車位？<br>保存位置同相片，下次返去有跡可尋。</p><ul class="feature-list"><li>泊車時間、位置、樓層與車位記錄</li><li>保存車位相片，支援文字辨識</li><li>查看附近香港咪錶，再導航到所選位置</li></ul><p class="feature-en">Leave the car. Keep the details.</p></div>${productVisual('parking', '位置、時間與相片三項泊車記憶功能的簡化示意', '位置、時間、相片，一齊記住。')}</div></section>
<section id="drive" class="feature-section drive-section"><div class="feature-inner section">${productVisual('drive', '以靜止時速及 G 值圖形簡單說明行車資訊', '需要嘅資訊，清楚睇見。')}<div class="feature-copy"><p class="feature-label"><span>02</span> LIVE INSTRUMENTS</p><h2>行車資訊，<br>一眼就睇清。</h2><p class="feature-description">時速、G 值、目前動作，放喺同一個畫面。揀返你鍾意嘅外觀，建立自己熟悉嘅行車視野。</p><ul class="feature-list"><li>即時時速、G 值與駕駛動作</li><li>交通相機接近提醒</li><li>可連接 Windows《神力科莎》遊戲遙測</li></ul><p class="feature-en">A clearer view of the drive.</p></div></div></section>
<section id="replay" class="feature-section replay-section"><div class="feature-inner section"><div class="feature-copy"><p class="feature-label"><span>03</span> TRIP REPLAY</p><h2>行過嘅路，<br>可以慢慢睇返。</h2><p class="feature-description">沿住時間線回看已記錄嘅行程。由路線，到速度與海拔變化，睇返一路發生過嘅細節。</p><ul class="feature-list"><li>路線播放與藍點跟隨</li><li>時速、海拔及行程統計</li><li>加速、剎車與轉彎事件</li></ul><p class="feature-en">Your journey, a little more visible.</p></div>${productVisual('replay', '以起終點路線及時間線簡單說明行程回看', '行過嘅路，慢慢睇返。')}</div></section>
<section class="your-choice section"><div class="choice-mark" aria-hidden="true">✓</div><div><p class="eyebrow">YOUR DATA. YOUR CHOICE.</p><h2>陪你行，<br>選擇仍然喺你手。</h2></div><div class="choice-copy"><p>定位、相片同通知，由你決定授權。<br>了解每項功能點樣使用資料，再選擇保留或分享。</p><a class="text-link" href="${base}/privacy/">睇私隱政策 <span>↗</span></a></div></section>
<section class="beta-section section"><div><p class="eyebrow">LET’S TAKE IT FOR A DRIVE</p><h2>下一程，<br>帶埋 Gorilla。</h2><p>加入 iOS 測試，一齊留意日常駕駛嘅小細節。</p></div><div><a class="button button-primary" href="${beta}">加入 TestFlight <span>↗</span></a><p class="small-note">iOS 測試版 · 名額與版本供應以 TestFlight 為準。</p></div></section>
<section class="support section"><div><p class="eyebrow">A LITTLE HELP</p><h2>有嘢想問？</h2><a class="contact-email" href="mailto:lucidtelos.gorilla@gmail.com">lucidtelos.gorilla@gmail.com ↗</a><p class="small-note">請附上 App／系統版本及重現步驟，<br>並遮蓋截圖中的私人資料。</p></div><div class="resource-links"><a href="${base}/help/"><span>幫助中心<small>Help & support</small></span><span>↗</span></a><a href="${base}/privacy/"><span>私隱政策<small>Privacy policy</small></span><span>↗</span></a><a href="${base}/terms/"><span>使用條款<small>Terms of use</small></span><span>↗</span></a></div></section>`;

const out = `${outputRoot}${base}`;
await mkdir(`${out}/assets`, {recursive:true});
const assets = ['gorilla-icon.png',
  ...['home', 'parking', 'drive', 'replay'].map(name => `feature-${name}-v7.svg`)];
for (const name of assets) await copyFile(`assets/${name}`, `${out}/assets/${name}`);
await copyFile('gorilla.css', `${out}/gorilla.css`);
await writeFile(`${out}/index.html`, frame('Gorilla Leading', '記得點出發，亦記得停喺邊。泊車記憶、香港咪錶、即時時速與行程回看。', '/', home));
for (const [key,page] of Object.entries(pages)) {
  await mkdir(`${out}/${key}`, {recursive:true});
  const sections = page.sections.map(([title,raw],i)=>{
    let text = raw;
    if (key === 'privacy' && title === '本網站與支援電郵') text = raw.replace('網站託管商 OpenAI 及其服務供應商', '網站託管商 Cloudflare 及其服務供應商');
    return `<section id="section-${i+1}"><h2>${escape(title)}</h2><p>${escape(text)}</p></section>`;
  }).join('');
  const providers = key === 'privacy' ? '<section><h2>服務政策參考</h2><p><a href="https://www.apple.com/legal/privacy/">Apple 私隱政策</a> · <a href="https://www.cloudflare.com/privacypolicy/">Cloudflare 私隱政策</a> · <a href="https://policies.google.com/privacy">Google 私隱政策</a> · <a href="https://sunrise-sunset.org/privacy">Sunrise-Sunset.org</a></p></section>' : key === 'terms' ? '<section><h2>Apple 授權協議</h2><p><a href="https://www.apple.com/legal/internet-services/itunes/dev/stdeula/">Apple 標準使用者授權協議</a></p></section>' : '';
  const toc = page.sections.map(([title],i)=>`<a href="#section-${i+1}">${escape(title)}</a>`).join('');
  const body = `<section class="document-heading section"><a class="back-link" href="${base}/">← GORILLA LEADING</a><p class="label">${escape(page.english)}</p><h1>${escape(page.title)}</h1><p class="zh">${escape(page.intro)}</p><p class="small-note">原內容更新於 2026 年 10 月 25 日 · 網站遷移至 LucidTelos</p></section><div class="document section"><aside aria-label="頁內目錄">${toc}</aside><article>${sections}${providers}<a class="text-link" href="${base}/">← 返回 Gorilla Leading</a></article></div>`;
  await writeFile(`${out}/${key}/index.html`, frame(`${page.title} · Gorilla Leading`, page.intro, `/${key}/`, body));
}
console.log(`Built Gorilla Leading and three support pages in ${out}/ (canonical: ${origin}${base}/)`);
}
