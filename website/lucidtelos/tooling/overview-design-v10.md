# Feature overview revision

Scope: only the product page's overview component, its diagrams and relevant hover/entry behaviour. Keep the approved parking photograph, detail content, support routes, deployment configuration and studio homepage.

The purpose of the section is fast recognition before reading details. Each feature gets one distinct diagram, one short title and one supporting line. The previous overview's feature copy had 355 characters; the new copy has 186 (48% fewer). Long parking bullets move out of this overview; the complete feature inventory remains in the detailed content.

## Applied skills

| Source | Application |
| --- | --- |
| [Emil Design Engineering](https://github.com/emilkowalski/skills/tree/main/skills/emil-design-eng) | Clear title/support hierarchy; instant keyboard navigation; hover gated to a fine pointer; brief press feedback; reduced motion. |
| [Landing Page Design](https://github.com/elayadesign/ai-design-skills/tree/main/skills/landing-page-design) | Benefit first; one short statement per feature; existing Manrope and spacing/type tokens; cards still lead to real detail destinations. |
| [taste-skill](https://github.com/Leonxlnx/taste-skill/blob/12af471f627f866411b4bd785b19646d3672784c/skills/taste-skill/SKILL.md) | Replace the generic icon-topped paragraphs with subject-specific illustrations; preserve the surrounding product direction for this single-section edit. |
| [React Bits SpotlightCard](https://github.com/DavidHDev/react-bits/tree/4dc7b5b7772e1217c8fb8d2a7aa074302180e5b4/src/content/Components/SpotlightCard) | Adapt its restrained, local pointer-light idea to the current vanilla JS stack, with no framework migration, tilt, noise layer or perpetual animation. Existing licence retained. |
| [Official GSAP skills](https://github.com/greensock/gsap-skills/tree/aed9cfd3277740755f6bfc1155c7aa645403b760/skills) | One short stagger on section entrance, `quickTo` pointer positioning, `matchMedia` cleanup, only transform/opacity motion. |

The user's rounded feature overview and dark gradients take precedence over the skills' conflicting no-grid/no-gradient house rules. The existing sans-serif product style stays independent from the studio's editorial design. This is a component revision, so taste-skill's component exception applies; no whole-page direction draw is needed. Browser QA uses CUA rather than a separate browser automation backend.

## Diagrams

| Feature | Visual cue |
| --- | --- |
| Parking | Top-down car in a bay, B2 floor and A18 bay labels, location pin and photo/time symbols. |
| Traffic cameras | Fixed camera on a roadside pole, car and proximity/sound waves. |
| Destination prediction | Branching paths toward home/work; one highlighted likely destination. |
| Parking meters | Meter and parking bays, distinguishing an available bay from an occupied one. |
| Driving information | Large stationary speed example with an instrument arc. |
| Replay | Recorded route plus playhead and playback timeline. |
| Airport drop-off | Aircraft and terminal/curb structures; no real-time flight claims. |
| Parking community | Car in a message bubble with a reply/notification. |
| Live Activities | Compact live-status capsule and lock-screen-style activity strip. |
| Game telemetry | Steering wheel linked to driving telemetry. |
| Appearance | Sun/day and moon/night treatments, native functional-colour swatches. |
| Data tools | Local records and restore arrow; no unverified cloud-backup claim. |

All graphics are code-native SVG compositions, not App screenshot reproductions. They stay flat, have uniform stroke weight, and do not distort text. Meaning comes from shape and content; the cards mostly share neutral dark surfaces, with the App's teal/orange/blue used inside the diagrams.

## Before / after

| Before | After | Why |
| --- | --- | --- |
| Same small icon above a paragraph | A different, larger feature diagram | Recognizable at a glance. |
| Long parking checklist and multi-line descriptions | Title and one short supporting statement | Preserve an overview rather than repeat detail content. |
| Many differently coloured card surfaces | Mostly neutral surfaces with functional accents inside the drawings | Reduce visual noise. |
| Each tile reveals independently | The overview enters once with a brief stagger | Avoid hidden offscreen cards in a section meant to be scanned as a whole. |

## Verification

Final screenshot paths, browser viewports, link checks and remaining limits are recorded in `preview/overview-v10-qa.json`. Earlier text-only overview is preserved at `preview/archive/gorilla-v9-text-overview.html`. No production deployment is part of this review revision.
