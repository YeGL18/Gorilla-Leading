# Gorilla Leading TestFlight

## Update notes for every iOS release

Before building a new iPhone Release or TestFlight archive, add the actual user-facing changes to `GorillaTranslate/Resources/AppUpdateNotes.plist` under the exact version and build, such as `1.1 (57)`. Add the corresponding translations to `Localizable.strings`. The Xcode Release target checks that the current build has notes before packaging it. When sending a build to TestFlight, also fill in its What to Test field in App Store Connect.

Debug builds expose internal tools by long-pressing the version in Settings → About Gorilla Leading. To enable the same tools on an optimized device build, pass `SWIFT_ACTIVE_COMPILATION_CONDITIONS=GORILLA_INTERNAL_TESTING` to the Release `xcodebuild` command. Use the standard Release flags for public TestFlight and App Store builds. For an internal TestFlight archive with the diagnostic flag, use Xcode’s TestFlight Internal Only distribution option.

## 1.1 (15) — device Release, 2026-11-24

Installed directly on the iPhone 16 Pro for optimized-build comparison. The actual Swift compiler invocation was verified to use `-O` and whole-module optimization, with no `DEBUG` condition or `-Onone`. Release optimization is now explicit in the project. The app and widget both report 1.1 (15), signature validation passed, and the installed app launched successfully. Build products are at `/private/tmp/gorilla-release-1-1-15/Build/Products/Release-iphoneos/`.

Adds Black & White as the first visual-theme option, using a static white-to-faint-warm-gold background in light appearance and pure black in dark appearance. It applies to Home and Speed; map tiles keep their existing colors. Existing theme identifiers and saved choices remain stable. All twenty languages include the new theme name. Theme ordering, persistence, switching back, and light/dark background checks passed in the simulator, with the switching flow recorded and screenshots reviewed.

Default preferences are now launch animation off, trip recording off, Live Activities off, and background recording on. Existing explicit choices remain intact. The floor-detection opening sound is trimmed from 2.00 to 1.65 seconds with a 0.30-second fade-out; the bundled audio was checked against the edited source. Default-switch persistence, sound preferences, theme-policy and localization checks passed. This device update did not upload build 15 to App Store Connect.

## 1.1 (14) — 2026-11-21

Trip recording now has a default-off master switch in Settings. Enabling it reveals Trip Replay on Home, but capture still requires the user to turn on Start Recording in the library for the current foreground session. Entering the background ends that session. Disabling recording keeps existing trips, including old history beyond the retention window until recording or an explicit retention change resumes. Replay motion subscriptions and periodic work are inactive while stopped. Background visit recording and Live Activities retain their separate controls. This snapshot also includes the accumulated F Mode, animation, map, airport and prediction refinements.

Seven focused recorder and UI tests passed, including upgrade defaults, original archive preservation, manual start, relaunch/background reset and damaged-event recovery. All twenty localization catalogs passed checks. The signed Release archive at `/private/tmp/GorillaLeading-1.1-14.xcarchive` reports **1.1 (14)** for both the app and widget and passed the no-AMap/export-compliance checks. Traditional Chinese release notes are in `distribution/TestFlight-1.1-14-notes.txt`.

Apple accepted the upload on 2026-11-21 at 00:33 Hong Kong time (`Upload succeeded`, `EXPORT SUCCEEDED`). Assignment to Self Testing and Friends Testing and external review remain pending because the App Store Connect browser session requires sign-in. Upload acceptance does not yet establish tester availability.

Version policy: `1.1` is the user-facing feature version. Build `14` continues the monotonically increasing upload sequence after 1.0 (13). Update both app and widget together. Existing 1.0 builds retain their original identifiers.

## 1.0 (13) — 2026-11-13

Build 13 slows the start of Particle Light, fits the expanded map to the window corners, and fixes background visit name assignment and future timestamps. The signed Release archive at `/private/tmp/GorillaLeading-1.0-13.xcarchive` reports build 13 for both the app and widget and passed the archive export-compliance and no-AMap checks.

