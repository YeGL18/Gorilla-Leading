// DOM/animation integration checks. Dependencies are temporary QA tools only.
import {readFile,writeFile} from 'node:fs/promises';
import {createRequire} from 'node:module';
import {fileURLToPath} from 'node:url';
import assert from 'node:assert/strict';
import vm from 'node:vm';
const require=createRequire('/private/tmp/gorilla-website-qa-v14/package.json');
const {parseHTML}=require('linkedom');
const {svgPathProperties}=require('svg-path-properties');
const root=new URL('../',import.meta.url);
const read=name=>readFile(new URL(name,root),'utf8');
const html=await read('review-dist/index.html');
const {window}=parseHTML(html);
const {document}=window;
const storage=new Map();
const location={href:'https://gorilla.lucidtelos.com/?lang=yue'};
const observers=[];
class Observer{
  constructor(callback){this.callback=callback;observers.push(this);}
  observe(){}
}
const context=vm.createContext({window,document,NodeFilter:{SHOW_TEXT:4},URL,console,
  CustomEvent:window.CustomEvent,Event:window.Event,
  location,history:{replaceState:(_s,_t,url)=>location.href=url.href},
  localStorage:{getItem:k=>storage.get(k),setItem:(k,v)=>storage.set(k,v)},
  navigator:{languages:['zh-HK']},
  IntersectionObserver:Observer,
  addEventListener:window.addEventListener.bind(window),
  requestAnimationFrame:()=>0,cancelAnimationFrame:()=>{},setTimeout,clearTimeout,Date,performance
});
vm.runInContext(await read('review-dist/languages.js'),context);
vm.runInContext(await read('language-v14.js'),context);
if(!window.gorillaI18n)document.dispatchEvent(new window.Event('DOMContentLoaded'));
const copy=window.gorillaLocaleCopy;
assert.equal(copy.catalog.length,20);
for(const [id,name,tag] of copy.catalog){
  const choice=document.querySelector(`[data-language-choice="${id}"]`);
  document.querySelector('.language-menu').open=true;
  choice.dispatchEvent(new window.Event('click',{bubbles:true,cancelable:true}));
  assert.equal(document.documentElement.lang,tag);
  assert.equal(document.querySelector('#hero-title').textContent,copy.translations[id][5]);
  assert.equal(document.querySelector('.capability-list details p').textContent,copy.translations[id][78]);
  assert.equal(document.querySelector('.faq-list details p').textContent,copy.translations[id][104]);
  assert.equal(document.querySelector('img').getAttribute('alt'),copy.translations[id][129]);
  assert.equal(document.querySelector('[data-language-current]').textContent,name);
  assert.equal(choice.getAttribute('aria-current'),'true');
  assert.equal(document.querySelectorAll('[data-language-choice][aria-current]').length,1);
  assert.equal(storage.get('lt-lang'),id);
  assert.equal(new URL(location.href).searchParams.get('lang'),id);
  assert.equal(document.querySelector('.language-menu').open,false);
}
// Restore the source language to exercise animation resets without translation noise.
document.querySelector('[data-language-choice="yue"]').dispatchEvent(new window.Event('click',{bubbles:true,cancelable:true}));
const menu=document.querySelector('.language-menu');
menu.open=true;
const escape=new window.Event('keydown');escape.key='Escape';document.dispatchEvent(escape);
assert.equal(menu.open,false);

