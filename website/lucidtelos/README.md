# Gorilla Leading → LucidTelos

Live destination: `https://gorilla.lucidtelos.com/`. The original `https://www.lucidtelos.com/apps/gorilla-leading/` product and support paths remain available.

Published 2026-11-04 after reviewing the complete v7 page, retaining the latest layout and simplified illustrations:

| Worker | Production version | Destination |
| --- | --- | --- |
| `gorilla-leading` | `7ba29e98-4d04-49bd-a7f9-10ea16142f9c` | `gorilla.lucidtelos.com` |
| `lucidtelos` | `26ea5c65-114e-4c05-a505-8310dc5f2a0a` at 100% | Studio homepage and original product/support paths |

Studio rollback version: `4cb7ad18-c4ab-4ec9-a2e0-13ba0a2fa022`. The Pocket Printworks homepage article and original studio assets were compared byte for byte and preserved. The separate Pocket Printworks Worker was not modified.

## V14 compact detail panels, motion and 20 languages — not published

Current complete review: `preview/gorilla-v14.html?lang=yue`. Latest focused update: v17 tightens the wordmark from +0.01em to −0.02em. This reduces the previous width by 5.6% while retaining clear gaps and the same letter size. The SVG, mask and gradient widths are regenerated together; current metrics are in `preview/wordmark-spacing-current.json`. The v15 word sheen uses one SVG word mask and one moving gradient instead of a duplicated HTML text layer. The gradient has feathered transparent ends, a lower peak brightness and 650ms fades at both ends of each five-second pass. It inherits the original website font and keeps the existing cadence. Vector render checks are in `preview/sheen-v15/`; the complete page remains at the same review link. The v8–v13 aliases also contain the current implementation. The product background remains pure black, with colourful frosted overview cards and a neutral charcoal navigation bar. TestFlight actions use the requested turquoise.

- The parking overview car is a narrower top-down silhouette, moved up 14 SVG units so its rear clears the bay line.
- The approved BMW scene now sits beside the parking copy in the right column. All three tabs share the same compact layout; driving and replay have their own explanatory SVGs. Mobile places each visual below its copy without cropping the approved image.
- Entering the driving tab illustrates 0 → 64 → 0 km/h over 3.6 seconds. Replay draws the actual SVG route while moving its position marker and timeline. Both use acceleration/deceleration easing, stop on exit and respect reduced motion.
- The closing Gorilla word has an in-glyph light sweep matching the iOS title’s five-second sweep and seven pause durations. It pauses outside the viewport and while the document is hidden.
- The language menu matches the live studio’s 20 names and order, verified on 2026-11-05. All 130 product-copy entries have local translations, including feature details, FAQ and alt text. Choice is remembered with the studio’s `lt-lang` key. Support/legal articles remain in Traditional Chinese and are explicitly marked with their content language; their menu links open the selected-language product page.

Source additions: `detail-art-v13.mjs`, `scenes-v13.css`, `scene-motion-v14.js`, `polish-v14.css`, `language-v14.js`, `languages-v14.mjs`, and `locales-v14/`. `build-v8.mjs` includes these only in the opt-in review design. The default build, publication roots, Wrangler files, native App and Pocket Printworks are preserved.

`tooling/check-polish-v14.mjs` checks all 20 language switches and uses the actual local GSAP engine and SVG geometry for animation endpoints, interruption resets, reduced motion and word-sheen visibility gating. Results: `preview/polish-v14-integration-qa.json` and `preview/scenes-v14-qa.json`. No new browser render, responsive capture or screenshot download was performed after the user asked to stop that workflow. The preceding successful desktop parking capture is `preview/parking-compact-desktop-v13.png`.

Historical reviews are retained in `preview/archive/`. The previously unclear parking-shape issue is now resolved as the car silhouette correction above.

### Illustrated overview introduced in V10

The overview now has 12 different, flat SVG feature diagrams, rather than the repeated small-icon/paragraph layout. Each card contains a short title and one supporting line; the overview copy is 48% shorter. Parking and replay use larger compositions, and the remaining cards use camera, route, meter, gauge, airport, chat, Live Activity, steering-wheel, day/night and restore imagery. Most card surfaces share neutral dark tones; functional accents stay inside the diagrams.

Open `preview/gorilla-v10.html` for the full current page. The v8/v9 aliases are updated too. Diagram content can be reviewed at `preview/overview-v10/diagrams.png`; this is an asset contact sheet, not a browser screenshot. The five requested design resources and their concrete uses are recorded in `tooling/overview-design-v10.md`. New source is `overview-art-v10.mjs` and `overview-v10.css`, integrated through `features-v9.mjs` and `build-v8.mjs`. Hover uses a restrained React Bits-inspired local light; GSAP runs one brief entry stagger. Reduced motion and keyboard actions are preserved.

