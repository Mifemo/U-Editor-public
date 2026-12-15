# VERIFY-LINUX — Build and test the Linux GTK branch

Tags: needs-linux tier:strong (Docker Desktop on the Mac also works)   Deps: VERIFY-D   Branch: claude/kind-hamilton-qhhtfn

## Scope
Any file on claude/kind-hamilton-qhhtfn (worktree `U-Editor-linux`). Rules: docs/ARCHITECTURE.md, docs/PORT-STATUS.md.

## Do
- Build + test (from the worktree root):
  ```bash
  docker run --rm -v "$PWD":/src -w /src swift:6.2-noble bash -c "apt-get update -qq && \
    DEBIAN_FRONTEND=noninteractive apt-get install -y -qq build-essential pkg-config libcurl4-openssl-dev libxml2-dev \
    libsqlite3-dev zlib1g-dev libgtk-4-dev libadwaita-1-dev libgtksourceview-5-dev libwebkitgtk-6.0-dev \
    libvte-2.91-gtk4-dev libsecret-1-dev >/dev/null && swift build --scratch-path /tmp/b && swift test --scratch-path /tmp/b"
  ```
  On a Linux machine: install the same packages + Swift 6.2, then `swift build && swift test`.
- Fix loop from docs/TEST-PLAN.md §2. GTK calls on the main thread only, casts via `ue_as_*` in Targets/CGtk/shim.h,
  shared targets (LanguageKit/FormatKit) stay Foundation-only.
- Optional smoke run on Linux: `xvfb-run -a .build/debug/u-editor some.md`.
- Update docs/PORT-STATUS.md.

## Done when
Build and tests green; pushed to claude/kind-hamilton-qhhtfn; STATUS row → verified.
