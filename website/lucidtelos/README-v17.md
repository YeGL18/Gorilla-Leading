# V17 — App-derived glass, light and four visual themes

Complete local preview: [preview/gorilla-v17.html](preview/gorilla-v17.html?lang=yue). Version comparison: [preview/gorilla-versions-v17.html](preview/gorilla-versions-v17.html).

V17 is based on the friend’s website observed at https://gorilla.lucidtelos.com/ on 2026-11-06, rather than replacing the retained V16 with an unrelated layout. It keeps the immersive colour field, compact glass navigation and mobile floating dock, then brings the presentation closer to the native App. V16 remains retained separately. V17 is prepared for publication to the existing `gorilla-leading` Worker only; the LucidTelos studio and Pocket Printworks deployment are separate.

## Changes

- Four selectable looks: Orb, Daylight / 時程, Black Knight and M3 Concept. The selector is in the opening introduction. Black Knight is pure `#000000`, with no coloured ambient glow or stars.
- Orb uses the App’s preset-zero colours, sine trajectories and additive light mixing. M3 uses `#EF363B`, `#DDD11B` and `#00172D` over `#0D0B0E`. Its primary button retains the red but uses dark text for 4.7:1 contrast.
- Daylight uses all seven App palettes and its parabolic sun path. It starts at the browser’s current local time and continuously loops through a 160-second day, briefly accelerating on entry and easing to its steady pace. There is no clock or preview slider. The presentation uses smooth phase interpolation instead of compressing the App’s long holds into abrupt colour changes. Website-only previews use default sun times, not claimed live airport/weather/location data. Text and glass surfaces adjust for daytime readability using 4.5-second inherited colour transitions. Entering Daylight crossfades the background too, while a saved theme is resolved before enabling colour transitions.
- The live page repeated screenshots eleven times. V17 uses three genuine screenshots once each, within one keyboard-accessible parking/driving/replay showcase. It does not recolour screenshots to pretend the App was captured in every theme. The frame is a thin 2–3px presentation edge, with screen corners proportional to image width (13.8% of the width plus the thin outer edge), full image proportions and no invented hardware notch.
- The rest of the features are explained with the existing icon system and progressive disclosure, instead of more screenshot piles. Parking, meters, cameras, prediction, airport, community, telemetry, appearance, Live Activities and data tools remain represented.
- Twenty languages are preserved. Existing local website translations are reused; additional theme/phase names come from the App’s local catalogs, with reviewed Daylight names. No external translation service is called.
- The closing Gorilla word has independent, gently looping letter transforms. Motion pauses offscreen, in hidden tabs and with reduced motion.
- Existing twenty-language support articles and their URLs are preserved from the public site, with the requested contact corrected.
- Correct support contact: `lucidtelos.gorilla@gmail.com`.

## Verification

`tooling/check-themes-v17.mjs` checks source formulas and palettes, sun boundaries, pure black, persistence, first-frame state, duplicate controls, 30fps scheduling, visibility pause, reduced motion and fallback operation. The browser checks cover all twenty language selections at 320px and 390px, keyboard showcase navigation, single-panel display, image loading and the frame sizes at 320/390/768/1024/1440px. A Dutch long-word overflow and a narrow-screen decorative overflow were fixed during review.

The current renderer uses bounded WebGL2 output with continuous floating-point palette and geometry updates. A low-resolution Canvas 2D renderer with cached profiles remains as a compatibility fallback. Native SwiftUI EDR/Display-P3 output and its dither shader are not reproduced bit for bit. Animations pause while the page is hidden and respect reduced motion.

Sixty-one retained V16/source/deployment files are fingerprinted in `tooling/v17-baseline-preservation.json`. The existing V16, original build roots, native App and Pocket Printworks are unchanged. V17 targets the existing Gorilla custom domain without changing DNS, Tunnel or backend settings.

## Rebuild

From this directory:

```sh
node build-v17.mjs
GORILLA_BASE=/apps/gorilla-leading GORILLA_ORIGIN=https://www.lucidtelos.com GORILLA_OUT=review-v17-compat-dist node build-v17.mjs
python3 tooling/make-review-v17.py
node tooling/check-v17.mjs
node tooling/check-themes-v17.mjs
```

The build emits `review-v17-dist/` and the optional compatibility target. The packager emits self-contained product/help/privacy/terms review files. Existing support articles are retained, not represented as a fresh legal audit. Review files are not Cloudflare production roots.

## Published release · 6 November 2026

Published to https://gorilla.lucidtelos.com/ on the existing `gorilla-leading` Worker.
Initial V17 version: `ee7468e8-9ec6-453e-8073-24017ffd64bd` (retained).
Before V17: `69c7e1df-33e5-4893-81f1-3af7e0f85b22` (retained for rollback).
`tooling/v17-release.json` records the release asset checksums. All 80 product/support language routes remain available, and the 60 original support article bodies are preserved with the contact email and internal navigation updated. No other Worker, DNS record, Tunnel, native App or Pocket Printworks assets were deployed.

To publish a future V17 rebuild without changing retained build roots:

```sh
node /private/tmp/gorilla-cf-tools/node_modules/wrangler/bin/wrangler.js versions upload --config wrangler-gorilla.jsonc --assets ./review-v17-dist --keep-vars --tag v17
```

Review the returned version, then activate that specific version with `wrangler versions deploy VERSION_ID@100% --config wrangler-gorilla.jsonc`. The same command with the prior version ID restores the previous site.

## V17 refinement · 6 November 2026

