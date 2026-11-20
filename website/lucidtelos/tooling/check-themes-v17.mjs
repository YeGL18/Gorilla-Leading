// Dependency-free, no browser/screenshot/network. Run: node tooling/check-themes-v17.mjs
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import vm from 'node:vm';
import { performance } from 'node:perf_hooks';

const source = await readFile(new URL('../themes-v17.js', import.meta.url), 'utf8');
const swift = await readFile(new URL('../../../GorillaTranslate/Models/TimePhase.swift', import.meta.url), 'utf8');
const animated = await readFile(new URL('../../../GorillaTranslate/Views/AnimatedBackground.swift', import.meta.url), 'utf8');

class Emitter {
  listeners = new Map();
  addEventListener(type, fn, options) {
    const list = this.listeners.get(type) || [];
    list.push({ fn, once: options?.once }); this.listeners.set(type, list);
  }
  removeEventListener(type, fn) { this.listeners.set(type, (this.listeners.get(type) || []).filter(item => item.fn !== fn)); }
  dispatchEvent(event) {
    for (const listener of [...(this.listeners.get(event.type) || [])]) {
      if (listener.once) this.removeEventListener(event.type, listener.fn);
      listener.fn(event);
    }
  }
}
class Element extends Emitter {
  dataset = {}; style = {}; attributes = {}; value = ''; hidden = false; textContent = '';
  setAttribute(name, value) { this.attributes[name] = value; }
  closest(selector) { return selector === 'button[data-theme-choice]' && this.dataset.themeChoice ? this : null; }
}
function context2d() {
  return {
    clears: 0, draws: 0, fills: 0, lastImage: null,
    clearRect() { this.clears++; }, drawImage() { this.draws++; },
    createImageData(w, h) { return { data: new Uint8ClampedArray(w * h * 4), width: w, height: h }; },
    putImageData(image) { this.lastImage = image; },
    fillRect() {}, beginPath() {}, ellipse() {}, fill() { this.fills++; }
  };
}
function fixture({ stored, blocked = false, reduced = false, canvasSupport = true, loading = false } = {}) {
  const window = new Emitter(), document = new Emitter(), root = new Element();
  root.lang = 'yue';
  const buttons = Array.from({ length: 2 }, () => ['orb', 'time', 'knight', 'm3'].map(theme => { const el = new Element(); el.dataset.themeChoice = theme; return el; })).flat();
  const input = new Element(), output = new Element(), controls = [new Element(), new Element()], labels = [new Element(), new Element()];
  const canvas = new Element(), mainContext = context2d(), buffers = [];
  canvas.width = 1; canvas.height = 1;
  canvas.getBoundingClientRect = () => ({ width: 1024, height: 768 });
  canvas.getContext = () => canvasSupport ? mainContext : null;
  document.readyState = loading ? 'loading' : 'complete';
  document.visibilityState = 'visible'; document.documentElement = root;
  document.getElementById = id => ({ 'ambient-canvas': canvas, 'daylight-hour': input, 'daylight-clock': output })[id] || null;
  document.querySelectorAll = selector => ({ 'button[data-theme-choice]': buttons, '[data-time-controls]': controls, '[data-phase-label]': labels })[selector] || [];
  document.createElement = tag => {
    assert.equal(tag, 'canvas');
    const ctx = context2d(), el = { width: 1, height: 1, getContext: () => ctx, ctx };
    buffers.push(el); return el;
  };
  const media = new Emitter(); media.matches = reduced;
  Object.assign(window, { innerWidth: 1024, innerHeight: 768, devicePixelRatio: 3, matchMedia: () => media });
  let now = 0, serial = 0, observer;
  const frames = new Map(), timers = new Map(), storage = new Map(stored ? [['gorilla-theme-v17', stored]] : []), events = [];
  document.addEventListener('gorilla:themechange', e => events.push(e.detail));
  class FixedDate extends Date {
    constructor(...args) { super(...(args.length ? args : [2026, 10, 6, 10, 23, 45])); }
    static now() { return new FixedDate().getTime() + now; }
  }
  const sandbox = {
    window, document, Date: FixedDate, performance: { now: () => now },
    localStorage: { getItem(key) { if (blocked) throw Error('blocked'); return storage.get(key) || null; }, setItem(key, value) { if (blocked) throw Error('blocked'); storage.set(key, value); } },
    CustomEvent: class { constructor(type, options) { this.type = type; Object.assign(this, options); } },
    MutationObserver: class { constructor(fn) { observer = fn; } observe() {} disconnect() { observer = null; } },
    requestAnimationFrame(fn) { const id = ++serial; frames.set(id, fn); return id; },
    cancelAnimationFrame(id) { frames.delete(id); },
    setTimeout(fn, delay = 0) { const id = ++serial; timers.set(id, { fn, at: now + delay }); return id; },
    clearTimeout(id) { timers.delete(id); }
  };
  vm.runInNewContext(source, sandbox, { filename: 'themes-v17.js' });
  return {
    window, document, root, buttons, input, output, controls, labels, canvas, mainContext, buffers, media, frames, timers, storage, events,
    start() { document.readyState = 'interactive'; document.dispatchEvent({ type: 'DOMContentLoaded' }); },
    lang(lang) { root.lang = lang; observer?.(); },
    click(index) { document.dispatchEvent({ type: 'click', target: buttons[index] }); },
    scrub(value, type = 'input') { input.value = String(value); input.dispatchEvent({ type }); },
    step(milliseconds = 1000 / 60) {
      now += milliseconds;
      for (const [id, timer] of [...timers]) if (timer.at <= now) { timers.delete(id); timer.fn(); }
      const pending = [...frames]; frames.clear();
      for (const [, frame] of pending) frame(now);
    },
    visibility(value) { document.visibilityState = value; document.dispatchEvent({ type: 'visibilitychange' }); },
    motion(value) { media.matches = value; media.dispatchEvent({ type: 'change' }); }
  };
}

