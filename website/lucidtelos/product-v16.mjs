import {icon} from './icons-v8.mjs';
import {overviewMarkup,chaptersMarkup} from './features-v16.mjs';
import {detailArt} from './detail-art-v13.mjs';
import {languageMenu} from './languages-v14.mjs';
import {wordmarkMarkup} from './wordmark-v15.mjs';
import {overviewArt} from './overview-art-v10.mjs';

export const faqs = [
  ['點樣安裝 Gorilla？','Gorilla 目前透過 TestFlight 提供 iOS 公開測試。先安裝 Apple TestFlight，再開啟本頁嘅測試連結。測試名額及可用版本以 TestFlight 顯示為準。'],
  ['泊車記憶可以保存啲咩？','可以記低泊車位置、入場時間、樓層同車位，亦可以保存車位相片及使用文字辨識，方便返去搵車。'],
  ['香港咪錶功能點用？','你可以查看附近香港咪錶，揀選位置後再導航前往。泊車安排及現場情況請以實際標示為準。'],
  ['行程回看有咩內容？','已記錄嘅行程可以沿時間線播放，查看路線、時速、海拔及行程統計，亦可以回看加速、剎車同轉彎事件。'],
  ['可以連接模擬賽車遊戲？','可以連接 Windows《神力科莎》遊戲遙測，喺 Gorilla 查看行車資訊。連線方式及設定請參考幫助中心。'],
  ['定位、相片同通知可以自己揀？','可以。各項授權由你決定，相關功能會按所需權限運作。你可以先閱讀私隱政策，了解每項功能點樣使用資料。']
];

