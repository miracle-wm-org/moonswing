#!/usr/bin/env bash
# Builds the Ubuntu 26.04 root that capture.sh runs in: miracle-wm from its
# PPA (with Mir from the Mir team's), a headless sway, grim, wf-recorder,
# ffmpeg, llvmpipe and what the input helper is compiled with.
#
#   sudo tool/website_media/setup-root.sh [ROOT]      # default /srv/resolute
#
# A root rather than the host because miracle-wm is built for the newest Ubuntu
# only, and the capture must not touch the session it is run from. Needs
# debootstrap, curl and gpg, and network access to archive.ubuntu.com, ppa.launchpadcontent.net
# and keyserver.ubuntu.com. Safe to run again: it only adds what is missing.
set -euo pipefail

root=${1:-/srv/resolute}
suite=resolute
mirror=http://archive.ubuntu.com/ubuntu

# A debootstrap older than the release knows no script for it; every Ubuntu
# suite since gutsy uses gutsy's.
scripts=/usr/share/debootstrap/scripts
[ -e "$scripts/$suite" ] || ln -s gutsy "$scripts/$suite"

if [ ! -x "$root/usr/bin/apt-get" ]; then
  debootstrap --variant=minbase --components=main,universe "$suite" "$root" "$mirror"
fi

# Behind a proxy, apt inside goes through it too, trusting what the host
# trusts (a proxy that re-signs TLS needs its CA).
proxy=${https_proxy:-${HTTPS_PROXY:-}}
if [ -n "$proxy" ]; then
  cp -L /etc/ssl/certs/ca-certificates.crt "$root/usr/local/share/ca-bundle.crt"
  cat > "$root/etc/apt/apt.conf.d/99proxy" <<CONF
Acquire::http::Proxy "$proxy";
Acquire::https::Proxy "$proxy";
Acquire::https::CAInfo "/usr/local/share/ca-bundle.crt";
CONF
fi
cp -L /etc/resolv.conf "$root/etc/resolv.conf" 2>/dev/null || true

key() { # NAME FINGERPRINT
  local f="$root/etc/apt/keyrings/$1.gpg"
  [ -s "$f" ] && return
  mkdir -p "$root/etc/apt/keyrings"
  curl -fsSL "https://keyserver.ubuntu.com/pks/lookup?op=get&search=0x$2" | gpg --dearmor > "$f"
}
ppa_fingerprint() { # OWNER/NAME
  curl -fsSL "https://api.launchpad.net/1.0/~${1%%/*}/+archive/ubuntu/${1#*/}" \
    | sed -n 's/.*"signing_key_fingerprint": "\([0-9A-F]*\)".*/\1/p'
}
key miracle-wm "$(ppa_fingerprint matthew-kosarek/miracle-wm)"
key mir-team "$(ppa_fingerprint mir-team/dev)"

cat > "$root/etc/apt/sources.list.d/extra.list" <<LIST
deb $mirror $suite-updates main universe
deb [signed-by=/etc/apt/keyrings/miracle-wm.gpg] https://ppa.launchpadcontent.net/matthew-kosarek/miracle-wm/ubuntu $suite main
deb [signed-by=/etc/apt/keyrings/mir-team.gpg] https://ppa.launchpadcontent.net/mir-team/release/ubuntu $suite main
deb [signed-by=/etc/apt/keyrings/mir-team.gpg] https://ppa.launchpadcontent.net/mir-team/dev/ubuntu $suite main
LIST

chroot "$root" bash -c '
  export DEBIAN_FRONTEND=noninteractive
  apt-get update -q
  apt-get install -y -q --no-install-recommends \
    miracle-wm mir-platform-graphics-wayland mir-platform-rendering-egl-generic \
    sway grim wf-recorder ffmpeg \
    libgl1 libgl1-mesa-dri libglx-mesa0 libegl1 libegl-mesa0 libgles2 libepoxy0 \
    libgtk-3-0t64 libgtk-layer-shell0 libmpv2 libpulse0 libasound2t64 \
    libpipewire-0.3-0t64 libudev1 librsvg2-common \
    dbus dbus-x11 libglib2.0-bin libnotify-bin wl-clipboard xdg-utils foot \
    fonts-noto-core fonts-noto-color-emoji locales ca-certificates \
    gcc libc6-dev libwayland-dev libwayland-bin libxkbcommon-dev \
    python3 squashfs-tools curl
'
echo "root ready: $root"
