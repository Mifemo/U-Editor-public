#!/usr/bin/env bash
set -euo pipefail

if [[ "$(uname -s)" != "Darwin" ]]; then
  echo "This script only supports macOS."
  exit 1
fi

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUTPUT_DIR="${1:-$ROOT_DIR/.build/App}"
APP_DIR="$OUTPUT_DIR/U-Editor.app"
EXECUTABLE_PATH="$ROOT_DIR/.build/release/U-Editor"
PLIST_PATH="$APP_DIR/Contents/Info.plist"

cd "$ROOT_DIR"
unset GIT_CONFIG_KEY_0 GIT_CONFIG_VALUE_0 GIT_CONFIG_COUNT

echo "Building release executable..."
swift build -c release --product U-Editor

echo "Creating app bundle at: $APP_DIR"
rm -rf "$APP_DIR"
mkdir -p "$APP_DIR/Contents/MacOS" "$APP_DIR/Contents/Resources"
cp "$EXECUTABLE_PATH" "$APP_DIR/Contents/MacOS/U-Editor"
chmod +x "$APP_DIR/Contents/MacOS/U-Editor"

# One version for the app and the CLI.
VERSION="$(sed -n 's/.*static let VERSION = "\([^"]*\)".*/\1/p' "$ROOT_DIR/Targets/U-Editor-CLI/Sources/CLIConstants.swift")"
VERSION="${VERSION:-0.0.0}"

cat > "$PLIST_PATH" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "https://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDevelopmentRegion</key>
  <string>en</string>
  <key>CFBundleExecutable</key>
  <string>U-Editor</string>
  <key>CFBundleIdentifier</key>
  <string>com.mifemo.ueditor</string>
  <key>CFBundleInfoDictionaryVersion</key>
  <string>6.0</string>
  <key>CFBundleName</key>
  <string>U-Editor</string>
  <key>CFBundlePackageType</key>
  <string>APPL</string>
  <key>CFBundleShortVersionString</key>
  <string>__VERSION__</string>
  <key>CFBundleVersion</key>
  <string>1</string>
  <key>LSMinimumSystemVersion</key>
  <string>26.0</string>
  <key>NSPrincipalClass</key>
  <string>NSApplication</string>
  <key>CFBundleDocumentTypes</key>
  <array>
    <dict>
      <key>CFBundleTypeName</key>
      <string>Document</string>
      <key>CFBundleTypeRole</key>
      <string>Editor</string>
      <key>LSHandlerRank</key>
      <string>Alternate</string>
      <key>LSItemContentTypes</key>
      <array>
        <string>net.daringfireball.markdown</string>
        <string>public.plain-text</string>
        <string>public.html</string>
        <string>public.rtf</string>
        <string>org.openxmlformats.wordprocessingml.document</string>
        <string>public.source-code</string>
        <string>public.script</string>
        <string>public.json</string>
        <string>public.xml</string>
        <string>public.yaml</string>
        <string>org.tug.tex</string>
      </array>
    </dict>
    <dict>
      <key>CFBundleTypeName</key>
      <string>Text File</string>
      <key>CFBundleTypeRole</key>
      <string>Editor</string>
      <key>LSHandlerRank</key>
      <string>Alternate</string>
      <key>CFBundleTypeExtensions</key>
      <array>
        <string>md</string><string>markdown</string><string>mdown</string><string>tex</string><string>bib</string>
        <string>calc</string><string>txt</string><string>log</string><string>csv</string><string>toml</string>
        <string>ini</string><string>conf</string><string>env</string>
      </array>
    </dict>
    <dict>
      <key>CFBundleTypeName</key>
      <string>Folder</string>
      <key>CFBundleTypeRole</key>
      <string>Viewer</string>
      <key>LSHandlerRank</key>
      <string>Alternate</string>
      <key>LSItemContentTypes</key>
      <array>
        <string>public.folder</string>
      </array>
    </dict>
  </array>
</dict>
</plist>
PLIST
/usr/bin/sed -i '' "s/__VERSION__/$VERSION/" "$PLIST_PATH"

echo "Done."
echo "App bundle: $APP_DIR"
echo "Install (optional): cp -R \"$APP_DIR\" /Applications/"
