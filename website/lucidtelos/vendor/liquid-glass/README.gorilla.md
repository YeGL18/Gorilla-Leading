# Vendored glass core

Source: https://github.com/tomagranate/liquid-glass
Upstream source: src/core/liquid-glass-webgl.ts and src/core/types.ts (retrieved 6 November 2026).
Licence: MIT, Copyright (c) 2026 Tom; full licence retained in LICENSE and served in assets/licenses/liquid-glass-MIT.txt.

This website uses only the WebGL2 texture backend, bundled locally. It has no runtime imports, telemetry or network requests. One shared renderer samples the website’s own animated canvas; text and controls stay in their original DOM layers.

Local modifications: optional lens rotation for the tilted hero, and `1.0 - smoothstep(-1.0, 1.0, sdf)` instead of reversed smoothstep edges (whose GLSL results are undefined). Render quality is bounded, geometry is coalesced on layout changes, and decorative animation pauses in hidden tabs. No claim of pixel-identical native iOS Liquid Glass is made.

Alternatives reviewed: https://github.com/ccl125/liquid-glass and https://github.com/Amir-Abushanab/liquid-glass-js. Their backdrop-filter URL paths require a frosted fallback in Safari; the selected texture backend can sample our own canvas in Safari as well.