Apple accepted the upload at 21:18 Hong Kong time. Traditional Chinese What to Test notes were saved. Both Self Testing and Friends Testing show **Testing** for build 13, and Friends Testing retains the public link at https://testflight.apple.com/join/eFYTTma6.

## 1.0 (12) — 2026-11-13

The address capsule now scales proportionally past both its compact and expanded sizes, with increasing resistance and a spring on release. Dragging down from compact and up from expanded uses the same elastic behavior as crossing those endpoints during a resize. The iPhone simulator passed all four portrait gestures and a cancelled drag. The app and widget archive both report build 12.

Apple accepted build 12 for processing at 16:54 Hong Kong time. TestFlight group assignment is pending App Store Connect web access.

## 1.0 (11) — 2026-11-13

The Gorilla wordmark in Particle Light is 10% smaller. Simulator recordings verify the centered wordmark in light and dark appearance. The app and widget both report build 11, and the archive passed the no-AMap and export-compliance checks.

Apple accepted build 11 for processing at 16:46 Hong Kong time. TestFlight group assignment is pending a renewed App Store Connect web login.

## 1.0 (10) — 2026-11-13

Particle Light is the default for users who have not saved an animation style. The light band eases in more slowly and takes 1.91 seconds to travel. Particle Light plays on cold launch and after returning from the background, including above a presented sheet. The simulator verified both launch paths and retained the presented sheet. The app and widget archive both report build 10 and passed the archive export-compliance and no-AMap checks.

Build 9 was uploaded during testing and should be kept out of the tester groups. A simulator launch exposed a crash in its animation overlay. Build 10 replaces that overlay and was installed on the development iPhone 16 Pro and iPad Pro.

Apple accepted build 10 for processing at 13:24 Hong Kong time. TestFlight group assignment is pending a renewed App Store Connect web login.

## 1.0 (8) — prepared 2026-11-05

App and widget carry build 8. This update adds twenty complete interface/permission/Live Activity localizations, matching camera-alert speech and automatic same-language system-voice selection, background-energy reductions, the revised Live Activity content, and airport-guide/map/replay refinements. New interface translations were generated on the developer's Mac using Apple's on-device Translation framework, then checked for catalog coverage, placeholders and selected terminology; no runtime translation service or model is bundled in the app. Notes are in `distribution/TestFlight-1.0-8-notes.txt`.

The Release archive at `/private/tmp/GorillaLeading-1.0-8.xcarchive` succeeded and passed `Tests/NoAMapChecks.rb` against the actual bundle. Both the app and widget report build 8 and include all twenty localization directories. Camera-alert and localization checks pass; backend validation/login tests pass (one environment-dependent test skipped). The current source candidate passed a redacted credential scan, with only two verified UserDefaults storage identifiers excluded as false positives. Apple accepted the upload on 2026-11-05 at 13:30 Hong Kong time (`Upload succeeded`, `EXPORT SUCCEEDED`), and processing completed without a missing-compliance warning. Traditional Chinese What to Test notes were saved. Build `1.0 (8)` was submitted to the existing Friends Testing external group with automatic tester notification enabled; its Builds page visibly confirms **Testing** and expiry in 90 days. No testers or public-link settings were changed. Public testing link: https://testflight.apple.com/join/eFYTTma6. Status proof: `/private/tmp/gorilla-testflight-8-external.jpg`. Application source was pushed to `YeGL18/Gorilla-Leading`, branch `codex/parking-community`, commit `a31582529faf6df0b7ab1450861d1c5f70a82d8d`; local website design previews and generated output were excluded.


## 1.0 (7) — prepared 2026-11-04

App and widget now carry build 7. The Release archive at `/private/tmp/GorillaLeading-1.0-7.xcarchive` completed successfully and passed `Tests/NoAMapChecks.rb` against its actual app bundle. The archived app reports the fixed API `https://api.lucidtelos.com/v1/parking-community` and `ITSAppUsesNonExemptEncryption = false`. Traditional Chinese test notes are in `distribution/TestFlight-1.0-7-notes.txt`.

