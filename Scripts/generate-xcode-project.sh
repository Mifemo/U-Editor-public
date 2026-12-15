#!/usr/bin/env bash
# Generates Xcode/U-Editor.xcodeproj (app bundle with App Intents and extensions) from Xcode/project.yml.
# Needs XcodeGen: brew install xcodegen
set -euo pipefail
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
command -v xcodegen >/dev/null || { echo "XcodeGen is missing: brew install xcodegen"; exit 1; }
xcodegen generate --spec "$ROOT_DIR/Xcode/project.yml"
echo "Open Xcode/U-Editor.xcodeproj, choose your team under Signing & Capabilities, then Run."
