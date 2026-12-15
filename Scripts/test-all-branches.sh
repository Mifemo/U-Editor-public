#!/usr/bin/env bash
# Updates and tests all three U-Editor branches on a Mac (macOS 26 + Xcode 26).
#
#   Scripts/test-all-branches.sh [repo-dir]        (default repo-dir: the repository this script lives in)
#
# Creates or updates three git worktrees next to the repository and builds/tests each one:
#   <repo>-macos26   claude/intelligent-edison-vuvfey   swift build + swift test (+ generator checks)
#   <repo>-monterey  claude/macos-12-monterey           swift build + swift test (12.0 deployment target)
#   <repo>-linux     claude/kind-hamilton-qhhtfn        swift build + swift test in Docker (swift:6.2-noble),
#                                                       skipped when Docker is not running
# Logs go to <repo>-logs/. The script never commits or pushes.
set -u

REPO="${1:-$(cd "$(dirname "$0")/.." && pwd)}"
REPO="$(cd "$REPO" && pwd)"
LOGS="$REPO-logs"
mkdir -p "$LOGS"
RESULTS=()

record() { RESULTS+=("$(printf '%-10s %-22s %s' "$1" "$2" "$3")"); }

# run <label> <step> <dir> <command...>: runs a command, logs it, records PASS/FAIL.
run() {
    local label="$1" step="$2" dir="$3"; shift 3
    local log="$LOGS/$label-$step.log"
    echo "==> [$label] $step  (log: $log)"
    if (cd "$dir" && "$@") >"$log" 2>&1; then
        record "$label" "$step" "PASS"
    else
        record "$label" "$step" "FAIL  → $log"
        echo "    FAILED – last lines:"; tail -n 15 "$log" | sed 's/^/    /'
    fi
}

# worktree <var> <dir> <branch>: makes sure <branch> is checked out in a worktree, fast-forwards it to origin and
# stores the worktree path in <var>. Reuses an existing checkout of the branch (also the repository itself).
worktree() {
    local var="$1" dir="$2" branch="$3" existing
    existing="$(git -C "$REPO" worktree list --porcelain | awk -v b="refs/heads/$branch" '
        /^worktree /{p=substr($0,10)} $0=="branch "b{print p; exit}')"
    if [ -n "$existing" ]; then
        dir="$existing"
        git -C "$dir" pull --ff-only --quiet origin "$branch" || echo "!! $dir: local changes or diverged; not updated"
    else
        git -C "$REPO" worktree add -B "$branch" "$dir" "origin/$branch" || { echo "worktree for $branch failed"; exit 1; }
    fi
    eval "$var=\"\$dir\""
}

echo "Repository: $REPO"
git -C "$REPO" fetch origin --prune --quiet || { echo "git fetch failed (network/auth?)"; exit 1; }

MAC=""; MONTEREY=""; LINUX=""
worktree MAC "$REPO-macos26" claude/intelligent-edison-vuvfey
worktree MONTEREY "$REPO-monterey" claude/macos-12-monterey
worktree LINUX "$REPO-linux" claude/kind-hamilton-qhhtfn
echo "macOS 26: $MAC"; echo "Monterey: $MONTEREY"; echo "Linux:    $LINUX"

# macOS 26 (integration branch of PR #13)
run macos26 gen-packs "$MAC" bash Scripts/gen-packs.sh --check
run macos26 gen-keymaps "$MAC" bash Scripts/gen-keymaps.sh --check
run macos26 gen-ts-queries "$MAC" python3 Scripts/gen-ts-queries.py --check
run macos26 build "$MAC" swift build
run macos26 test "$MAC" swift test

# macOS 12 Monterey branch (built on this Mac; the 12.0 deployment target reports availability errors)
run monterey build "$MONTEREY" swift build
run monterey test "$MONTEREY" swift test

# Linux branch (GTK) in a Linux container, if Docker is running
if command -v docker >/dev/null 2>&1 && docker info >/dev/null 2>&1; then
    PKGS="build-essential pkg-config libcurl4-openssl-dev libxml2-dev libsqlite3-dev zlib1g-dev \
libgtk-4-dev libadwaita-1-dev libgtksourceview-5-dev libwebkitgtk-6.0-dev libvte-2.91-gtk4-dev libsecret-1-dev"
    run linux build+test "$LINUX" docker run --rm -v "$LINUX":/src -w /src swift:6.2-noble bash -c \
        "apt-get update -qq && DEBIAN_FRONTEND=noninteractive apt-get install -y -qq $PKGS >/dev/null \
         && swift build --scratch-path /tmp/b && swift test --scratch-path /tmp/b"
else
    record linux build+test "SKIPPED (start Docker Desktop, or build on a Linux machine)"
fi

echo
echo "================ Summary ================"
printf '%s\n' "${RESULTS[@]}"
echo "Logs: $LOGS"
