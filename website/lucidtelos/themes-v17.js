/*
 * V17 ambient themes. Plain browser script; no framework, fetch or dependencies.
 * Source: AnimatedBackground.swift (LegacyOrbField + preset 0), TimePhase.swift
 * (M3ConceptPalette, TimePhaseSchedule, SunPosition), TimeBasedOrbView.swift,
 * and WeatherService.swift (unlocated fallback: dawn 04:30, rise 06:00, set 18:00).
 *
 * Fidelity: positions, seven palettes, phase holds, sun parabola, gradient stops
 * and star seeds follow the App. Orb colours are added in LINEAR sRGB, then
 * encoded once. A bounded, low-resolution buffer and cached radial blur profiles
 * replace SwiftUI's extended-linear/EDR Gaussian + dither pipeline. No weather,
 * geolocation, Display-P3/EDR output, or native noise shader is claimed here.
 * Parent owns canvas positioning, stacking, content surfaces and text contrast.
 * DOM: #ambient-canvas; button[data-theme-choice="orb|time|knight|m3"] (any count);
 * Daylight runs a continuous presentation cycle; there is no clock or slider.
 * Event: document gorilla:themechange {theme, hour, phase}; never emitted per frame.
 */
(() => {
  'use strict';

  const clamp = (n, lo = 0, hi = 1) => Math.min(hi, Math.max(lo, n));
  const finite = (n, fallback = 0) => Number.isFinite(Number(n)) ? Number(n) : fallback;
  const hourInDay = hour => { const remainder = finite(hour) % 24; return remainder < 0 ? remainder + 24 : remainder; };
  const mix = (a, b, p) => a + (b - a) * p;
  const fraction = n => n - Math.floor(n);
  const rgb = hex => [1, 3, 5].map(i => parseInt(hex.slice(i, i + 2), 16) / 255);
  const hex = channels => '#' + channels.map(c => Math.round(clamp(c) * 255).toString(16).padStart(2, '0')).join('').toUpperCase();
  const linear = c => c <= 0.04045 ? c / 12.92 : ((c + 0.055) / 1.055) ** 2.4;
  const linearRGB = color => rgb(color).map(linear);
  const phaseNames = ['deepNight', 'preDawn', 'sunrise', 'morning', 'afternoon', 'postSunset', 'sunset'];
  const holds = [0.85, 0.80, 0.60, 0.70, 0.65, 0.60, 0];
  const phaseRows = [
    ['#1A1E2E', '#1B2234', '#252D40', '#1A1E2E', -1],
    ['#474A4F', '#5B595B', '#927F6B', '#927F6B', 2],
    ['#706D68', '#827869', '#DCAC70', '#DCAC70', 2],
    ['#83A3C3', '#D7C4AF', '#EEDFAD', '#EEDFAD', 2],
    ['#87A3C7', '#E6A77B', '#E7D3CA', '#E6A77B', 1],
    ['#9D809A', '#F79D6C', '#F0D6CA', '#F79D6C', 1],
    ['#453948', '#5C4552', '#926361', '#926361', 2]
  ];
  const palettes = Object.freeze({
    orb: Object.freeze({ background: ['#000000', '#0A0A1A'], colors: ['#BEBC3F', '#5CAEB7', '#0098FF'], opacities: [0.3, 0.3, 0.3] }),
    m3: Object.freeze({ background: ['#0D0B0E', '#0D0B0E'], colors: ['#EF363B', '#DDD11B', '#00172D'], opacities: [0.75, 0.7, 0.85] }),
    time: Object.freeze(phaseRows.map((row, i) => Object.freeze({ phase: phaseNames[i], background: row.slice(0, 3), sunColor: row[3], sunIndex: row[4] })))
  });

  // Offsets are copied without frequency, amplitude or phase changes. Dimensions
  // are CSS points, equivalent to the Swift GeometryReader's logical points.
  function orbCenters(elapsed, width, height) {
    if (typeof width === 'object') ({ width, height } = width);
    const t = finite(elapsed), w = Math.max(0, finite(width)), h = Math.max(0, finite(height));
    return [
      [w * 0.05 + Math.sin(t * 0.449) * w * 0.45, h * 0.1 + Math.cos(t * 0.35) * h * 0.3, 450],
      [w * 0.05 + Math.sin(t * 0.393 + 2.1) * w * 0.35, h * 0.05 + Math.cos(t * 0.31 + 2.1) * h * 0.3, 500],
      [-w * 0.05 + Math.sin(t * 0.524 + 4.2) * w * 0.4, h * 0.02 + Math.cos(t * 0.42 + 4.2) * h * 0.32, 420]
    ].map(([offsetX, offsetY, diameter]) => ({ x: w / 2 + offsetX, y: h / 2 + offsetY, offsetX, offsetY, diameter }));
  }

  function createSchedule(civilDawn = 4.5, sunrise = 6, sunset = 18) {
    const valid = [civilDawn, sunrise, sunset].every(Number.isFinite) && civilDawn >= 0 && civilDawn < sunrise && sunrise >= 0.25 && sunset <= 24 && sunset - sunrise >= 4;
    const rise = valid ? sunrise : 6, set = valid ? sunset : 18, dawn = valid ? civilDawn : 5.5;
    const sunriseStart = rise - 0.15;
    const morning = sunriseStart + Math.min(2, (set - sunriseStart) * 0.25);
    const evening = set - 1.5;
    const afternoon = Math.max(morning + 0.25, Math.min(16.5, evening - 1));
    return Object.freeze({ startHours: Object.freeze([set, Math.min(dawn, sunriseStart - 0.1), sunriseStart, morning, afternoon, evening, set - 0.5]), sunriseHour: rise, sunsetHour: set });
  }
  const defaultSchedule = createSchedule();

  // Defaults match SunPosition.calculate itself. timeState passes the schedule's
  // actual/default 06:00–18:00 window, just as TimePhaseVisualState does.
  function sunPosition(hour, sunrise = 5, sunset = 19) {
    const h = finite(hour);
    if (!(sunset > sunrise) || h < sunrise || h > sunset) return { x: h < 12 ? 0.1 : 0.9, y: 1.2, visible: false, scale: 0.5, blur: 120 };
    const t = (h - sunrise) / (sunset - sunrise), noon = 1 - 4 * (t - 0.5) ** 2;
    return { x: 0.1 + 0.8 * t, y: 2.8 * (t - 0.5) ** 2 + 0.15, visible: true, scale: 0.6 + 0.4 * noon, blur: 60 + 20 * (1 - noon) };
  }

  function timeState(hour, schedule = defaultSchedule, continuous = false) {
    const h = hourInDay(hour);
    let index = 0, progress = 0;
    for (let i = 0; i < 7; i++) {
      const start = schedule.startHours[i], end = schedule.startHours[(i + 1) % 7] + (i === 0 ? 24 : 0);
      const time = i === 0 && h < start ? h + 24 : h;
      if (time >= start && time < end) {
        index = i;
        const position = (time - start) / (end - start);
        progress = continuous ? position * position * (3 - 2 * position) : clamp((position - holds[i]) / (1 - holds[i]));
        break;
      }
    }
    const from = phaseRows[index], to = phaseRows[(index + 1) % 7];
    const floats = from.slice(0, 4).map((c, i) => rgb(c).map((v, k) => mix(v, rgb(to[i])[k], progress)));
    const colors = floats.map(hex);
    const sunOpacity = (from[4] >= 0 ? 1 - progress : 0) + (to[4] >= 0 ? progress : 0);
    let midPoint = 0.5;
    if (h >= 9 && h < 11) midPoint = 0.5 + (h - 9) / 2 * 0.4;
    else if (h >= 11 && h < 14) midPoint = 0.9;
    else if (h >= 14 && h < 16.5) midPoint = 0.9 - (h - 14) / 2.5 * 0.4;
    let starIntensity = 0;
    if (index === 0) starIntensity = progress < 0.85 ? 1 : 1 - 0.6 * (progress - 0.85) / 0.15;
    else if (index === 1) starIntensity = 0.4 * (1 - progress);
    else if (index === 5 && progress >= 0.8) starIntensity = 0.2 * (progress - 0.8) / 0.2;
    else if (index === 6) starIntensity = 0.2 + 0.8 * progress;
    if (continuous) starIntensity = index === 0 ? mix(1, 0.4, progress) : index === 1 ? mix(0.4, 0, progress) : index === 5 ? 0.2 * progress : index === 6 ? mix(0.2, 1, progress) : 0;
    return {
      hour: h, phase: phaseNames[index], next: phaseNames[(index + 1) % 7], progress,
      backgroundFloat: floats.slice(0, 3), sunFloat: floats[3],
      background: colors.slice(0, 3), background1: colors[0], background2: colors[1], background3: colors[2],
      sunColor: colors[3], sunOpacity, sunIndex: progress < 0.5 ? from[4] : to[4],
      sun: sunPosition(h, schedule.sunriseHour, schedule.sunsetHour), midPoint, starIntensity,
      night: h < 6 || h > 18
    };
  }

  // Integral of a 3× entrance pace easing exponentially to a 160-second day.
  // Integrating (rather than multiplying by the latest rate) is frame-rate independent.
  function cycleAdvance(age, seconds) {
    const a = Math.max(0, finite(age)), dt = Math.max(0, finite(seconds));
    return 24 / 160 * (dt + 5 * (Math.exp(-a / 2.5) - Math.exp(-(a + dt) / 2.5)));
  }
  window.GorillaThemeMath = Object.freeze({ orbCenters, sunPosition, timeState, createSchedule, defaultSchedule, palettes, hourInDay, cycleAdvance });

  const labels = {
    en: ['Deep night', 'Pre-dawn', 'Sunrise', 'Morning', 'Afternoon', 'Dusk', 'Sunset'],
    'zh-hant': ['深夜', '黎明前', '日出', '早晨', '午後', '黃昏', '日落'],
    'zh-hans': ['深夜', '黎明前', '日出', '早晨', '午后', '黄昏', '日落'],
    ja: ['深夜', '夜明け前', '日の出', '朝', '午後', '夕暮れ', '日没'],
    ko: ['깊은 밤', '동트기 전', '일출', '아침', '오후', '황혼', '일몰'],
    fr: ['Nuit', 'Avant l’aube', 'Lever du soleil', 'Matin', 'Après-midi', 'Crépuscule', 'Coucher du soleil'],
    de: ['Tiefe Nacht', 'Vor der Dämmerung', 'Sonnenaufgang', 'Morgen', 'Nachmittag', 'Abenddämmerung', 'Sonnenuntergang'],
    es: ['Noche', 'Antes del alba', 'Amanecer', 'Mañana', 'Tarde', 'Crepúsculo', 'Puesta de sol'],
    pt: ['Noite', 'Antes do amanhecer', 'Nascer do sol', 'Manhã', 'Tarde', 'Crepúsculo', 'Pôr do sol'],
    it: ['Notte', 'Prima dell’alba', 'Alba', 'Mattina', 'Pomeriggio', 'Crepuscolo', 'Tramonto'],
    nl: ['Diepe nacht', 'Voor de dageraad', 'Zonsopkomst', 'Ochtend', 'Middag', 'Schemering', 'Zonsondergang'],
    pl: ['Głęboka noc', 'Przed świtem', 'Wschód słońca', 'Rano', 'Popołudnie', 'Zmierzch', 'Zachód słońca'],
    tr: ['Gece', 'Şafak öncesi', 'Gün doğumu', 'Sabah', 'Öğleden sonra', 'Alacakaranlık', 'Gün batımı'],
    ru: ['Глубокая ночь', 'Перед рассветом', 'Восход', 'Утро', 'День', 'Сумерки', 'Закат'],
    uk: ['Глибока ніч', 'Перед світанком', 'Схід сонця', 'Ранок', 'День', 'Сутінки', 'Захід сонця'],
    id: ['Larut malam', 'Menjelang fajar', 'Matahari terbit', 'Pagi', 'Sore', 'Senja', 'Matahari terbenam'],
    ms: ['Tengah malam', 'Sebelum fajar', 'Matahari terbit', 'Pagi', 'Petang', 'Senja', 'Matahari terbenam'],
    th: ['ดึก', 'ก่อนรุ่งสาง', 'พระอาทิตย์ขึ้น', 'เช้า', 'บ่าย', 'พลบค่ำ', 'พระอาทิตย์ตก'],
    vi: ['Đêm khuya', 'Trước bình minh', 'Bình minh', 'Buổi sáng', 'Buổi chiều', 'Chạng vạng', 'Hoàng hôn']
  };

  function bootstrap() {
    window.GorillaThemesV17?.destroy();
    const root = document.documentElement;
    root.dataset.themeReady = 'false';
    // Animate inherited colour tokens once on the root. Every heading, icon and
    // glass surface then receives the same continuous colour, without nested
    // transitions chasing each other or unlisted text snapping between states.
    if (window.CSS?.registerProperty) {
      const colors={'--ink':'#f4f5f4','--muted':'#b4c1c7','--bg':'#030611','--surface':'#1c242a75','--surface-strong':'#1c242acc','--edge':'#ffffff33','--accent':'#ffd700','--action':'#e6e979','--action-ink':'#171c13','--shadow':'#0000003d'};
      for (const [name,initialValue] of Object.entries(colors)) {
        try { window.CSS.registerProperty({name,syntax:'<color>',inherits:true,initialValue}); } catch (_) { /* A previous mount may already have registered it. */ }
      }
      root.dataset.colorInterpolation = 'tokens';
    }
    let canvas = document.getElementById('ambient-canvas');
    const media = window.matchMedia?.('(prefers-reduced-motion: reduce)');
    const gpu = canvas ? window.GorillaAmbientGPUV17?.create(canvas) : null;
    // A failed shader still owns the original WebGL context. A fresh canvas is
    // needed before the 2D compatibility renderer can acquire its own context.
    if (!gpu && canvas?.dataset.rendererError) {
      const fresh = canvas.cloneNode(false); canvas.replaceWith(fresh); canvas = fresh;
    }
    let context = null;
    try { if (!gpu) context = canvas?.getContext('2d', { alpha: true, desynchronized: true }); } catch (_) { /* Controls still work without canvas support. */ }
    const buffer = context ? document.createElement('canvas') : null;
    const bufferContext = buffer?.getContext('2d');
    const themes = new Set(['orb', 'time', 'knight', 'm3']);
    const storageKey = 'gorilla-theme-v17';
    let theme = 'orb';
    try { const stored = localStorage.getItem(storageKey); if (themes.has(stored)) theme = stored; } catch (_) { /* Private browsing / blocked storage. */ }
    const localHour = () => { const d = new Date(); return d.getHours() + d.getMinutes() / 60 + d.getSeconds() / 3600 + d.getMilliseconds() / 3600000; };
    let hour = localHour(), cycleAge = 0, state = timeState(hour, defaultSchedule, true);
    let width = 1, height = 1, image, base, pixels, fields = [], stars = [];
    let elapsed = 0, frameID = 0, paintTimer = 0, lastTick = null, lastPaint = -Infinity, destroyed = false;
    const fpsInterval = 1000 / (gpu ? 60 : 30);
    let lastPreparation = -Infinity, entrance = null, entranceAge = 0;
    const profiles = new Map();
    const encode = new Uint8ClampedArray(8193);
    for (let i = 0; i < encode.length; i++) {
      const c = i / (encode.length - 1);
      encode[i] = Math.round(255 * (c <= 0.0031308 ? c * 12.92 : 1.055 * c ** (1 / 2.4) - 0.055));
    }
    const visible = () => document.visibilityState !== 'hidden';
    const running = () => !destroyed && visible() && !media?.matches && (theme !== 'knight' || Boolean(entrance)) && Boolean(gpu || context && bufferContext);
    const erf = value => {
      const sign = value < 0 ? -1 : 1, x = Math.abs(value), t = 1 / (1 + 0.3275911 * x);
      return sign * (1 - (((((1.061405429 * t - 1.453152027) * t) + 1.421413741) * t - 0.284496736) * t + 0.254829592) * t * Math.exp(-x * x));
    };

    // One-dimensional radial lookup of a Gaussian-blurred disc, generated only
    // on theme/hour/size changes. Frames only sample these cached profiles.
    function profile(radius, blur) {
      radius = Math.max(2, Math.round(radius / 2) * 2);
      blur = Math.max(2, Math.round(blur / 2) * 2);
      const key = `${radius}/${blur}`;
      if (profiles.has(key)) return profiles.get(key);
      const support = radius + blur * 3.5, values = new Float32Array(513), steps = 64;
      const dx = radius * 2 / steps, norm = dx / (Math.sqrt(2 * Math.PI) * blur);
      const slices = Array.from({ length: steps }, (_, i) => {
        const x = -radius + (i + 0.5) * dx;
        return [x, erf(Math.sqrt(Math.max(0, radius * radius - x * x)) / (Math.SQRT2 * blur))];
      });
      for (let i = 0; i < values.length; i++) {
        const distance = Math.sqrt(i / 512) * support;
        let sum = 0;
        for (const [x, slice] of slices) sum += Math.exp(-((x - distance) ** 2) / (2 * blur * blur)) * slice;
        values[i] = clamp(sum * norm);
      }
      const result = { support, values };
      // Scrubbing must not retain one profile set for every possible hour.
      if (profiles.size >= 128) profiles.delete(profiles.keys().next().value);
      profiles.set(key, result);
      return result;
    }

    function field(color, opacity, radius, blur, additive = false, stretchX = 1, stretchY = 1) {
      return { color: linearRGB(color), opacity, radial: profile(radius, blur), additive, stretchX, stretchY, x: 0, y: 0 };
    }

    function prepare() {
      if (!context || !bufferContext || theme === 'knight') return;
      const size = buffer.width * buffer.height;
      if (!base || base.length !== size * 3) {
        base = new Float32Array(size * 3);
        pixels = new Float32Array(size * 3);
        image = bufferContext.createImageData(buffer.width, buffer.height);
      }
      lastPreparation = performance.now();
      const backgrounds = theme === 'time' ? state.background : palettes[theme].background;
      const stops = backgrounds.map(linearRGB), mid = theme === 'time' ? state.midPoint : 1;
      for (let y = 0; y < buffer.height; y++) {
        const p = buffer.height > 1 ? y / (buffer.height - 1) : 0;
        const a = stops.length === 2 || p <= mid ? 0 : 1, b = a + 1;
        const amount = stops.length === 2 ? p : a === 0 ? p / mid : (p - mid) / (1 - mid);
        for (let x = 0; x < buffer.width; x++) {
          const offset = (y * buffer.width + x) * 3;
          for (let c = 0; c < 3; c++) base[offset + c] = mix(stops[a][c], stops[b][c], amount);
        }
      }
      fields = [];
      if (theme !== 'time') {
        const palette = palettes[theme];
        fields = palette.colors.map((color, i) => field(color, Math.min(1, palette.opacities[i] * 1.6), [225, 250, 210][i], 100, true));
      } else {
        // The two broad background fields retain the App's relative frame and
        // sinusoidal offsets; the radial convolution is an ellipse approximation.
        const radius = Math.min(width * 1.2, height * 0.6) / 2;
        fields = [field(state.background1, 0.6, radius, 120, false, width * 0.6 / radius, height * 0.3 / radius), field(state.background3, 0.6, radius, 120, false, width * 0.6 / radius, height * 0.3 / radius)];
        if (state.sun.visible && state.sunOpacity > 0) {
          fields.push(field(state.sunColor, 0.4 * state.sunOpacity, 150 * state.sun.scale, state.sun.blur * 1.5));
          fields.push(field(state.sunColor, 0.7 * state.sunOpacity, 90 * state.sun.scale, state.sun.blur));
          fields.push(field(state.sunColor, 0.81 * state.sunOpacity, 30 * state.sun.scale, state.sun.blur * 0.4));
        }
      }
    }

    function resize() {
      if (!canvas || !(gpu || context && bufferContext)) return;
      const rect = canvas.getBoundingClientRect();
      width = Math.max(1, rect.width || window.innerWidth || 1);
      height = Math.max(1, rect.height || window.innerHeight || 1);
      const dpr = Math.min(1.5, Math.max(1, finite(window.devicePixelRatio, 1)));
      if (gpu) { gpu.resize(width, height, dpr); requestPaint(); return; }
      canvas.width = Math.ceil(width * dpr);
      canvas.height = Math.ceil(height * dpr);
      const scale = Math.min(1, 320 / Math.max(width, height), Math.sqrt(65536 / (width * height)));
      buffer.width = Math.max(1, Math.round(width * scale));
      buffer.height = Math.max(1, Math.round(height * scale));
      context.imageSmoothingEnabled = true;
      context.imageSmoothingQuality = 'high';
      prepare();
      requestPaint();
    }

    function composite(f) {
      const { support, values } = f.radial;
      const rx = support * f.stretchX, ry = support * f.stretchY;
      const minX = Math.max(0, Math.floor((f.x - rx) / width * buffer.width));
      const maxX = Math.min(buffer.width - 1, Math.ceil((f.x + rx) / width * buffer.width));
      const minY = Math.max(0, Math.floor((f.y - ry) / height * buffer.height));
      const maxY = Math.min(buffer.height - 1, Math.ceil((f.y + ry) / height * buffer.height));
      for (let y = minY; y <= maxY; y++) {
        const dy = ((y + 0.5) / buffer.height * height - f.y) / ry;
        for (let x = minX; x <= maxX; x++) {
          const dx = ((x + 0.5) / buffer.width * width - f.x) / rx, distance = dx * dx + dy * dy;
          if (distance >= 1) continue;
          const sample = distance * 512, i = Math.floor(sample);
          const alpha = mix(values[i], values[Math.min(512, i + 1)], sample - i) * f.opacity;
          const offset = (y * buffer.width + x) * 3;
          for (let c = 0; c < 3; c++) pixels[offset + c] = pixels[offset + c] * (f.additive ? 1 : 1 - alpha) + f.color[c] * alpha;
        }
      }
    }

    stars = Array.from({ length: 90 }, (_, i) => {
      const seed = i * 0.6180339887498949;
      const y = fraction(Math.sin(seed * 311.7) * 43758.5453123) * 0.6667;
      const fade = y <= 1 / 3 ? 1 : Math.max(0, 1 - (y - 1 / 3) / (1 / 3));
      return { seed, x: fraction(Math.sin(seed * 127.1) * 43758.5453123), y, radius: (0.6 + fraction(Math.sin(seed * 74.7) * 12345.6789) * 1.8) * Math.sqrt(Math.max(0.0001, fade)), frequency: 0.45 + fraction(Math.sin(seed * 213.3) * 98765.4321) * 1.15, fade };
    });

    function paint(now = performance.now()) {
      if (!(gpu || context && bufferContext) || !visible() || destroyed) return;
      lastPaint = now;
      const transition = entrance ? clamp(entranceAge / 1.1) : 1;
      const progress = transition * transition * (3 - 2 * transition);
      if (gpu) {
        gpu.render({theme,state,palettes,centers:orbCenters(elapsed,width,height),elapsed,progress});
        if (transition === 1) { entrance = null; root.dataset.themeMotion = 'steady'; }
        window.GorillaGlassV17?.renderFrom(canvas);
        return;
      }
      if (theme === 'knight' && entrance) {
        context.fillStyle = '#000000'; context.fillRect(0,0,canvas.width,canvas.height);
        context.globalAlpha = 1-progress; context.drawImage(entrance,0,0,canvas.width,canvas.height); context.globalAlpha=1;
        if (transition === 1) { entrance=null; root.dataset.themeMotion='steady'; }
        window.GorillaGlassV17?.renderFrom(canvas,true); return;
      }
      context.clearRect(0, 0, canvas.width, canvas.height);
      if (theme === 'knight' || !base) { window.GorillaGlassV17?.renderFrom(canvas, true); return; }
      pixels.set(base);
      if (theme !== 'time') {
        orbCenters(elapsed, width, height).forEach((center, i) => Object.assign(fields[i], center));
        fields.forEach(composite);
      } else {
        fields[0].x = width / 2 + Math.sin(elapsed * 0.3) * width * 0.2;
        fields[0].y = height / 2 - height * 0.15 + Math.cos(elapsed * 0.25) * height * 0.1;
        fields[1].x = width / 2 + Math.sin(elapsed * 0.35 + 2) * width * 0.2;
        fields[1].y = height / 2 + height * 0.15 + Math.cos(elapsed * 0.28 + 1) * height * 0.1;
        const x = width / 2 + (state.sun.x - 0.5) * width * 1.2;
        const y = height / 2 + (state.sun.y - 0.5) * height * 1.2;
        fields.slice(2).forEach((f, i) => {
          f.x = x + (i === 1 ? Math.sin(elapsed * 0.8) * 8 : i === 2 ? Math.sin(elapsed) * 12 : 0);
          f.y = y + (i === 1 ? Math.cos(elapsed * 0.6) * 6 : i === 2 ? Math.cos(elapsed * 0.8) * 10 : 0);
        });
        fields.forEach(composite);
      }
      for (let i = 0, j = 0; i < pixels.length; i += 3, j += 4) {
        for (let c = 0; c < 3; c++) image.data[j + c] = encode[Math.round(clamp(pixels[i + c]) * 8192)];
        image.data[j + 3] = 255;
      }
      bufferContext.putImageData(image, 0, 0);
      // Leave night stars visible: add their tiny, native-size points after the
      // blurred field (a compositing approximation, documented above).
      context.drawImage(buffer, 0, 0, canvas.width, canvas.height);
      if (theme === 'time' && state.starIntensity > 0.01) {
        for (const star of stars) {
          const phase = fraction(elapsed * star.frequency + star.seed);
          const breath = 0.45 + 0.55 * (0.5 - 0.5 * Math.cos(phase * Math.PI * 2));
          context.globalAlpha = clamp(breath * (0.82 + 0.18 * Math.sin(elapsed * 5 + star.seed * 30))) * state.starIntensity * star.fade * 0.55;
          context.fillStyle = '#FFFFFF';
          context.beginPath();
          context.ellipse(star.x * canvas.width, star.y * canvas.height, star.radius * canvas.width / width, star.radius * canvas.height / height, 0, 0, Math.PI * 2);
          context.fill();
        }
        context.globalAlpha = 1;
      }
      if (entrance) {
        const p = transition;
        context.globalAlpha = 1 - p * p * (3 - 2 * p);
        context.drawImage(entrance, 0, 0, canvas.width, canvas.height);
        context.globalAlpha = 1;
        if (p === 1) { entrance = null; root.dataset.themeMotion='steady'; }
      }
      window.GorillaGlassV17?.renderFrom(entrance ? canvas : buffer);
    }

    function tick(now) {
      frameID = 0;
      if (!running()) return;
      const seconds = lastTick === null ? 0 : Math.min(0.25, Math.max(0, now - lastTick) / 1000);
      elapsed += seconds;
      if (entrance) entranceAge += seconds;
      lastTick = now;
      if (theme === 'time') {
        hour = hourInDay(hour + cycleAdvance(cycleAge, seconds));
        cycleAge += seconds;
        state = timeState(hour, defaultSchedule, true);
        // The compatibility renderer caches profiles; WebGL receives float
        // colour and geometry every frame, without quantised palette updates.
        if (!gpu && now - lastPreparation >= 100) prepare();
        if (root.dataset.phase !== state.phase || root.dataset.night !== String(state.night)) {
          syncControls(); announce();
        }
      }
      const paintAge = now - lastPaint;
      if (paintAge >= fpsInterval - 1) {
        const drift = Number.isFinite(paintAge) && paintAge >= fpsInterval ? paintAge % fpsInterval : 0;
        paint(now); lastPaint = now - drift;
      }
      if (running()) frameID = requestAnimationFrame(tick);
    }
    function stopFrames() {
      cancelAnimationFrame(frameID); frameID = 0; lastTick = null;
      clearTimeout(paintTimer); paintTimer = 0;
    }
    function requestPaint() {
      if (!visible() || destroyed) return;
      if (running()) { if (!frameID) frameID = requestAnimationFrame(tick); return; }
      if (!paintTimer) paintTimer = setTimeout(() => { paintTimer = 0; paint(); }, Math.max(0, fpsInterval - (performance.now() - lastPaint)));
    }

    function syncLabels() {
      let lang = (root.lang || 'en').toLowerCase();
      if (/^(yue|zh-hk|zh-mo)/.test(lang)) lang = 'zh-hant';
      else if (/^zh-(tw|hant)/.test(lang)) lang = 'zh-hant';
      else if (/^zh/.test(lang)) lang = 'zh-hans';
      else lang = lang.split('-')[0];
      document.querySelectorAll('[data-phase-label]').forEach(node => {
        node.dataset.phase = state.phase;
        node.textContent = (labels[lang] || labels.en)[phaseNames.indexOf(state.phase)];
      });
    }
    function syncControls() {
      root.dataset.theme = theme;
      root.dataset.night = String(theme !== 'time' || state.night);
      root.dataset.phase = state.phase;
      document.querySelectorAll('button[data-theme-choice]').forEach(button => button.setAttribute('aria-pressed', String(button.dataset.themeChoice === theme)));
      if (canvas) canvas.style.background = theme === 'knight' ? '#000000' : 'transparent';
      syncLabels();
    }
    function announce() {
      document.dispatchEvent(new CustomEvent('gorilla:themechange', { bubbles: true, detail: { theme, hour, phase: theme === 'time' ? state.phase : null } }));
    }
    function update(notify = true) {
      state = timeState(hour, defaultSchedule, true);
      syncControls();
      prepare();
      stopFrames();
      // Pure black takes effect immediately, even if a previous paint was recent.
      if (theme === 'knight' && context && !entrance) context.clearRect(0, 0, canvas.width, canvas.height);
      else requestPaint();
      if (notify) announce();
    }
    function selectTheme(next) {
      if (!themes.has(next) || destroyed || next === theme) return;
      entrance = null;
      root.dataset.themeMotion = 'manual';
      if (gpu && !media?.matches && gpu.capture()) { entrance = {gpu:true}; entranceAge=0; }
      else if (context && !media?.matches) {
        entrance = document.createElement('canvas');
        entrance.width = canvas.width; entrance.height = canvas.height;
        const snapshot = entrance.getContext('2d');
        snapshot.fillStyle = theme === 'knight' ? '#000000' : '#030611';
        snapshot.fillRect(0, 0, canvas.width, canvas.height);
        snapshot.drawImage(canvas, 0, 0);
        entranceAge = 0;
      }
      theme = next;
      if (theme === 'time') cycleAge = 0;
      try { localStorage.setItem(storageKey, theme); } catch (_) { /* Functional without persistence. */ }
      update();
    }
    const onClick = event => {
      const button = event.target.closest?.('button[data-theme-choice]');
      if (button && !button.disabled) selectTheme(button.dataset.themeChoice);
    };
    const onVisibility = () => {
      stopFrames();
      // Resume the same point; hidden-tab elapsed time never jumps the cycle.
      if (visible()) update(false);
    };
    const onMotion = () => { entrance = null; stopFrames(); requestPaint(); };
    document.addEventListener('click', onClick);
    document.addEventListener('visibilitychange', onVisibility);
    window.addEventListener('resize', resize, { passive: true });
    if (media?.addEventListener) media.addEventListener('change', onMotion);
    else media?.addListener?.(onMotion);
    const languageObserver = typeof MutationObserver === 'function' ? new MutationObserver(syncLabels) : null;
    languageObserver?.observe(root, { attributes: true, attributeFilter: ['lang'] });
    if (canvas) { canvas.style.pointerEvents = 'none'; canvas.setAttribute('aria-hidden', 'true'); canvas.tabIndex = -1; }
    window.GorillaThemesV17 = Object.freeze({
      selectTheme,
      getState: () => ({ theme, hour, phase: state.phase, night: root.dataset.night === 'true' }),
      destroy() {
        destroyed = true; stopFrames();
        document.removeEventListener('click', onClick);
        document.removeEventListener('visibilitychange', onVisibility);
        window.removeEventListener('resize', resize);
        if (media?.removeEventListener) media.removeEventListener('change', onMotion);
        else media?.removeListener?.(onMotion);
        languageObserver?.disconnect(); profiles.clear(); gpu?.destroy();
      }
    });
    // State is sampled before the first draw; no deep-night startup flash when
    // the saved theme is Time and local time is morning/afternoon.
    syncControls(); resize(); update();
    root.getBoundingClientRect?.(); // Resolve the saved palette before enabling transitions.
    root.dataset.themeReady = 'true';
  }

  if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', bootstrap, { once: true });
  else bootstrap();
})();