Both build targets and their asset/anchor/canonical checks pass. Native browser inspection was interrupted by another page taking control, so no v10 responsive screenshot pass is claimed. See `preview/overview-v10-qa.json`. The previously approved parking image and all production outputs remain unchanged.

### V9 parking image and detail section

The mechanical Gorilla sculpture and the rejected UI exhibits have been removed from the review product page and studio entry. The hero now leads directly into a responsive, rounded feature overview covering parking, speed/red-light camera alerts, destination prediction, meters, live driving information, replay, airport drop-off guidance, parking community, Live Activities, game telemetry, appearance and data tools. Detailed introductions follow the overview. The inventory and its App-source evidence are in `features-v9.mjs`.

Open `preview/gorilla-v9.html` for the complete self-contained product review, or `preview/lucidtelos-v9.html` for the studio review. The v8-named HTML aliases also contain this revision. Prior v8 screenshots are historical and do not depict v9. The deployed v7 roots remain unchanged.

The user approved the generated photographic parking scene `preview/styles-v9/B-r5.png`, including its revised footer. It is now applied once in the parking-memory detail panel, in the right column beside the explanatory text (updated in v13). The overview keeps its compact feature cards. The whole image retains its 3:2 ratio on every screen; an accessible caption repeats the fictional entry time, area, floor and bay so these remain readable on mobile. Optimized 960px and 1536px WebP assets are in `assets/parking-memory-scene-v9-*.webp` and are included in both review build targets.

`preview/styles-v9/index.html` retains the approved sample; earlier alternatives are archived alongside it. Exact prompts, model-reference sources, revisions and approval status are recorded in `preview/styles-v9/manifest.json` and `B-r5-prompt.json`. No other feature images were generated during this integration, and no deployment roots were changed.

`preview/parking-applied-review-v9.png` compares actual Chrome captures of the applied parking panel at 1280px and 390px viewports. The individual captures are `parking-applied-desktop-v9.png` and `parking-applied-mobile-v9.png` in the same directory. CUA checks confirmed that the image and caption load, the scene keeps its full aspect ratio, and switching to driving/replay hides the parking image. Build and browser checks are recorded in `preview/parking-integration-qa.json`.

Source: `features-v9.mjs`, `product-v8.mjs`, `gorilla-v8.css`, `gorilla-v8.js`, `build-v8.mjs`, `icons-v8.mjs`, and `homepage-card-v8.{html,css}`. Third-party notices are preserved in `assets/licenses/`. Previous source is retained under `tooling/archive-v7/` and `tooling/archive-v8/`. The earlier sculpture asset is retained only as a rejected source artifact, with no active image reference.

The current review still uses the internal `GORILLA_DESIGN=v8` flag; the ordinary build keeps published v7 until design review is complete. For example:

```sh
GORILLA_DESIGN=v8 GORILLA_BASE='' GORILLA_ORIGIN=https://gorilla.lucidtelos.com GORILLA_OUT=review-dist node build.mjs
GORILLA_DESIGN=v8 GORILLA_OUT=review-compat-dist node build.mjs
python3 tooling/make-review-v8.py
```

After approval, the same flag works with the usual `dist` / `standalone-dist` destinations. `GORILLA_DESIGN=v8 node integrate.mjs /absolute/studio/output` selects the matching v8 card and CSS after the compatibility build. No Wrangler configuration, router, Tunnel or native app changes are part of v8.

This directory is an additive migration package, **not a replacement for the whole LucidTelos site**. Do not upload `dist/` as a new complete homepage deployment: it contains only the four Gorilla pages and their assets.

## Build

From this directory, run `node build.mjs`. No dependencies are required.

## Integrate into the existing LucidTelos source

For the currently observed static homepage, run `node integrate.mjs /absolute/path/to/lucidtelos-static-root` after building. It verifies the existing LucidTelos/Pocket Printworks structure before modifying anything, preserves other files, and can be run again without duplicating the App card. Review the source diff before deployment.

1. Copy the generated `dist/apps/gorilla-leading/` directory into the current site's static output, retaining every existing LucidTelos file and Pocket Printworks asset.
2. Insert `homepage-card.html` immediately after the Pocket Printworks feature in the existing homepage.
3. Add `homepage-card.css` to that homepage's styles. Remove only the old `03 App` placeholder; retain the `02 Game` placeholder and other sections.
4. Deploy using the existing Cloudflare project's deployment method after confirming its source and custom domain. Do not change DNS, replace domains, or delete the original site.
5. Verify the four public pages and the homepage card. Only then change app support URLs or redirect the old Gorilla site.

