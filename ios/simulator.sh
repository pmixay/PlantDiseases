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
results="artifacts/Plant-$(date +%s).xcresult"
# A failed test runs once more: on a loaded machine the simulator sometimes drops the
# connection to the test runner between two launches, which fails a test that then passes.
# The log keeps the first failure either way.
status=0
xcodebuild test -project PlantDiseases.xcodeproj -scheme PlantDiseases \
  -destination "platform=iOS Simulator,id=$device" -parallel-testing-enabled NO \
  -retry-tests-on-failure -test-iterations 2 \
  -derivedDataPath DerivedData -resultBundlePath "$results" CODE_SIGNING_ALLOWED=NO || status=$?
# The screenshots are worth the most when a test failed, so they are exported either way.
xcrun xcresulttool export attachments --path "$results" \
  --output-path "artifacts/screens-$(date +%s)" || true
exit "$status"
