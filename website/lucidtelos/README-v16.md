# V16: ink blue, warm orange and a varied feature mosaic

- Full page: [preview/gorilla-v16.html](preview/gorilla-v16.html).
- Three-version switcher: [preview/gorilla-versions-v16.html](preview/gorilla-versions-v16.html).
- QA: [preview/v16-qa.json](preview/v16-qa.json).

The user found V15's colours and layout too uniform. V16 uses a dark ink-blue ground, warm-orange actions, ice-blue accents and selective cream/orange/light-blue feature cards. The large headline sits above a horizontal journey strip. The feature overview uses a tall parking composition and different tile spans; detailed features use three full-width, colour-coded horizontal tabs. A lighter FAQ area changes the reading rhythm near the end.

The existing twelve overview drawings, approved BMW parking scene, driving/replay explanatory motion, current wordmark spacing and twenty languages are retained. Illustration geometry is unchanged; the driving and airport overview drawings receive CSS colour adjustments for their lighter card surfaces. The BMW image remains beside the parking copy and keeps its complete aspect ratio.

Build from this directory:

```sh
GORILLA_BASE='' GORILLA_ORIGIN=https://gorilla.lucidtelos.com GORILLA_OUT=review-v16-dist node build-v16.mjs
GORILLA_OUT=review-v16-compat-dist node build-v16.mjs
python3 tooling/make-review-v16.py
```

V16 has its own source files, build roots, offline product/support previews and comparison page. V14, V15, their review files, existing production outputs, Wrangler configurations, native App source and Pocket Printworks are preserved. V16 is **not published**.

Interaction checks cover all twenty language choices, one-visible-panel behaviour, Left/Right and Home/End keys, and the three hero shortcuts. Both canonical/OG build targets and offline links are checked. Native Chrome loaded the hero and feature overview at its current window size; its capture surface returned Stage Manager thumbnails, so this is not a claim of full-resolution or multi-width visual QA. No screenshot files were downloaded.
