import {icon} from './icons-v8.mjs';
import {overviewArt,overviewCopy} from './overview-art-v10.mjs';

// User-visible capabilities checked against the current App source, read-only.
export const featureCatalog = [
  {id:'park',icon:'car',title:'泊車記憶',description:'位置、時間、相片、樓層同車位，一齊記住。',highlights:['相片與車位資料辨識','氣壓與移動資訊輔助樓層探測','車載藍牙輔助落車判斷','搵車資料分享卡'],target:'scene-park',evidence:['Views/GorillaOnboardingView.swift','ContentView.swift','Views/SettingsView.swift','Views/FindCarShareView.swift']},
  {id:'cameras',icon:'camera',title:'快相提醒',description:'測速／衝紅燈相機接近提示，支援聲音與語音提醒。',detail:'查看地圖上嘅測速及衝紅燈相機，行車接近時接收提示。提示音、語音內容同顯示方式可以喺設定調整。',evidence:['Models/TrafficCamera.swift']},
  {id:'prediction',icon:'path',title:'預測目的地',description:'按到訪習慣提示下一站，地圖路線與預計行車時間一齊睇。',detail:'Gorilla 從慣常到訪地點及行程模式提供目的地預測。你亦可以搜尋、選擇同管理目的地，再查看地圖路線、距離與預計行車時間。',evidence:['Views/GorillaOnboardingView.swift','Models/Destination.swift','Views/SettingsView.swift']},
  {id:'meters',icon:'map-pin',title:'香港咪錶',description:'附近咪錶、空置狀態與適用車型，留喺地圖上。',detail:'查看附近香港咪錶，按空置狀態同適用車型揀選位置，再導航前往。泊位狀態以所取得資料及現場情況為準。',evidence:['Views/GorillaOnboardingView.swift','Views/ParkingMeterViews.swift']},
  {id:'drive',icon:'speedometer',title:'即時行車資訊',description:'時速、G 值，以及加速、剎車同轉彎動作。',target:'scene-drive',evidence:['ContentView.swift','Views/SettingsView.swift']},
  {id:'replay',icon:'path',title:'行程回看',description:'路線播放、時間線、速度、海拔與行程統計。',target:'scene-replay',evidence:['Views/TripReplayView.swift','Models/TripReplay.swift']},
  {id:'airport',icon:'arrow-up-right',title:'機場落客指南',description:'按航司代碼查看客運大樓同落客區一般指引。',detail:'輸入航班編號後，按航司代碼查看客運大樓及落客區一般指引，並查看路線距離。呢項功能提供一般落客資料及大約位置，並非航班即時資訊；當日安排以機場及航司指示為準。',evidence:['Views/AirportDropOffGuide.swift','Models/AirportDropOff.swift']},
  {id:'community',icon:'car',title:'泊車互助',description:'掃描車牌、發送車主提醒、查看提醒對話。',detail:'掃描或手動輸入車牌，核對後發送泊車提醒。你可以綁定自己嘅車牌，查看互助服務內嘅提醒對話；相關連線功能需要使用已設定嘅服務。',evidence:['Views/ParkingCommunityView.swift']},
  {id:'live',icon:'clock',title:'即時動態與靈動島',description:'行車同泊車狀態，留喺鎖定畫面同靈動島。',detail:'透過 Live Activity 查看重要狀態；支援嘅 iPhone 亦可以喺靈動島查看。泊車記憶、行車及目的地資訊，按目前狀態顯示。',evidence:['Views/GorillaOnboardingView.swift','Views/LiveActivityPreviewTestView.swift']},
  {id:'telemetry',icon:'game-controller',title:'遊戲遙測',description:'連接 Windows《神力科莎》，查看遊戲行車資訊。',detail:'支援連接 Windows《神力科莎》遊戲遙測，喺 Gorilla 查看遊戲行車資訊。相關網絡與遊戲設定可以喺幫助中心查看。',evidence:['Views/SettingsView.swift']},
  {id:'appearance',icon:'list',title:'日夜外觀與音效',description:'配色、光效、日出日落變化、提示音同觸感。',detail:'揀選適合自己嘅外觀、配色、光效與數字顯示方式；支援按日出日落時段變化嘅外觀，以及提示音同觸感設定。',evidence:['Views/SettingsView.swift']},
  {id:'data',icon:'shield-check',title:'紀錄、備份與診斷',description:'地點、到訪紀錄、備份還原與效能記錄。',detail:'管理已記錄嘅地點、泊車點及到訪紀錄。資料工具可以匯出同還原 App 備份，保留相關設定、相片及行程資料；效能檢查亦可以記錄電量、裝置溫度狀態、CPU 與記憶體等診斷資訊。',evidence:['Views/SettingsView.swift','Views/DataToolsView.swift','Views/PerformanceSessionView.swift']}
];

export const overviewMarkup = () => `<section class="feature-overview shell" id="overview" aria-labelledby="overview-title"><div class="section-heading"><h2 class="heading-2" id="overview-title">由出發到泊低，<br>功能一眼睇晒。</h2><p class="body-1">揀一項，睇吓點幫到你。</p></div><div class="feature-bento">${featureCatalog.map(f=>{const [title,description]=overviewCopy[f.id];return `<a class="feature-tile feature-tile--${f.id}" href="#${f.target||`capability-${f.id}`}" data-feature-target ${f.target?`data-feature-mode="${f.id}"`:''}><span class="tile-light" aria-hidden="true"></span><div class="tile-art">${overviewArt(f.id)}</div><div class="tile-copy"><h3>${title}</h3><p>${description}</p></div><span class="feature-tile-arrow" aria-hidden="true">${icon('arrow-up-right')}</span></a>`;}).join('')}</div></section>`;

export const chaptersMarkup = ({base}) => `<section class="feature-chapters shell" id="details" aria-labelledby="chapters-title"><div class="section-heading"><h2 class="heading-2" id="chapters-title">再睇細節。</h2><a class="text-link" href="${base}/help/">功能與設定幫助 ${icon('arrow-up-right')}</a></div><div class="capability-list">${featureCatalog.filter(f=>!f.target).map(f=>`<details id="capability-${f.id}"><summary><span class="capability-title">${icon(f.icon)}${f.title}</span>${icon('plus')}</summary><p class="body-1">${f.detail}</p></details>`).join('')}</div></section>`;
