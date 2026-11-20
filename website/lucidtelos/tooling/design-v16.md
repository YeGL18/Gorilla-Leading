# V16 design rationale

V15's equal white cards and restrained cobalt colour felt too uniform to the user. V16 changes the composition, colour distribution and section rhythm while retaining the established drawings and product content.

- **Hero:** one large headline, an independent conversion block and a horizontal journey strip. Existing route and gauge drawings form the visual; there is no new mascot, mock screenshot or distorted perspective.
- **Overview:** a twelve-column mosaic. Parking anchors two rows; the remaining features alternate between different widths. Warm orange highlights driving, cream highlights airport guidance and light blue closes the overview with data tools. Smaller screens reflow to two columns, with parking and data using the full width.
- **Detailed features:** three horizontal chapter selectors with number, icon and label. Parking, driving and replay have distinct active accents. All three retain a compact copy/visual pairing; the BMW image remains entirely visible.
- **Reading rhythm:** dark overview and detail sections lead into a warm light FAQ area, followed by a dark closing scene. The page is predominantly dark, with gradients providing depth rather than a flat green wash.

## Applied guidance

The five references and source links recorded in `design-v15.md` remain the design guidance for this alternative: Emil for fast feedback and keyboard behaviour, landing-page-design for hierarchy and a single TestFlight conversion, GSAP for short transform/opacity transitions and cleanup, React Bits for the local pointer light, and taste-skill for composition built from the product's own material. The user-requested colour variety and retained drawings determine the palette and imagery.

The twenty-language copy and support/legal content are shared with the preceding versions. New layout wrappers do not split existing translation keys. Keyboard navigation follows the horizontal layout at all sizes, with reduced-motion behaviour retained.

This is an independent local review. The preservation manifest is `v16-baseline-preservation.json`; validation is recorded in `../preview/v16-qa.json`. Existing pages and production outputs are not rebuilt or published as part of V16.