The first upload attempt failed with `exportArchive Failed to Use Accounts`. After the owner renewed Xcode access, Apple accepted the retry on 2026-11-04 at 20:19 Hong Kong time (`Upload succeeded`, `EXPORT SUCCEEDED`). Processing completed without a missing-compliance warning. Traditional Chinese What to Test notes were saved, and build `1.0 (7)` was submitted to the existing Friends Testing external group with automatic tester notification enabled. The group Builds page visibly confirms status **Testing**. No testers or public-link settings were changed. Screenshot proof: `/private/tmp/gorilla-testflight-7-external.jpg`.


## Build 6 Preparation (2026-11-02)

Version `1.0 (6)` adds native Sign in with Apple, explicit linking for existing email accounts, startup login presentation after the first-run introduction, and the current parking-community messaging/validation changes. The app and widget both carry build 6. The Windows service publicly reports Apple authentication enabled and both APNs and FCM configured. The current temporary Tunnel is the default; user-saved overrides are preserved and can be changed from the login page.

The Release archive at `/private/tmp/GorillaLeading-1.0-6.xcarchive` passed the actual-bundle no-AMap/export-compliance checks. Apple sign-in entitlement `Default` is present. The native login fixture builds, networking/account-isolation/outage checks pass, and the updated debug app was installed and launched on iPhone 16 Pro. Completing a real Apple authorization still requires the owner's native Apple authentication; automated checks use isolated fixtures and never fabricate a real login.

Apple accepted the upload on 2026-11-02 at 15:55 Hong Kong time (`Upload succeeded`, `EXPORT SUCCEEDED`). Processing completed without a missing-compliance warning. Traditional Chinese What to Test notes were saved from `distribution/TestFlight-1.0-6-notes.txt`. The existing Friends Testing external group now contains build `1.0 (6)` with status **Testing**, verified on its Builds page. No new testers were added. Screenshot proof: `/private/tmp/gorilla-testflight-6-external.jpg`.

## Build 5 Preparation (2026-10-25)

Version `1.0 (5)` includes the current working-tree changes: trip replay and altitude charts, driving-event/G-force improvements, AC telemetry, updated appearance controls, the revised first-run tour, and the published support website. This is a TestFlight update, not a public App Store release.

The app and widget share build number 5. The explicit Info.plist export-compliance flag matches the existing build setting (`ITSAppUsesNonExemptEncryption = NO`). This applies to the current AMap-free app, not historical build 2. Re-run `Tests/NoAMapChecks.rb` against the actual archive before upload.

The archive passed `Tests/NoAMapChecks.rb` on the actual app bundle, including the export-compliance flag. The app and widget both report build 5. Upload completed successfully on 2026-10-26; Apple accepted the package for processing (`Upload succeeded`, `EXPORT SUCCEEDED`). The first attempt failed because Xcode had no signed-in Apple Account; it succeeded after the owner signed in.

After the owner restored the separate App Store Connect browser login on 2026-10-26, build 5 was verified as processed without a missing-compliance warning. Its Traditional Chinese What to Test notes were saved from `distribution/TestFlight-1.0-5-notes.txt`. The build detail page confirms assignment to `Self Testing` (Internal, 3 testers) and `Friends Testing` (External, 2 testers). The external Submit for Review flow was completed with automatic tester notification enabled; the Friends Testing Builds page then visibly showed `1.0 (5)` as `Testing`, not Waiting for Review. No production App Store release was submitted, no testers were added, and public-link settings were not changed. Xcode and App Store Connect browser login sessions are independent.

A local distribution export also succeeded: `output/TestFlight-1.0-5/GorillaTranslate.ipa`. Status proof was captured at `/private/tmp/gorilla-testflight-5-external.png` (temporary local file).

## Manual Xcode Upload

