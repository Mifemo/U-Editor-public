#!/usr/bin/env bash
# Builds the full app bundle (with App Intents and the Quick Look extension) into .build/XcodeApp.
# Signing: pass DEVELOPMENT_TEAM=<team id> to sign; without it the bundle is ad-hoc signed (extensions may not load).
set -euo pipefail
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
"$ROOT_DIR/Scripts/generate-xcode-project.sh"
unset GIT_CONFIG_KEY_0 GIT_CONFIG_VALUE_0 GIT_CONFIG_COUNT
xcodebuild -project "$ROOT_DIR/Xcode/U-Editor.xcodeproj" -scheme U-Editor -configuration Release \
  -derivedDataPath "$ROOT_DIR/.build/XcodeDerivedData" -skipMacroValidation -skipPackagePluginValidation \
  ${DEVELOPMENT_TEAM:+DEVELOPMENT_TEAM=$DEVELOPMENT_TEAM} build
mkdir -p "$ROOT_DIR/.build/XcodeApp"
rm -rf "$ROOT_DIR/.build/XcodeApp/U-Editor.app"
cp -R "$ROOT_DIR/.build/XcodeDerivedData/Build/Products/Release/U-Editor.app" "$ROOT_DIR/.build/XcodeApp/"
echo "Built .build/XcodeApp/U-Editor.app"