The support source was copied from the existing published Gorilla site. The migration adjusts its hosting reference from OpenAI to Cloudflare; it does not represent a full audit of newer app/account features. Product visuals are simplified functional illustrations, rather than reproductions of app screens.

## Rebuild and deploy

`original/` contains recovered public studio files, including the original JavaScript, styles, icons, robots and sitemap. `_headers` was recovered from the original version metadata. No credentials are stored here.

Run `node build.mjs`, copy `original/` into `publication/`, then run `node integrate.mjs /absolute/path/to/publication`. The integration preserves the original site and is idempotent. `wrangler-static.jsonc` targets the existing site and publishes only `publication/`; do not deploy the Gorilla-only `dist/` directory as the entire studio site.

Use `wrangler versions upload --config wrangler-static.jsonc` to obtain a preview. Verify it, then deploy that exact version with `wrangler versions deploy VERSION@100% --config wrangler-static.jsonc`. Authentication is held by Wrangler's encrypted local configuration with its key in macOS Keychain.

The old Gorilla site remains available so older app versions' links continue to work. The iOS source now uses the LucidTelos URLs.


## Published V7 — simplified function illustrations and dark gradients

The screenshot-like and measured UI redraws were rejected. The active product page and studio Gorilla entry now use four small conceptual SVG illustrations, explaining the features without pretending to reproduce the app interface:

- Home: a simple journey line ending at the Elements demonstration place.
- Parking: location, entry time and photo, shown as three items.
- Driving: a stationary speed example and a G-force symbol.
- Replay: a route and a time line.

Assets: `assets/feature-{home,parking,drive,replay}-v7.svg`. Generator: `tooling/simple-visuals.mjs`. These are deliberately code-native explanatory graphics; no new image-generation API or CLI was used for this simplified direction. All active illustrations are captioned `功能示意`. Earlier image variants and test tools remain preserved in source; obsolete generated image copies were removed from the deployment outputs.

The palette keeps layered near-black and charcoal gradients, with restrained App accents: parking `#12D2C2`, driving actions `#FF8C00`, and MapKit routes `#0A84FF`. P/pin/clock/photo strokes are heavier, and the stationary speed uses a heavy rounded zero. Support email is `lucidtelos.gorilla@gmail.com` throughout all eight generated pages. The product page retains its own sans-serif layout; the studio Gorilla card shares the gradient and simplified visual.

### Two build targets

Run from this directory:

```sh
node build.mjs
```

Default output remains `dist/apps/gorilla-leading/`, preserving the original product/support paths and canonical/OG URLs.

```sh
GORILLA_BASE='' GORILLA_ORIGIN=https://gorilla.lucidtelos.com GORILLA_OUT=standalone-dist node build.mjs
```

Standalone output remains `standalone-dist/`, with root-relative assets/support links and standalone canonical/OG URLs. Logo, All Work and studio footer links return to `https://www.lucidtelos.com/`. The studio Gorilla entry points to `https://gorilla.lucidtelos.com/`.

### Review

`preview/gorilla-independent.html` is a self-contained current product preview; `preview/style-review.html` is a compact current visual-direction preview. The previous `preview/proportion-review.html` link now opens this latest direction; the rejected comparison is archived at `preview/archive/proportion-review-v5.html`. Review files are not deployment roots. Generate them with `python3 tooling/make-review.py` after building both targets.

The review tool derives the active illustration filenames from the standalone build so its compact preview cannot silently retain an old image revision.

Saved browser screenshots:

- `preview/gorilla-production-v7.png`: complete published product page at the compatibility URL.
- `preview/gorilla-production-hero-v7.png`: published hero and surrounding navigation.
- `preview/gorilla-desktop-v7.png`, `preview/gorilla-mobile-v7.png`, `preview/gorilla-tablet-v7.png`, `preview/gorilla-narrow-v7.png`: responsive local proof at 1280, 390, 768 and 320px.
- `preview/lucidtelos-gorilla-card-v7.png`: integrated studio entry.
- `preview/simplified-direction.png`: current compact visual review.

QA passed for image loading, horizontal overflow and clipping at all four widths, eight canonical/OG URL pairs, current support email, SVG parsing, and preservation of the original studio files. The production product page loaded all five images without browser console errors.

The new custom domain was verified over valid HTTPS using its published Cloudflare DNS answer; the local resolver and in-app browser initially retained an NXDOMAIN cache from before domain creation. No native app, simulator, Tunnel, Wrangler configuration file or repository commit changes were made during this final review and publication pass.