- Replaced all four colour-disc swatches with coherent SVG theme symbols. M3 uses three slanted bands in its actual palette.
- The hero now illustrates **Driving** with a random initial timer on each load, then continues counting. Its city-drive profile includes acceleration, varied cruising, braking and complete stops. Values are sampled on animation frames and smoothed with the native NumberRoller’s 0.14-second, frame-rate-independent time constant; integer glyphs transition in 110ms. No real user or vehicle data is used.
- Showcase switching is 150ms; its selected state is independent of atmospheric transitions.
- Restored the twelve V16 hand-drawn feature diagrams, without modifying V16 source.
- Daylight now runs at 1.5× the previous rate: a steady day is 160 seconds. Supported browsers animate registered colour properties once on the root, so all headings, icons and materials inherit the same continuous colour. The existing CSS fallback remains for older engines.
- Each closing letter has a small independent negative spacing offset, in addition to gentle floating/rotation.
- Screenshot corners scale with the screen width; modern engines also get a continuous superellipse corner, approximating iPhone 16 Pro screen proportions. Screenshots are not altered or cropped into invented hardware.
- Glass uses an audited, locally bundled MIT WebGL2 core from **tomagranate/liquid-glass**. One shared viewport renderer refracts the App-derived background beneath visible surfaces. CSS supplies mild backdrop blur, translucent tint and directional specular rims. Foreground text is never filtered. Without WebGL2, the readable CSS material remains. This is a web approximation, not the native UIKit/SwiftUI material.

The upstream source and licence are under `vendor/liquid-glass/`; the distributed notice is `assets/licenses/liquid-glass-MIT.txt`. The only shader changes add per-surface rotation and use defined, ascending smoothstep edges. The bundle has no runtime network imports or React requirement. Rebundle with an installed esbuild:

```js
await esbuild.build({entryPoints:['glass-v17-entry.js'],outfile:'glass-v17.js',bundle:true,format:'iife',target:['safari16.4','chrome110']});
```

`tooling/check-driving-v17.mjs` checks physically bounded speeds/acceleration, stop intervals and 30/60/120Hz compensation. The city-drive profile’s measured maximum acceleration/deceleration is approximately 2.0 m/s². Browser review includes real Safari rendering and theme switching, mobile screenshot proportions, the twelve diagrams, instant tab state and animated foreground colour consistency.

Current V17 refinement: `96770469-cad6-4957-9484-7f1ec0966b10` at 100%, verified on the public domain. Its prior version is `ee7468e8-9ec6-453e-8073-24017ffd64bd`. Release hashes and checks are in `tooling/v17-refined-release.json`.


## V17 motion and layout polish · 6 November 2026

- The Daylight backdrop now draws continuous float colours and sun geometry on the GPU, with a 60fps target and frame-drift correction. No 10Hz profile/palette updates in the GPU path. The default day remains 160 seconds. Animated transitions between every theme, including Black Knight, crossfade from the currently visible frame for 1.1 seconds. Steady Knight stops rendering.
- Refraction no longer appears in a separate visible viewport overlay. A shared offscreen WebGL renderer samples the owned ambient canvas; each visible card receives a local, rim-only canvas. Its border and contents therefore scroll as one DOM layer. The upstream MIT core now additionally outputs only its refractive rim. CSS continues to provide mild backdrop blur and readable tint. No text is rasterized or blurred.
- The three showcase panels contain a title, one summary sentence and one genuine App screenshot each. Repeated paragraphs and feature lists have been removed. Translated labels wrap inside narrow layouts.
- Twelve retained V16 vectors have small, distinct CSS animations. Offscreen, hidden-tab and reduced-motion rules pause decorative animation. Disclosure, button and card entrance feedback remains brief.
- The city-drive illustration now uses a seeded 120Hz controller with finite jerk, varying throttle, gear-change/coasting interruptions, changing traffic targets and full stops. Each load has a different drive and initial elapsed time. Number compensation remains frame-rate independent; this is illustrative data, not telemetry.
- Desktop Orb fields cover the whole viewport with larger radii and a faint colour wash. Card corner radii are more generous; screenshot screen proportions remain unchanged.
- The language chooser is a separately blurred top-layer popover with entry and exit animation. Closing disables its hit targets immediately, preventing a fading choice from intercepting the next click. All 20 locales remain available.
- Footer letters have tighter independent spacing. The data-management section uses an enlarged backup illustration and larger record/restore/privacy symbols.
- Runtime CSS/JS URLs carry a source-derived revision, preventing old cached scripts from being mixed with new HTML. Offline review packaging strips those queries while embedding the exact assets.

Checks: `check-v17.mjs` verifies 61 retained files, 20 locales, both output targets, all local assets and complete offline review files. `check-themes-v17.mjs` covers native source math, continuous float palettes, fade-to-black settling, cadence, hidden/reduced motion and compatibility operation. `check-driving-v17.mjs` covers five seeds, changing acceleration, traffic stops, physical bounds and 30/60/120Hz compensation. Browser review covers the GPU renderer, 320/390px mobile layouts (including German long labels), 12 distinct animation names, all three loaded screenshots, the language chooser and desktop Orb coverage.


Published motion-polish release: `254eac41-8662-4f98-acf8-92fff6328e57` at 100%, replacing `96770469-cad6-4957-9484-7f1ec0966b10`. Seventeen public routes/assets matched the released files; the existing Cloudflare analytics script and its newline were excluded from HTML comparison. The live browser reported the WebGL2 renderer at 60fps with no console errors. This is an observation on the review browser, not a guarantee for every device. Release hashes and evidence are in `tooling/v17-motion-release.json`; the live proof is `preview/v17-motion-live-hero.png`.
