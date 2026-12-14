# PlantDiseases for iPhone

This is a SwiftUI guest client for iOS 17 and later. The Android app remains the
reference. The iPhone project uses native navigation and controls. A successful
build alone cannot establish visual or feature parity.

## Run locally

On a Mac with Xcode, install an iOS Simulator runtime in Xcode Settings, then
run these commands from the repository root.

```sh
brew install xcodegen
cd ios
./simulator.sh
```

For interactive use, run `./generate.sh`, open `PlantDiseases.xcodeproj`, choose
the PlantDiseases scheme and select an iPhone simulator. Regenerate after adding
source files or changing the Android questionnaire, translations or care tables.
Generation uses Python 3 and verifies the SHA-256 of Google's TensorFlowLiteC
2.17.0 archive on download. The app downloads the Aqua graph separately on request.

On Linux or macOS, run `swift test --package-path ios` from the repository root
with Swift 5.9 or newer and Python 3. This covers the portable model, scheduling
and API code. SwiftUI, camera and TensorFlowLiteC require the Apple build.

## Hosted testing

The [GitHub Actions workflow](../.github/workflows/ios.yml) runs the portable
tests and an independent [hosted macOS job](https://docs.github.com/en/actions/reference/runners/github-hosted-runners).
The macOS job selects an available iPhone, builds without distribution signing,
runs XCUITest and keeps the result bundle and exported images for seven days.
See the [workflow runs](https://github.com/pmixay/plantdiseases/actions/workflows/ios.yml).
The debug-only test opens a separate garden, checks the two-answer symptom
threshold, saves a canned leaf-spot diagnosis, assigns it to a new plant,
opens the calendar and switches languages. It uses no live account or uploads.
A normal launch calls the production service for online actions.

Compare the attachments with the [Android screenshots](../docs/assets/screenshots/)
for verdict readability, button visibility, garden grouping and calendar behavior.
Try larger text and Russian on a small iPhone as well. A signed physical build is
still needed for camera behavior, notification delivery, on-device model speed
and memory checks. See [Apple's simulator and device testing guide](https://developer.apple.com/documentation/xcode/running-your-app-on-simulated-or-physical-devices).
[Xcode Cloud](https://developer.apple.com/documentation/xcode/xcode-cloud)
is another hosted option if the project is connected to an Apple developer team.

## Coverage and gaps

| Android behavior | iPhone implementation | Evidence still needed |
|---|---|---|
| Online photo diagnosis and species ID | Photo picker, camera when available, Gamma request with training disabled, conditional Frontier retry, history and sharing | Same-image server comparisons, camera orientation and permission denial |
| Offline scan | Download and verify Aqua 2.7.5, blur check, local inference, basic care, online recheck | Compare logits and crops on Apple hardware. Model updates and revocation remain open |
| Care and guide | Eight bilingual cards and five symptom questions generated from Android, online care plan and doctor question | Live responses, extended doctor conversation and species pages |
| Garden | Rooms, saved scans, compare first and latest photos, health, watering, treatment steps and independent checkpoints | Real-world health calibration, advanced care presets, feeding and lunar calendar |
| Reminders | Optional local 9 AM alert for the next watering. Marking watered schedules the next one | Delivery and permission changes on a device |
| Community | Guest feed filters and read-only threads | Map, member actions, posting and answer push |
| Profile | English and Russian, model management and privacy link | Account sign-in, sync, deletion and subscription flows |

Health tests reuse [Android's 13 generated histories](../android/app/src/test/resources/health.csv).
They check implementation consistency. The [synthetic OOD exercise](../server/tests/fixtures/synthetic_ood/README.md)
is separate from iPhone inference and from the independent release benchmark.
