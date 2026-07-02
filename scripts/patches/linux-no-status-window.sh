#!/usr/bin/env bash
#===============================================================================
# linux-no-status-window.sh
#
# Keeps Wispr Flow's floating status/blackout BrowserWindow hidden on Linux.
#
# WHY THIS PATCH EXISTS
# ---------------------
# Wispr's status BrowserWindow is safe on macOS/Windows, but on KDE/Wayland it
# can hijack focus/input when it becomes a floating translucent overlay. The
# helper can paste into focused apps without that window, so the conservative
# Linux baseline is: no status pill, no blackout overlay, no compositor games.
#
# Usage: linux-no-status-window.sh <path-to-.webpack/main/index.js>
#===============================================================================
set -euo pipefail

BUNDLE="${1:-}"
if [[ -z "$BUNDLE" ]]; then
	BUNDLE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
	BUNDLE="$(cd "$BUNDLE/.." && pwd)/extract/app/.webpack/main/index.js"
fi

if [[ ! -f "$BUNDLE" ]]; then
	echo "ERROR: bundle not found: $BUNDLE" >&2
	exit 1
fi

LINUX_MARKER='WISPR_LINUX_NO_STATUS_WINDOW'
if grep -q "$LINUX_MARKER" "$BUNDLE"; then
	echo "Already patched ($LINUX_MARKER present in $BUNDLE) - nothing to do."
	exit 0
fi

if [[ ! -f "$BUNDLE.orig" ]]; then
	cp -p "$BUNDLE" "$BUNDLE.orig"
	echo "Backup written: $BUNDLE.orig"
fi

python3 - "$BUNDLE" "$LINUX_MARKER" <<'PY'
import io
import sys

path, marker = sys.argv[1], sys.argv[2]
with io.open(path, "r", encoding="utf-8", errors="surrogateescape") as f:
    data = f.read()

show_anchor = 'e.showInactive(),o().info("Showing status window")'
show_matches = data.count(show_anchor)
if show_matches != 1:
    sys.exit(
        f"ERROR: expected exactly 1 status show anchor, found {show_matches}. "
        "Bundle layout may have changed; re-audit module 95070."
    )

show_replacement = (
    '("linux"===process.platform?e.hide():e.showInactive())/*' + marker + '*/,'
    'o().info("Showing status window")'
)
data = data.replace(show_anchor, show_replacement, 1)

recovery_anchor = (
    'Y.isAlwaysOnTop()&&Y.isVisible()?y.H8&&'
    '(Y.setAlwaysOnTop(!0,"screen-saver"),Y.showInactive()):'
    '(o().error("Status window not visible",{customAttributes:{'
    'isAlwaysOnTop:Y.isAlwaysOnTop(),isVisible:Y.isVisible()}}),'
    'Y.setAlwaysOnTop(!0,"screen-saver"),Y.showInactive())'
)
recovery_matches = data.count(recovery_anchor)
if recovery_matches != 1:
    sys.exit(
        f"ERROR: expected exactly 1 status recovery anchor, found "
        f"{recovery_matches}. Bundle layout may have changed; re-audit "
        "startDictation status-window recovery."
    )

recovery_replacement = (
    '"linux"===process.platform?(Y.hide(),void 0):' + recovery_anchor
)
data = data.replace(recovery_anchor, recovery_replacement, 1)

blackout_anchor = (
    '),I=e,F()},U=e=>{o().info(`[Drag Overlay]: Setting drag overlay state to ${e}`)'
)
blackout_matches = data.count(blackout_anchor)
if blackout_matches != 1:
    sys.exit(
        f"ERROR: expected exactly 1 blackout state anchor, found {blackout_matches}. "
        "Bundle layout may have changed; re-audit status module 95070."
    )

blackout_replacement = (
    '),I="linux"===process.platform?!1:e,F()},'
    'U=e=>{o().info(`[Drag Overlay]: Setting drag overlay state to ${e}`)'
)
data = data.replace(blackout_anchor, blackout_replacement, 1)

with io.open(path, "w", encoding="utf-8", errors="surrogateescape") as f:
    f.write(data)
print(f"Patched: {marker} - Linux status/blackout window stays hidden.")
PY

if ! grep -q "$LINUX_MARKER" "$BUNDLE"; then
	echo "ERROR: post-patch verification failed (marker not found)." >&2
	cp -p "$BUNDLE.orig" "$BUNDLE"
	exit 1
fi

if command -v node >/dev/null; then
	if ! node --check "$BUNDLE"; then
		echo "ERROR: node --check failed on patched bundle. Restoring backup." >&2
		cp -p "$BUNDLE.orig" "$BUNDLE"
		exit 1
	fi
	echo "node --check OK"
fi

echo "OK: Linux status/blackout window disabled in $BUNDLE"
