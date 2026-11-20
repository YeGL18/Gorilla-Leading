# V15 alternative product design

Full review: [preview/gorilla-v15.html](preview/gorilla-v15.html). Compare with the preserved [V14](preview/gorilla-v14.html) through [the version switcher](preview/gorilla-versions.html).

V15 uses mist-white surfaces, cobalt actions and graphite feature scenes. It changes the composition as well as the colours: a split hero, three primary feature cards followed by nine supporting cards, a vertical feature navigator on desktop, and a horizontal navigator on smaller screens. The feature overview still precedes the detailed introductions.

The 12 overview SVGs, driving/replay illustrations, approved BMW scene, current wordmark spacing, 20 languages, TestFlight action, support email and support/legal content come from V14. Existing illustrations remain flat and undistorted. No generated replacement imagery or screenshot mockups were introduced.

The five requested design references and their concrete applications are recorded in [tooling/design-v15.md](tooling/design-v15.md). This is a plain HTML/CSS/JavaScript implementation using the existing local GSAP runtime; no framework migration or global skill installation is required to open the preview.

Build from this directory:

```sh
GORILLA_BASE='' GORILLA_ORIGIN=https://gorilla.lucidtelos.com GORILLA_OUT=review-v15-dist node build-v15.mjs
GORILLA_OUT=review-v15-compat-dist node build-v15.mjs
python3 tooling/make-review-v15.py
```

V15 writes to its own build roots and `gorilla-v15*.html` review files. `build.mjs`, V14 sources/previews, `dist/`, `standalone-dist/`, `publication/`, Wrangler configurations, native App source and Pocket Printworks are retained. This alternative is **not published**.

QA: `preview/v15-qa.json`. All 20 language choices and both keyboard orientations were checked. The complete hero was visually inspected in native Chrome at its existing viewport without downloading screenshots. The browser was subsequently in use by another page, so the remainder of the page was checked through DOM, build, SVG, link, contrast and preservation checks; no full responsive browser screenshot suite is claimed.