1. Open `GorillaTranslation.xcodeproj` in Xcode and select the `GorillaTranslate` scheme. Sign in under Xcode > Settings > Apple Accounts; an App Store Connect browser login alone is insufficient for Xcode upload.
2. In Signing & Capabilities, retain automatic signing and team `JVL487RN2F`. Confirm the app and widget use the same version/build numbers. Choose a new build number greater than the latest uploaded number (after build 5, use 6 or higher).
3. Select `Any iOS Device (arm64)` or the generic iOS device destination, not a simulator, then choose Product > Archive.
4. In Window > Organizer > Archives, select the completed archive and choose Distribute App > App Store Connect / TestFlight & App Store > Upload. Do not choose TestFlight Internal Only if the build must also reach external testers.
5. Complete signing/validation and upload. Wait for Apple processing; resolve any warnings based on their actual cause.
6. In App Store Connect > Gorilla Leading > TestFlight, open the new build, enter What to Test, and assign the existing `Self Testing` and `Friends Testing` groups.
7. Submit for external Beta App Review if requested. Internal availability, external review submission, approval, and notification are separate states. Do not claim external availability until Apple permits it.

If export compliance is requested, assess the specific build including its bundled SDKs. The flag is not a general-purpose way to bypass encryption questions. Keep the old build 2 declaration unchanged unless its SDK encryption classification is resolved.

## Build 4 Preparation

Build `1.0 (4)` was archived and uploaded successfully on 2026-10-13. The app and widget both carry build number 4, and the archive passed the no-AMap checks. It removes the Minecraft map-style picker from Settings and defaults new installations to Canvas Symbols + Dither, while preserving explicitly saved rendering preferences. It includes the local Shenzhen, prediction, parking-flow, paused-camera preview, stationary Live Activity alignment and colorful transparent-glass capture-button changes made after build 3.

The `Friends Testing` external group has one explicitly requested tester. Build 3 was not submitted for external Beta App Review; the developer requested build 4 instead. Do not store review contact phone numbers in this repository.

Apple completed processing build 4 without an export-compliance warning. It was assigned to `Self Testing` and `Friends Testing`. Build 4 was submitted for external Beta App Review using the developer-provided contact details, with no app login required and automatic tester notification enabled. The external group visibly shows `1.0 (4)` as Waiting for Review. This is not approval or confirmation that an external invitation has already been sent. Internal testers can access the assigned build without external Beta App Review approval.

## Current Build: No AMap

At the developer's request, build `1.0 (3)` removes all AMap SDKs, test pages, initialization and CocoaPods integration. Production maps and routing remain Apple MapKit. `Tests/NoAMapChecks.rb` verifies source references, bundled resources, linked frameworks and retained SDK identifiers in the archive.

The remaining cryptographic functionality uses Apple's OS APIs (HTTPS and CryptoKit SHA256 backup-integrity hashes). `ITSAppUsesNonExemptEncryption` is set to `NO` for this replacement build. Do not apply this conclusion retrospectively to build 2, which contains AMap.

The build 2 findings below are historical, not a blocker for the AMap-free replacement.

Build 3 was accepted and processed by Apple on 2026-10-13 with no missing-export-compliance warning, and assigned to the existing `Self Testing` internal group. Its release notes were saved. No external beta review submission, public link or friend invitations were created. The subsequent Shenzhen / prediction / parking-flow fixes are local changes made after build 3 was uploaded; they are not included in build 3.

## Prepared Build

- Bundle ID: `com.gorilla.translation`
- Version: `1.0`, build `2`
- Scheme: `GorillaTranslate`, configuration: `Release`
- Minimum OS: iOS / iPadOS 26.0
- Export configuration: `distribution/TestFlightExportOptions.plist`
- Export is local only; this configuration does not upload or invite testers.
- Local archive and App Store Connect export succeeded on 2026-10-13. Export used Cloud Managed Apple Distribution for the app and widget, with store provisioning profiles.
- Exported package: `output/TestFlight-1.0-2/GorillaTranslate.ipa`. Successful export is not an accepted upload or TestFlight availability.
- Xcode Organizer validation subsequently failed: team "Kwun Lun Tony YIP (Personal Team)" is not enrolled in the Apple Developer Program. Membership enrollment or selecting an enrolled team is required before distribution. No upload or invitation was completed.
- Follow-up account inspection confirmed active Apple Developer Program membership for the same team, renewing 2027-10-13. The previous Xcode enrollment error does not reflect the website membership state; refresh Xcode account/team information before retrying. App Store Connect currently requires the account holder to review and accept its Terms of Service before app setup can continue.
- App Store Connect record created: Gorilla Leading, Apple ID `6822058970`, primary locale Traditional Chinese, SKU `gorilla-leading-ios`.
- After the user accepted App Store Connect terms, explicit-team command-line upload succeeded on 2026-10-13. Build `1.0 (2)` is awaiting Apple's processing; it is not yet confirmed installable.
- Beta description and developer-selected feedback email were saved in App Store Connect. No external testers have been invited and no public link enabled.
- Internal group `Self Testing` created with manual distribution. The existing account holder was added as its sole tester; build assignment remains pending processing.
- Apple processing completed. Build `1.0 (2)` is listed with status "Missing Export Compliance". It cannot yet be assigned for testing. No encryption declaration was submitted.

