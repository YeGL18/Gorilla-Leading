import {icon} from './icons-v8.mjs';
import {featureCatalog,chaptersMarkup} from './features-v9.mjs';
import {overviewArt,overviewCopy} from './overview-art-v10.mjs';

const order=['park','drive','replay','cameras','prediction','meters','airport','community','live','telemetry','appearance','data'];
export const overviewMarkup=()=>`<section class="feature-overview shell" id="overview" aria-labelledby="overview-title"><div class="section-heading"><h2 class="heading-2" id="overview-title">由出發到泊低，<br>功能一眼睇晒。</h2><p class="body-1">揀一項，睇吓點幫到你。</p></div><div class="feature-bento">${order.map(id=>{
  const feature=featureCatalog.find(f=>f.id===id),[title,description]=overviewCopy[id];
  return `<a class="feature-tile feature-tile--${id}" href="#${feature.target||`capability-${id}`}" data-feature-target ${feature.target?`data-feature-mode="${id}"`:''}><span class="tile-light" aria-hidden="true"></span><div class="tile-art">${overviewArt(id)}</div><div class="tile-copy"><h3>${title}</h3><p>${description}</p></div><span class="feature-tile-arrow" aria-hidden="true">${icon('arrow-up-right')}</span></a>`;
}).join('')}</div></section>`;
export {chaptersMarkup};