export const homeMarkup = ({base,beta}) => `
<section class="hero shell" aria-labelledby="hero-title">
  <p class="hero-brand">Gorilla Leading <span>iOS</span></p>
  <div class="hero-intro">
    <h1 class="heading-1" id="hero-title">每一程，都記得。</h1>
    <div class="hero-summary-row"><p class="body-1 hero-description">泊車、快相、目的地預測，<br>到行程回看，一路細節放埋一齊。</p><div class="hero-conversion"><a class="button button-primary" href="${beta}">加入 iOS 測試 ${icon('arrow-up-right')}</a><p class="caption-2 hero-note">iOS · 透過 TestFlight 安裝</p></div></div>
  </div>
  <div class="hero-belt">
    <nav class="hero-journey" aria-label="探索 Gorilla 功能"><a href="#scene-park" data-feature-target data-feature-mode="park">${icon('car')}<span>泊車記憶</span>${icon('arrow-up-right')}</a><a href="#scene-drive" data-feature-target data-feature-mode="drive">${icon('speedometer')}<span>行車資訊</span>${icon('arrow-up-right')}</a><a href="#scene-replay" data-feature-target data-feature-mode="replay">${icon('path')}<span>行程回看</span>${icon('arrow-up-right')}</a></nav>
    <div class="hero-route-canvas" aria-hidden="true"><div class="hero-route-art">${overviewArt('replay')}</div><div class="hero-gauge-art">${overviewArt('drive')}</div></div>
    <a class="hero-next" href="#overview">睇全部功能 ${icon('arrow-right')}</a>
  </div>
</section>

${overviewMarkup()}

<section class="experience shell" id="experience" aria-labelledby="experience-title" data-active="park">
  <div class="section-heading"><h2 class="heading-2" id="experience-title">一路嘅細節，<br>有個地方記住。</h2><p class="body-1">落車前，留低泊車位置。<br>行車時，睇清當下。<br>行完一程，再慢慢回看。</p></div>
  <div class="experience-layout">
  <nav class="scene-tabs" aria-label="探索 Gorilla 功能">
    <a id="tab-park" href="#scene-park" data-step="01" data-mode="park" data-accent="warm" aria-current="true">${icon('car')}泊車記憶</a>
    <a id="tab-drive" href="#scene-drive" data-step="02" data-mode="drive" data-accent="ice">${icon('speedometer')}行車資訊</a>
    <a id="tab-replay" href="#scene-replay" data-step="03" data-mode="replay" data-accent="violet">${icon('path')}行程回看</a>
  </nav>
  <div class="scene-stage spotlight-surface">
    <span class="surface-light" aria-hidden="true"></span>
    <section class="scene scene-park has-scene-art" id="scene-park" aria-labelledby="tab-park">
      <div class="scene-copy"><h3 class="heading-3">泊低架車，<br>放低要記嘅嘢。</h3><p class="body-1">幾點入場、停喺邊層、邊個車位？<br>位置同相片留低咗，返去有跡可尋。</p><ul class="plain-list"><li>${icon('map-pin')}保存位置、樓層與車位</li><li>${icon('clock')}記低泊車時間</li><li>${icon('camera')}相片與文字辨識</li></ul></div>
      <figure class="scene-visual">
        <img src="${base}/assets/parking-memory-scene-v9-1536.webp" srcset="${base}/assets/parking-memory-scene-v9-960.webp 960w, ${base}/assets/parking-memory-scene-v9-1536.webp 1536w" sizes="(max-width: 760px) calc(100vw - 96px), (max-width: 1264px) 45vw, 566px" width="1536" height="1024" loading="lazy" decoding="async" alt="泊車記憶場景示意：紅色 BMW 概念車停喺 P1 區、B2 層嘅 A18 車位。柱上分別標示 P1 同 B2，車位地面寫住 B2-A18。" aria-describedby="parking-scene-caption">
        <figcaption id="parking-scene-caption"><span>功能場景示意</span><span>入場 12:40 · P1 區 · B2 層 · A18 車位</span></figcaption>
      </figure>
    </section>
    <section class="scene scene-drive" id="scene-drive" aria-labelledby="tab-drive">
      <div class="scene-copy"><h3 class="heading-3">當下嘅行車資訊，<br>清楚放喺眼前。</h3><p class="body-1">即時時速、G 值同駕駛動作，<br>加上自己鍾意嘅外觀，睇得舒服。</p><ul class="plain-list"><li>${icon('speedometer')}時速與 G 值</li><li>${icon('car')}加速、剎車、轉彎動作</li><li>${icon('camera')}交通相機接近提醒</li></ul></div>
      <figure class="scene-visual scene-diagram" aria-labelledby="drive-scene-caption">${detailArt('drive')}<figcaption id="drive-scene-caption"><span>功能圖解</span><span>時速、G 值與駕駛動作</span></figcaption></figure>
    </section>
    <section class="scene scene-replay" id="scene-replay" aria-labelledby="tab-replay">
      <div class="scene-copy"><h3 class="heading-3">行過嘅路，<br>慢慢睇返。</h3><p class="body-1">由路線到速度、海拔同駕駛事件，<br>沿住時間線，回看一程嘅細節。</p><ul class="plain-list"><li>${icon('path')}路線播放與位置跟隨</li><li>${icon('speedometer')}速度、海拔與行程統計</li><li>${icon('clock')}拖動時間線回看</li></ul></div>
      <figure class="scene-visual scene-diagram" aria-labelledby="replay-scene-caption">${detailArt('replay')}<figcaption id="replay-scene-caption"><span>功能圖解</span><span>路線與播放時間線</span></figcaption></figure>
    </section>
  </div>
  </div>
</section>

<section class="statement shell" aria-label="Gorilla 的陪伴"><p><span>你專心揸。</span><br><span class="statement-secondary">細節，交畀 Gorilla。</span></p></section>

${chaptersMarkup({base})}

<section class="getting-started shell" aria-labelledby="start-title"><h2 class="heading-2" id="start-title">裝好，就出發。</h2><ol class="start-steps"><li><h3 class="title-1">加入 TestFlight</h3><p class="body-1">透過 Apple TestFlight<br>安裝 Gorilla iOS 測試版。</p></li><li><h3 class="title-1">揀需要嘅授權</h3><p class="body-1">按所用功能授權定位、相片同通知。<br>選擇由你決定。</p></li><li><h3 class="title-1">開始記低一程</h3><p class="body-1">睇行車資訊，記低泊車細節，<br>再回看行過嘅路。</p></li></ol></section>

<section class="questions shell" id="questions" aria-labelledby="questions-title"><h2 class="heading-2" id="questions-title">出發前，問清楚。</h2><div class="faq-list">${faqs.map(([q,a])=>`<details><summary class="title-2">${q}<span>${icon('plus')}</span></summary><p class="body-1">${a}</p></details>`).join('')}</div><p class="body-1 faq-help">仲有其他問題？<a href="mailto:lucidtelos.gorilla@gmail.com">搵我哋 ${icon('arrow-up-right')}</a></p></section>

<section class="closing shell" aria-labelledby="closing-title"><div class="closing-inner"><p class="closing-name" aria-hidden="true">${wordmarkMarkup}</p><h2 class="heading-2" id="closing-title">下一程，帶埋佢。</h2><p class="body-1">泊低嘅位置，行過嘅路。<br>日常每一程，細節都有位置。</p><a class="button button-primary" href="${beta}">加入 iOS 測試 ${icon('arrow-up-right')}</a><p class="caption-2">TestFlight 測試版 · 名額及版本供應以 TestFlight 為準</p></div></section>`;

export const navMarkup = ({base,beta,studio,home}) => `<header class="nav-shell"><div class="nav"><a class="nav-mark" href="${studio}" aria-label="Gorilla Leading · 返回 LucidTelos"><span class="brand-g" aria-hidden="true">G</span><span>Gorilla</span></a><nav aria-label="主選單"><a class="nav-explore" href="${base}/#overview" ${home?'aria-current="page"':''}>探索功能</a><a class="nav-help" href="${base}/help/">幫助</a>${languageMenu({base})}<a class="nav-beta" href="${beta}"><span>加入測試</span>${icon('arrow-up-right')}</a></nav></div></header>`;

export const footerMarkup = ({base,studio}) => `<footer class="footer shell"><div class="footer-top"><a class="footer-brand" href="${studio}">Gorilla Leading<span>A LucidTelos app ${icon('arrow-up-right')}</span></a><a class="footer-email" href="mailto:lucidtelos.gorilla@gmail.com">lucidtelos.gorilla@gmail.com ${icon('arrow-up-right')}</a></div><div class="footer-bottom"><p>© 2026 LucidTelos</p><nav aria-label="頁尾"><a href="${base}/help/">幫助</a><a href="${base}/privacy/">私隱政策</a><a href="${base}/terms/">使用條款</a><a href="${studio}#work">所有作品 ${icon('arrow-up-right')}</a></nav></div></footer>`;
