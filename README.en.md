# Gorilla Leading

> [!TIP]
> **[🌐 Explore Gorilla Leading · gorilla.lucidtelos.com](https://gorilla.lucidtelos.com/)**
>
> Discover the app, explore its interface, and find the TestFlight testing link.

**Remember where you parked. Understand the journey in between.**

A driving and parking companion for everyday journeys in Hong Kong: parking memory, nearby metered spaces, driving instruments, camera alerts and trip replay. A separate Android parking-community client connects to the same self-hosted service as iOS.

[繁體中文](README.md) · [Website](https://gorilla.lucidtelos.com/) · [TestFlight](https://testflight.apple.com/join/eFYTTma6) · [Support](https://gorilla.lucidtelos.com/help/)

## Project status

**iOS public beta 1.1 (52) · 4 December 2026.** Two-step navigation adds space above the second instruction and a 0.2-second pause after the cue before directions are read aloud.

Gorilla Leading is in active development and testing. See TestFlight for the build currently available to install. `main` is the project overview; newer platform code is on [`codex/parking-community`](https://github.com/YeGL18/Gorilla-Leading/tree/codex/parking-community). Some recent changes may still be local and unpublished. Android is a parking-community trial, not a full iOS port. CarPlay integration requires Apple's entitlement approval.

## Highlights

- **Parking memory:** automatic and manual sessions, entry-time adjustment, photos, floor/area/bay details, reminders and editable map records. Non-driving stays are distinct from parking.
- **Editable places:** rename places, split grouped records, deliberately long-press to move markers, edit parking boundaries and drag polygon vertices.
- **Hong Kong parking meters:** nearby space information, occupancy where available, filters and route planning. Data freshness and actual availability can differ.
- **Driving instruments:** km/h or mph, G-force with a trail and temporary peak, acceleration/braking/turn events, and compact statistics and altitude/speed charts around the central speed display.
- **Trip replay** includes a scrubbed timeline, adjustable playback speed, route overview and position tracking, driving events, speed and altitude charts, and reorderable detail cards. To capture a trip, enable **Trip Recording** in Settings, open **Trip Replay** and tap **Start Recording**. Recording is off by default and stops when the app goes into the background.
- **Traffic cameras:** nearby fixed speed/red-light markers, approach tones and configurable system speech. Road-reference speed limits can be matched from government data; unmatched values are a fallback, not verified camera limits.
- **Places and predictions:** visit history, learned places, saved destinations, habitual destination suggestions and MapKit route planning.
- **Two-step navigation** starts with **Find a place and go** or a best route. See the next two turns, distances, road names and exits, and pull down for the full route steps. Choose Cantonese or another device voice in **Settings → Navigation voice**.
- **Assetto Corsa:** direct UDP telemetry from original Windows AC for speed, RPM, gear, throttle/brake and available session metadata. Game data remains separate from real GPS journeys.
- **Appearance** defaults to Black & White, with a warm off-white background in light mode and pure black in dark mode. Orb, time-of-day, Dark Knight and M3 Concept themes are also available. Appearance and glass settings are separate, with layouts for portrait, landscape, iPad and iPhone Duo.
- **Parking community:** iOS/Android conversations, plate binding, reminders, replies, reporting/blocking and APNs/FCM integration with a configurable backend address.

## Availability and setup

The iOS deployment target is 26.0. Current development uses newer Apple SDKs for conditional features, including iPhone Duo. Direct Foundation Models image recognition requires iOS 27, a supported device and an available vision-capable system model; the shortcut option remains separate. Android requires Android 15/API 35 or newer.

See [feature details](docs/FEATURES.md), [development setup](docs/DEVELOPMENT.md), [security reporting](SECURITY.md) and [third-party notices](THIRD_PARTY_NOTICES.md).

## Data and limitations

Location, motion, altitude, OCR and prediction results are estimates. GPS altitude is not parking-floor detection, and the driving score is not a certified safety assessment. Camera data does not cover mobile enforcement or guarantee current enforcement status. Follow road signs, traffic lights and the road itself. Configure the app while stationary.

Driving/parking features and the account-based community service have different data flows. See the [privacy policy](https://www.lucidtelos.com/apps/gorilla-leading/privacy/) and [terms](https://www.lucidtelos.com/apps/gorilla-leading/terms/).

## Source and licensing

Public visibility does not change the project's existing proprietary licensing position. No general open-source license is granted for the app source or brand assets. Third-party components remain governed by their respective licenses.

Built in Hong Kong. Support: [lucidtelos.gorilla@gmail.com](mailto:lucidtelos.gorilla@gmail.com).
