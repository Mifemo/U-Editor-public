# Quick Setup

## 1) Prerequisites

- macOS 26+ and Xcode 26+
- Xcode with Swift 5.9+ toolchain
- Git

## 2) Get dependencies and build

```bash
cd /path/to/U-Editor
swift build
```

## 3) Run tests

```bash
swift test
```

## 4) Start CLI

```bash
swift run U-Editor-CLI --help
```

## 5) Open in Xcode (optional)

Open `U-Editor.xcodeproj` and select the U-Editor scheme.

## 6) Build a standalone macOS app bundle

If you want to launch U-Editor from Finder/Applications without keeping a terminal open:

```bash
cd /path/to/U-Editor
./Scripts/build-macos-app.sh
cp -R .build/App/U-Editor.app /Applications/
open /Applications/U-Editor.app
```

## Troubleshooting

If package resolution fails with a Git "safe.bareRepository" error, adjust Git safe repository configuration in your local environment and retry.
