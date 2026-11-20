# V15 design decisions and applied references

The user requested a separate full-page alternative based on the current V14, retaining the existing illustrations. V14 stays frozen. The new direction is mist white, cobalt and graphite, with stronger separation between an overview and a selected feature.

| Reference | Applied in V15 | Concrete implementation |
| --- | --- | --- |
| [Emil Design Engineering](https://github.com/emilkowalski/skills/tree/main/skills/emil-design-eng) | Fast press feedback, short content transitions, instant keyboard navigation and reduced motion | `gorilla-v15.js`: 240ms tab content transitions; arrow/Home/End handling; orientation follows the actual tab layout. `gorilla-v15.css`: focus rings, deliberate spacing and no image tilt. |
| [Landing Page Design](https://github.com/elayadesign/ai-design-skills/tree/main/skills/landing-page-design) | One TestFlight conversion, outcome before inventory, consistent Manrope/type/spacing scales, practical objections below the explanation | `product-v15.mjs`: split outcome-led hero, complete feature overview, detail navigator, setup, FAQ and closing action. Flat surfaces replace the green glass treatment. |
| [Official GSAP skills](https://github.com/greensock/gsap-skills) | Motion explains state; transform/opacity entrances; media-query cleanup; no unnecessary perpetual interaction loop | `gorilla-v15.js`: short hero entrances and a single overview stagger, local `quickTo` pointer movement, `matchMedia` cleanup. Existing explanatory driving/replay motion and viewport-gated word sheen are shared unchanged. |
| [React Bits SpotlightCard](https://github.com/DavidHDev/react-bits) | A restrained local pointer-light interaction | The SpotlightCard idea is adapted to the current vanilla stack, with a subtle cobalt light, fine-pointer gating and no tilt, noise or autonomous motion. Existing third-party notice remains in the assets. |
| [taste-skill](https://github.com/Leonxlnx/taste-skill) | Direction derived from this product’s own material and a distinctly different composition | Existing parking/driving/replay drawings form the hero triptych. The approved BMW scene remains the sole photograph. Large flat colour fields and a lateral navigator replace the V14 centred hero and green-glass composition. |

The local reference copies were read from the previously retrieved Emil, landing-page-design, GSAP, React Bits and taste-skill files. Repository pages were checked again for this task. This records guidance actually applied; it does not claim the repositories’ entire CLIs or framework components were installed or their browser inspectors passed. The user’s existing assets, page content and no-screenshot-download preference take precedence over incompatible starter or screenshot recipes.

## Palette and composition

- Page: `#f4f5f8`; primary text: `#151b2b`; action: `#294ce8`.
- Feature cards: white, with dark illustration canvases that preserve the existing drawing colours.
- Selected feature: graphite `#101b31`, contrasting with the light overview.
- Typography: existing Manrope, paired with the existing system CJK fallback. Existing SVG geometry is retained.
- Overview: three primary capabilities first, then nine supporting capabilities. Every tile still has one short title and one supporting statement.
- Detail navigator: vertical on wide layouts, horizontal at 900px and below; keyboard semantics change with it.

## Verification boundaries

V15 has independent standalone and compatibility builds. The current V14 and production outputs are compared against `v15-baseline-preservation.json`. All twelve overview drawings are compared directly with V14; the BMW source is unchanged. Twenty language selections, single-visible-panel behaviour, both keyboard orientations, canonical/OG pairs, local preview links and text contrast are checked. The native Chrome hero was inspected at the current window size. No downloaded screenshots, four-width screenshot suite, publishing, native changes or hosting migration are part of this alternative.