// GSAP's actual engine and the actual SVG path are used, not a timing mock.
window.requestAnimationFrame=()=>0;window.cancelAnimationFrame=()=>{};
window.getComputedStyle=el=>({getPropertyValue:key=>el.style.getPropertyValue(key)||'0'});
vm.runInContext(await read('assets/vendor/gsap-3.15.1.min.js'),context);
const g=window.gsap;
g.ticker.sleep();
vm.runInContext(await read('scene-motion-v14.js'),context);
const reduced=new window.EventTarget();reduced.matches=false;
const motion=window.createGorillaSceneMotion(g,reduced);
const drive=document.querySelector('#scene-drive'),replay=document.querySelector('#scene-replay');
const path=replay.querySelector('[data-replay-route]');
const geometry=new svgPathProperties(path.getAttribute('d'));
path.getTotalLength=()=>geometry.getTotalLength();path.getPointAtLength=n=>geometry.getPointAtLength(n);
const active=()=>g.globalTimeline.getChildren(false,false,true).at(-1);
motion.activate(drive,true);g.ticker.sleep();
let timeline=active();timeline.pause();
timeline.seek(1.7,false);assert.equal(drive.querySelector('[data-speed-value]').textContent,'64');
timeline.seek(3.6,false);assert.equal(drive.querySelector('[data-speed-value]').textContent,'0');
assert.equal(Number(drive.querySelector('[data-g-dot]').getAttribute('cx')),466);
motion.activate(drive,true);g.ticker.sleep();timeline=active();timeline.pause().seek(.9,false);
assert.ok(Number(drive.querySelector('[data-speed-value]').textContent)>0);
motion.activate(replay,true);g.ticker.sleep();timeline=active();timeline.pause();
assert.equal(drive.querySelector('[data-speed-value]').textContent,'0');
timeline.seek(3.6,false);
const marker=replay.querySelector('[data-route-marker]');
const position=marker.getAttribute('transform').match(/[-\d.]+/g).map(Number);
assert.ok(Math.abs(position[0]-452)<.01&&Math.abs(position[1]-191)<.01);
assert.equal(Number(replay.querySelector('[data-replay-cursor]').getAttribute('cx')),531);
motion.stop();assert.equal(marker.getAttribute('transform'),'translate(279 110)');
assert.equal(Number(replay.querySelector('[data-replay-cursor]').getAttribute('cx')),314);
reduced.matches=true;motion.activate(drive,true);
assert.equal(g.globalTimeline.getChildren(false,false,true).length,0);
reduced.matches=false;
window.startGorillaWordSheen(g,reduced);g.ticker.sleep();
const sheen=active();
assert.equal(sheen.repeat(),-1);assert.equal(sheen.paused(),true);
observers.at(-1).callback([{isIntersecting:true}]);assert.equal(sheen.paused(),false);
observers.at(-1).callback([{isIntersecting:false}]);assert.equal(sheen.paused(),true);
assert.ok(Math.abs(sheen.duration()-56.4)<.001);
const light=document.querySelector('[data-sheen-gradient]');
const band=document.querySelector('[data-sheen-band]');
const word=document.querySelector('.closing-wordmark');
assert.equal(word.querySelectorAll('mask use').length,1);
assert.equal(word.querySelectorAll('linearGradient').length,1);
sheen.seek(.3,false);assert.ok(Number(band.getAttribute('opacity'))>0&&Number(band.getAttribute('opacity'))<.38);
sheen.seek(2.5,false);
const glowX=Number(light.getAttribute('gradientTransform').match(/[-\d.]+/)[0]);
assert.ok(Math.abs(glowX-Number(word.dataset.sheenWidth)/2)<.01);
assert.equal(Number(band.getAttribute('opacity')),.38);
sheen.seek(4.9,false);assert.ok(Number(band.getAttribute('opacity'))>0&&Number(band.getAttribute('opacity'))<.38);
sheen.seek(6,false);assert.equal(Number(band.getAttribute('opacity')),0);
g.globalTimeline.clear();g.ticker.sleep();
const result={languages:20,copyEntriesPerLocale:130,languageSwitches:'all 20 passed; hero, details, FAQ, alt text, persistence, URL and current option checked',menuEscape:'passed',driving:'0 → 64 → 0; interrupted transition resets',replay:'actual SVG route reaches endpoint; cursor reaches end; leaving resets both',reducedMotion:'does not create feature timeline',wordSheen:'single full-word mask and continuous gradient; smooth opacity entry/exit, dark pause, centered half-way position; iOS cadence and viewport gating',limits:'DOM and GSAP checks only; no new browser render or screenshot download'};
await writeFile(new URL('preview/polish-v14-integration-qa.json',root),JSON.stringify(result,null,2)+'\n');
console.log(JSON.stringify(result,null,2));