## Historical Build 2 Export Compliance Blocker

The AMap binaries contain more than OS-provided TLS calls. Local symbol inspection found bundled OpenSSL-style functions in AMapNaviKit, XXTEA encryption functions in AMapFoundationKit, and AES/RSA wrappers. Symbol presence does not establish which algorithms are exercised or their legal classification. Do not declare OS-only encryption or set `ITSAppUsesNonExemptEncryption=NO` solely to clear the warning.

Obtain an export-compliance statement from AMap for the exact SDK versions before submitting the declaration. Suggested support request (not sent):

> We are preparing an iOS app for TestFlight using AMapNavi-NO-IDFA 11.2.100, AMapFoundation-NO-IDFA 1.9.1 and AMapLocation-NO-IDFA 2.12.2. Please provide the SDK's encryption export-compliance guidance: whether it includes proprietary/unpublished cryptography or non-OS implementations of standard cryptography, the applicable classification/CCATS/ECCN where available, and any documentation required for Apple App Store Connect, including France. We found XXTEA and OpenSSL-related symbols in the SDK binaries; please confirm their use and classification.

Apple guidance: https://developer.apple.com/help/app-store-connect/manage-app-information/overview-of-export-compliance
- `TestFlightUploadOptions.plist` uses `destination=upload` and sends the archive to Apple; unlike `TestFlightExportOptions.plist`, it is not a local-only export.

## App Store Connect Setup

1. Confirm active Apple Developer Program membership and App Store Connect access.
2. Create an app record for the existing bundle ID if it does not already exist.
3. In Xcode Organizer, distribute the archive using App Store Connect / TestFlight & App Store, not TestFlight Internal Only if friends will test it.
4. Wait for Apple to process the build and resolve any validation warnings.
5. Complete export-compliance questions accurately. Review the encryption used by bundled third-party SDKs before declaring an exemption.
6. Add a feedback email, beta description and review contact. Do not use an account email automatically as the public feedback email.
7. For self-testing, add the account as an internal tester. For friends, create an external testing group and submit the build for Beta App Review, then invite them after approval.

## Suggested Beta Description

Gorilla Leading helps drivers remember parking locations, parking floors and parking photos, find nearby parking meters, and review visits and journeys. This beta focuses on real-world driving, parking and location reliability.

## What To Test

- Location and driving status while foregrounded, backgrounded and after reopening.
- Parking location, floor estimates, manual floor corrections and parking timers.
- Parking meter details and navigation; check local signs before parking.
- Live Activities and Dynamic Island timers.
- Language selection and stored data after restarting the device.
- Backup, restore and sharing a find-car card. Use a backup before testing restore.
- Long-session responsiveness, battery consumption and thermal behavior.

Floor estimates are not guaranteed. Operate the interface only when safely stopped. Never send private parking photos or precise coordinates in feedback unless you intend to share them.

## Remaining Release Checks

- Distribution signing and provisioning must succeed.
- Apple must accept the upload before a build is available in TestFlight.
- Confirm the replacement archive passes `ruby Tests/NoAMapChecks.rb <archive-path>`.
- Obtain the developer's chosen feedback email and external-review contact details.
- Invite only explicitly selected testers. A public link is not enabled by default.

Apple documentation: https://developer.apple.com/help/app-store-connect/test-a-beta-version/testflight-overview/
