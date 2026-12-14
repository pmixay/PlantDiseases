#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p Vendor
python3 android_content.py > App/AndroidContent.json
if [[ ! -d Vendor/TensorFlowLiteC.xcframework ]]; then
  tmp=$(mktemp -d)
  trap 'rm -rf "$tmp"' EXIT
  curl --fail --location --retry 3 --output "$tmp/runtime.tgz" \
    https://dl.google.com/tflite-release/ios/prod/tensorflow/lite/release/ios/release/32/20240729-115310/TensorFlowLiteC/2.17.0/0c10b3543e01f547/TensorFlowLiteC-2.17.0.tar.gz
  echo "9667b476015f136e5b332ce040e12822c4ac6d5c58947882ddc809cdff0fb99e  $tmp/runtime.tgz" | shasum -a 256 -c -
  tar -xzf "$tmp/runtime.tgz" -C "$tmp" TensorFlowLiteC-2.17.0/Frameworks/TensorFlowLiteC.xcframework
  mv "$tmp/TensorFlowLiteC-2.17.0/Frameworks/TensorFlowLiteC.xcframework" Vendor/
fi
xcodegen generate
