#!/usr/bin/env bash
# Reshoots the website's screenshots and video, start to finish: downloads the
# latest nightly snap, unpacks it, and runs capture.sh inside the root that
# setup-root.sh built. Writes website/public/media/.
#
#   sudo tool/website_media/shoot.sh [ROOT] [dark|light ...]
#
# SNAP=path/to/moonswing.snap uses that snap instead of downloading one, so a
# branch's own build can be shot. SHOTS=stills|video is passed through.
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
repo=$(cd "$here/../.." && pwd)
root=${1:-/srv/resolute}
shift || true

# Everything the capture needs is bind-mounted at the same path inside the
# root, so paths mean the same thing on both sides.
work=$(mktemp -d /tmp/moonswing-shoot.XXXXXX)
cleanup() {
  for m in "$work" "$repo" dev/pts dev sys proc; do
    case $m in /*) umount "$root$m" 2>/dev/null || true ;; *) umount "$root/$m" 2>/dev/null || true ;; esac
  done
  rm -rf "$work"
}
trap cleanup EXIT

snap=${SNAP:-}
if [ -z "$snap" ]; then
  # The nightly release's snap, through the API so no login is needed.
  url=$(curl -fsSL https://api.github.com/repos/miracle-wm-org/moonswing/releases/tags/nightly \
    | python3 -c 'import json,sys; print(next(a["browser_download_url"] for a in json.load(sys.stdin)["assets"] if a["name"].endswith(".snap")))')
  snap=$work/moonswing.snap
  curl -fL -o "$snap" "$url"
fi
unsquashfs -q -d "$work/snap" "$snap"

for m in proc sys dev dev/pts; do mount --bind "/$m" "$root/$m"; done
for m in "$repo" "$work"; do mkdir -p "$root$m"; mount --bind "$m" "$root$m"; done

chroot "$root" env SHOTS="${SHOTS:-all}" WORK_DIR="$work/cap" \
  bash -c 'cd "$1" && shift && tool/website_media/capture.sh "$@"' _ "$repo" "$work/snap" "$@"