const f = fixture({ loading: true });
const math = f.window.GorillaThemeMath;
const plain = value => JSON.parse(JSON.stringify(value));
const near = (actual, expected, tolerance = 1e-9) => assert.ok(Math.abs(actual - expected) <= tolerance, `${actual} ≠ ${expected}`);
assert.equal(f.window.GorillaThemesV17, undefined, 'DOM waits for readiness');

// Independently evaluate the exact CGPoint expressions read from the App source.
const offsetSource = animated.match(/static func offsets\(at elapsed:[\s\S]*?return \[([\s\S]*?)\n        \]/)[1];
const nativeOffsets = [...offsetSource.matchAll(/CGPoint\(x: ([^\n]+),\s*y: ([^\n]+)\)/g)].map(match => new Function('elapsed', 'w', 'h', `return [${match[1]},${match[2]}]`.replace(/\bsin\(/g, 'Math.sin(').replace(/\bcos\(/g, 'Math.cos(')));
assert.equal(nativeOffsets.length, 3);
for (const [w, h] of [[390, 844], [1440, 900], [768, 1024]]) for (const t of [0, 0.5, 10, 123.45]) {
  const centers = math.orbCenters(t, w, h);
  nativeOffsets.forEach((fn, i) => {
    const [x, y] = fn(t, w, h);
    near(centers[i].x, w / 2 + x); near(centers[i].y, h / 2 + y);
  });
}
const nativePalettes = [...swift.matchAll(/case \.(deepNight|preDawn|sunrise|morning|afternoon|postSunset|sunset):\s*return TimePhaseColors\(([\s\S]*?)\n            \)/g)];
assert.equal(nativePalettes.length, 7);
nativePalettes.forEach(([_, phase, body], i) => {
  const nativeHex = [...body.matchAll(/Color\(hex: "([0-9A-F]+)"\)/g)].map(match => '#' + match[1]);
  assert.equal(math.palettes.time[i].phase, phase);
  assert.deepEqual(plain(math.palettes.time[i].background), nativeHex.slice(0, 3));
  assert.equal(math.palettes.time[i].sunColor, nativeHex[3]);
});
assert.deepEqual(plain(math.palettes.orb.colors), ['#BEBC3F', '#5CAEB7', '#0098FF']);
assert.deepEqual(plain(math.palettes.m3.colors), ['#EF363B', '#DDD11B', '#00172D']);
assert.deepEqual(plain(math.palettes.m3.opacities), [0.75, 0.7, 0.85]);
assert.deepEqual(plain(math.defaultSchedule.startHours), [18, 4.5, 5.85, 7.85, 15.5, 16.5, 17.5]);
for (const [hour, phase] of [[0, 'deepNight'], [4.5, 'preDawn'], [5.85, 'sunrise'], [7.85, 'morning'], [15.5, 'afternoon'], [16.5, 'postSunset'], [17.5, 'sunset'], [18, 'deepNight'], [24, 'deepNight']]) assert.equal(math.timeState(hour).phase, phase, String(hour));
assert.equal(math.hourInDay(5.85), 5.85, 'exact timeline boundaries preserved');
assert.equal(math.timeState(-1).hour, 23);
assert.equal(math.timeState(Infinity).hour, 0);
near(math.timeState(17.75).progress, 0.5);
near(math.timeState(9).midPoint, 0.5); near(math.timeState(12).midPoint, 0.9); near(math.timeState(16.5).midPoint, 0.5);
assert.equal(math.timeState(5.99).night, true); assert.equal(math.timeState(6).night, false);
assert.equal(math.timeState(18).night, false); assert.equal(math.timeState(18.01).night, true);
for (const [hour, x, y] of [[6, 0.1, 0.85], [9, 0.3, 0.325], [12, 0.5, 0.15], [15, 0.7, 0.325], [18, 0.9, 0.85]]) {
  const sun = math.sunPosition(hour, 6, 18); near(sun.x, x); near(sun.y, y); assert.ok(sun.visible);
}
assert.equal(math.sunPosition(5.9, 6, 18).visible, false);
assert.equal(math.sunPosition(18.1, 6, 18).visible, false);
assert.equal(math.timeState(24).sun.visible, false);
near(math.sunPosition(12, 6, 18).scale, 1); near(math.sunPosition(12, 6, 18).blur, 60);
const shifted = math.createSchedule(5, 6.5, 19);
near(math.timeState(12.75, shifted).sun.y, 0.15, 1e-8);

const start = performance.now();
f.start();
assert.equal(f.root.dataset.theme, 'orb');
assert.equal(f.root.dataset.night, 'true');
assert.equal(f.buttons.filter(b => b.attributes['aria-pressed'] === 'true').length, 2);

assert.equal(f.canvas.style.pointerEvents, 'none');
assert.equal(f.canvas.width, 1536); assert.equal(f.canvas.height, 1152, 'DPR capped to 1.5');
assert.ok(f.buffers[0].width <= 320 && f.buffers[0].height <= 320);
assert.ok(f.buffers[0].width * f.buffers[0].height <= 66000, 'bounded low-res backdrop');
f.step();
assert.equal(f.mainContext.draws, 1);
const paintCount = f.mainContext.draws, eventCount = f.events.length;
for (let i = 0; i < 120; i++) f.step();
assert.ok(f.mainContext.draws - paintCount <= 61, 'at most 30 ambient paints per second');
assert.ok(f.mainContext.draws - paintCount >= 55, 'frame cadence remains active without phase drift');
assert.equal(f.events.length, eventCount, 'animation frames never emit theme events');

f.click(5); // Second UI's Time button updates both locations.
assert.equal(f.root.dataset.theme, 'time');
assert.ok(f.buttons.filter(b => b.dataset.themeChoice === 'time').every(b => b.attributes['aria-pressed'] === 'true'));
near(f.window.GorillaThemesV17.getState().hour, 10 + 23 / 60 + 45 / 3600);
assert.equal(f.root.dataset.phase, 'morning'); assert.equal(f.root.dataset.night, 'false');
assert.equal(f.labels[0].textContent, '早晨');
// Continuous day loop has no manual slider or clock. Its boost decays and its
// integral is independent of 30/60/120Hz frame counts, including midnight wrap.
const hourBefore = f.window.GorillaThemesV17.getState().hour;
f.step();
for (let i = 0; i < 90; i++) f.step();
assert.ok(f.window.GorillaThemesV17.getState().hour > hourBefore + 0.2);
assert.equal(f.window.GorillaThemesV17.setHour, undefined);
near(math.cycleAdvance(0, 10), math.cycleAdvance(0, 4) + math.cycleAdvance(4, 6));
assert.ok(math.cycleAdvance(0, 1) > math.cycleAdvance(5, 1));
near(math.cycleAdvance(100, 160), 24);
for (const hz of [30, 60, 120]) {
 let total=0;for(let i=0;i<hz*10;i++)total+=math.cycleAdvance(i/hz,1/hz);
 near(total,math.cycleAdvance(0,10),1e-8);
}
for (let h=0;h<24;h+=0.25) {
 const a=math.timeState(h,math.defaultSchedule,true),b=math.timeState(h+0.001,math.defaultSchedule,true);
 const channels=color=>color.match(/[0-9A-F]{2}/g).map(x=>parseInt(x,16));
 a.background.forEach((color,i)=>channels(color).forEach((v,k)=>assert.ok(Math.abs(v-channels(b.background[i])[k])<=1,'continuous palette')));
}
// The GPU receives unrounded float colours, even when two encoded hex values
// are identical. This guards against the old visible palette stepping.
const fa=math.timeState(10,math.defaultSchedule,true),fb=math.timeState(10.0001,math.defaultSchedule,true);
assert.notEqual(fa.backgroundFloat[0][0],fb.backgroundFloat[0][0]);
const loopState=f.window.GorillaThemesV17.getState().hour;
f.visibility('hidden');f.step(60000);f.visibility('visible');f.step();
near(f.window.GorillaThemesV17.getState().hour,loopState);
f.motion(true);f.step(5000);near(f.window.GorillaThemesV17.getState().hour,loopState);
f.motion(false);f.step();

const beforeKnight = f.mainContext.draws, starCount = f.mainContext.fills;
f.click(2); assert.equal(f.root.dataset.theme, 'knight'); assert.equal(f.canvas.style.background, '#000000');
assert.equal(f.frames.size, 1, 'knight fades from the previous theme');
assert.equal(f.root.dataset.themeMotion, 'manual');
for (let i = 0; i < 90; i++) f.step();
assert.ok(f.mainContext.draws>beforeKnight, 'previous scene fades out');
assert.equal(f.frames.size,0,'steady knight stops drawing');
assert.equal(f.root.dataset.themeMotion,'steady');
const settledKnight=f.mainContext.draws;
for(let i=0;i<60;i++)f.step();
assert.equal(f.mainContext.draws,settledKnight);assert.equal(f.mainContext.fills,starCount,'no orbs or stars in knight');
assert.ok(f.mainContext.clears > 0);
f.click(7); f.step(); assert.equal(f.root.dataset.theme, 'm3'); assert.equal(f.storage.get('gorilla-theme-v17'), 'm3');
f.visibility('hidden'); assert.equal(f.frames.size, 0); assert.equal(f.timers.size, 0, 'hidden document pauses frames and timers');
const hiddenPaints = f.mainContext.draws;
f.step(10000); assert.equal(f.mainContext.draws, hiddenPaints);
f.visibility('visible'); f.step(); assert.equal(f.frames.size, 1);
f.motion(true); assert.equal(f.frames.size, 0); f.step(40);
const reducedPaints = f.mainContext.draws;
for (let i = 0; i < 60; i++) f.step();
assert.equal(f.mainContext.draws, reducedPaints, 'reduced motion draws a static field');
f.click(0); f.step(40); assert.equal(f.frames.size, 0, 'reduced motion still allows explicit changes');
f.window.GorillaThemesV17.destroy(); assert.equal(f.frames.size, 0); assert.equal(f.timers.size, 0);

const saved = fixture({ stored: 'time', reduced: true });
assert.equal(saved.root.dataset.phase, 'morning', 'saved Time starts at actual local time, with no night entrance');
assert.equal(saved.root.dataset.night, 'false'); saved.step(40);
assert.equal(saved.frames.size, 0); saved.window.GorillaThemesV17.destroy();
for (const options of [{ stored: 'invalid', reduced: true }, { stored: 'm3', blocked: true, reduced: true }, { canvasSupport: false }]) {
  const sample = fixture(options); assert.equal(sample.root.dataset.theme, 'orb');
  sample.click(7); assert.equal(sample.root.dataset.theme, 'm3'); sample.window.GorillaThemesV17.destroy();
}
console.log(`V17 themes passed: native formulas/palettes, schedule/sun boundaries, continuous cycle/boost/pause, two control sets, persistence, local startup, pure black, 30fps budget, visibility/reduced motion and no-canvas fallback. Harness: ${Math.round(performance.now() - start)}ms. No browser or screenshot used.`);
