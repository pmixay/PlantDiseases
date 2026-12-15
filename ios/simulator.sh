#!/bin/bash
# Core tests, then the UI tests on an installed iPhone simulator.
set -euo pipefail
cd "$(dirname "$0")"
swift test
./generate.sh
device=$(xcrun simctl list devices available -j | python3 -c '
import json,sys
phones=[d for runtime,devices in json.load(sys.stdin)["devices"].items() if ".iOS-" in runtime
        for d in devices if d["name"].startswith("iPhone")]
if not phones: sys.exit("No iPhone runtime installed. Install iOS in Xcode Settings > Components.")
print(next((p["udid"] for p in reversed(phones) if p["name"]=="iPhone 17"), phones[-1]["udid"]))')
mkdir -p artifacts
stamp=$(date +%s)
bundles=()
# One pass over the UI tests into its own result bundle and log.
# A failed test runs once more: on a loaded machine the simulator sometimes drops the
# connection to the test runner between two launches, which fails a test that then passes.
# The log keeps the first failure either way.
run_tests() {
  bundles+=("artifacts/Plant-$stamp-$1.xcresult")
  xcodebuild test -project PlantDiseases.xcodeproj -scheme PlantDiseases \
    -destination "platform=iOS Simulator,id=$device" -parallel-testing-enabled NO \
    -retry-tests-on-failure -test-iterations 2 \
    -derivedDataPath DerivedData -resultBundlePath "artifacts/Plant-$stamp-$1.xcresult" \
    CODE_SIGNING_ALLOWED=NO 2>&1 | tee "artifacts/xcodebuild-$stamp-$1.log"
}
status=0
run_tests first || status=$?
# The whole simulator can go down under a test. Where several simulator systems are
# installed, the unused ones are unmounted a few minutes after the first simulator call,
# and the simulator's host process (SimLaunchHost) has crashed doing that, which shuts the
# booted phone down and kills the app and the test runner with it. xcodebuild then fails
# the test that was running and does not retry it. Only that case, known by its line in
# the log, gets one more pass over the tests; a failed assertion stays a failure.
lost="Restarting after unexpected exit, crash, or test timeout"
if [ "$status" -ne 0 ] && grep -q "$lost" "artifacts/xcodebuild-$stamp-first.log"; then
  echo "The test runner was lost during the run. Running the UI tests once more."
  status=0
  run_tests second || status=$?
fi
# The screenshots are worth the most when a test failed, so they are exported either way.
for bundle in "${bundles[@]}"; do
  xcrun xcresulttool export attachments --path "$bundle" \
    --output-path "${bundle%.xcresult}-screens" || true
done
exit "$status"
