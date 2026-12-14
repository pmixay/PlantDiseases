#!/bin/bash
# Writes PlantDiseases.xcodeproj. Run again after adding source files or changing the
# Android questionnaire, translations or care tables.
set -euo pipefail
cd "$(dirname "$0")"
python3 android_content.py > App/AndroidContent.json
xcodegen generate
