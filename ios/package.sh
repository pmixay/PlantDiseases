#!/bin/bash
# Builds the app for a real iPhone without code signing and packs it as an .ipa.
# The file is not installable as is: sign it with your own Apple ID when you sideload it.
set -euo pipefail
cd "$(dirname "$0")"
./generate.sh
xcodebuild build -project PlantDiseases.xcodeproj -scheme PlantDiseases \
  -configuration Release -destination "generic/platform=iOS" -derivedDataPath DerivedData \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" \
  PLANT_FLAGS="${PLANT_FLAGS:-}"
app=DerivedData/Build/Products/Release-iphoneos/PlantDiseases.app
test -d "$app"
rm -rf artifacts/Payload artifacts/PlantDiseases-unsigned.ipa
mkdir -p artifacts/Payload
cp -R "$app" artifacts/Payload/
(cd artifacts && zip -qry PlantDiseases-unsigned.ipa Payload && rm -rf Payload)
ls -l artifacts/PlantDiseases-unsigned.ipa
