#!/usr/bin/env bash
# Shoots the website's screenshots and demo video: Moonswing in miracle-wm,
# once per site theme, written to website/public/media/.
#
#   tool/website_media/capture.sh SNAP_DIR [dark|light ...]
#
# SHOTS=stills or SHOTS=video reshoots only that half; MEDIA_OUT and WORK_DIR
# move the output and the scratch directory.
#
# SNAP_DIR is an unpacked Moonswing snap (`unsquashfs -d DIR moonswing.snap`).
# Run it on a machine that has miracle-wm, sway, grim, wf-recorder, ffmpeg,
# llvmpipe and a C compiler — `setup-root.sh` builds exactly that as an Ubuntu
# 26.04 root, and `shoot.sh` runs this inside it. Nothing here touches the
# user's own session: every process gets a private runtime directory and HOME.
#
# The compositors are nested because neither one alone can do it headless:
# Mir's virtual output composites only when captured, and a Flutter window waits
# on frame callbacks that therefore never come, while sway's headless output
# ticks at 60Hz but is not miracle-wm. So a headless sway is the clock and the
# camera, and miracle-wm runs fullscreen inside it on Mir's Wayland platform;
# the shell and its apps talk to miracle-wm only.
#
# What each theme shows (site theme → Moonswing theme): dark → glassy, the
# default; light → forest, whose wallpaper is daylight.
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
repo=$(cd "$here/../.." && pwd)
snap_dir=$(cd "${1:?usage: capture.sh SNAP_DIR [dark|light ...]}" && pwd)
shift
if [ $# -gt 0 ]; then variants=("$@"); else variants=(dark light); fi
out=${MEDIA_OUT:-$repo/website/public/media}
work=${WORK_DIR:-$(mktemp -d /tmp/moonswing-media.XXXXXX)}
mkdir -p "$out/apps" "$work"
W=1920 H=1080

log() { printf '\033[1;34m[media]\033[0m %s\n' "$*" >&2; }

theme_for() { case $1 in dark) echo glassy ;; light) echo forest ;; esac; }

# --- the input helper -------------------------------------------------------

build_input() {
  local b=$work/input-build
  mkdir -p "$b"
  for p in wlr-virtual-pointer-unstable-v1 virtual-keyboard-unstable-v1; do
    wayland-scanner client-header "$here/$p.xml" "$b/$p-client-protocol.h"
    wayland-scanner private-code "$here/$p.xml" "$b/$p-protocol.c"
  done
  cc -O2 -Wall -I"$b" -o "$work/input" "$here/input.c" "$b"/*-protocol.c \
    -lwayland-client -lxkbcommon -lm
}

# --- one session: sway → miracle-wm → moonswing -----------------------------

pids=()
stop_session() {
  { exec 8<&- 9>&-; } 2>/dev/null || true
  # Last started, first stopped, each waited for: miracle-wm aborts if the
  # sway it is nested in goes first.
  local i p n
  for ((i = ${#pids[@]} - 1; i >= 0; i--)); do
    p=${pids[i]}
    kill "$p" 2>/dev/null || continue
    for n in $(seq 30); do kill -0 "$p" 2>/dev/null || break; sleep 0.1; done
    kill -9 "$p" 2>/dev/null || true
    wait "$p" 2>/dev/null || true
  done
  pids=()
}
trap stop_session EXIT

wait_for() { # FILE SECONDS
  for _ in $(seq $(($2 * 10))); do [ -e "$1" ] && return 0; sleep 0.1; done
  log "timed out waiting for $1"; return 1
}

start_session() { # VARIANT
  local v=$1 s=$work/$1
  rm -rf "$s"
  mkdir -p "$s/host" "$s/run" "$s/home"
  chmod 700 "$s/host" "$s/run"

  # The camera: a headless sway whose one window is miracle-wm, fullscreen.
  cat >"$s/sway.conf" <<EOF
output HEADLESS-1 mode ${W}x${H}@60Hz scale 1
default_border none
xwayland disable
for_window [app_id=".*"] fullscreen enable
EOF
  env -i PATH="$PATH" XDG_RUNTIME_DIR="$s/host" HOME="$s/home" \
    WLR_BACKENDS=headless WLR_RENDERER=pixman WLR_LIBINPUT_NO_DEVICES=1 \
    sway -c "$s/sway.conf" >"$s/sway.log" 2>&1 &
  pids+=($!)
  wait_for "$s/host/wayland-1" 10

  # Everything below sees only this.
  export XDG_RUNTIME_DIR=$s/run HOME=$s/home LANG=C.UTF-8
  export XDG_CONFIG_HOME=$HOME/.config XDG_DATA_HOME=$HOME/.local/share
  export XDG_STATE_HOME=$HOME/.local/state XDG_CACHE_HOME=$HOME/.cache
  export LIBGL_ALWAYS_SOFTWARE=1 XCURSOR_THEME=Adwaita XCURSOR_SIZE=24
  export GTK_THEME=Adwaita:dark NO_AT_BRIDGE=1
  export DBUS_SESSION_BUS_ADDRESS=unix:path=$s/run/bus
  unset WAYLAND_DISPLAY SWAYSOCK MIRACLESOCK DISPLAY
  host_display=$s/host/wayland-1

  dbus-daemon --session --address="$DBUS_SESSION_BUS_ADDRESS" --nofork --nopidfile \
    >"$s/dbus.log" 2>&1 &
  pids+=($!)
  wait_for "$s/run/bus" 10

  seed_home "$v"

  miracle-wm --platform-display-libs mir:wayland --wayland-host "$host_display" \
    --platform-rendering-libs mir:egl-generic --enable-x11=false --cursor software \
    >"$s/miracle.log" 2>&1 &
  pids+=($!)
  wait_for "$s/run/wayland-0" 15
  export WAYLAND_DISPLAY=wayland-0
  sleep 1
  export MIRACLESOCK=$(ls "$s"/run/miracle-wm-ipc.*.sock | head -1)

  start_shell
  start_input
}

start_shell() {
  local s=$XDG_RUNTIME_DIR/..
  # The snap's own launcher, as snapd would run it — and a `snap` on PATH that
  # does what `snap run moonswing.<app>` does, so the shell's own way of
  # starting an app (lib/moonswing_apps.dart) is the one exercised.
  mkdir -p "$work/bin"
  cat >"$work/bin/snap" <<'EOF'
#!/bin/sh
[ "$1" = run ] || { echo "snap stand-in: only 'run'" >&2; exit 1; }
shift
while [ "${1#-}" != "$1" ]; do shift; done
app=${1#*.}; [ "$app" = "$1" ] && app=moonswing; shift
L=$SNAP/usr/lib/x86_64-linux-gnu
case $app in
  moonswing) LD=$L:$L/blas:$L/lapack:$L/pulseaudio:$SNAP/lib ;;
  moonsettings|mooncal) LD=$SNAP/$app/lib:$L:$L/blas:$L/lapack:$L/pulseaudio ;;
  moonfile) LD= ;;
  *) LD=$SNAP/$app/lib:$L ;;
esac
export LD_LIBRARY_PATH=$LD
exec sh "$SNAP/bin/$app" "$@"
EOF
  chmod +x "$work/bin/snap"
  export PATH=$work/bin:$PATH
  export SNAP=$snap_dir SNAP_NAME=moonswing SNAP_INSTANCE_NAME=moonswing SNAP_REVISION=media
  export SNAP_USER_COMMON=$HOME/snap/moonswing/common
  export XDG_CURRENT_DESKTOP=miracle-wm:mir XDG_SESSION_TYPE=wayland GDK_BACKEND=wayland
  mkdir -p "$SNAP_USER_COMMON"
  snap run moonswing >"$XDG_RUNTIME_DIR/../shell.log" 2>&1 &
  pids+=($!)
  for _ in $(seq 100); do ctl GetStatus >/dev/null 2>&1 && break; sleep 0.3; done
  ctl GetStatus >/dev/null
  sleep 6 # the first frames of every surface, the app index, the wallpaper
}

start_input() {
  local s=$XDG_RUNTIME_DIR
  rm -f "$s/in" "$s/out"
  mkfifo "$s/in" "$s/out"
  "$work/input" <"$s/in" >"$s/out" 2>"$s/../input.log" &
  pids+=($!)
  exec 9>"$s/in" 8<"$s/out"
}

# One input command, waited for.
act() { echo "$*" >&9; read -r _ <&8; }

ctl() { # METHOD [ARGS...]
  local m=$1; shift
  gdbus call --session --dest org.moonswing.Shell --object-path /org/moonswing/Shell \
    --method "org.moonswing.Shell1.$m" "$@"
}
wm() { miraclemsg "$@" >/dev/null; }

shot() { # NAME [GEOMETRY]
  if [ -n "${2:-}" ]; then
    WAYLAND_DISPLAY=$host_display grim -g "$2" "$1"
  else
    WAYLAND_DISPLAY=$host_display grim "$1"
  fi
}

# Waits (up to a minute) until GEOMETRY has held still for a second.
wait_drawn() { # GEOMETRY
  local a="$work/drawn-a.png" b="$work/drawn-b.png" i
  for i in $(seq 60); do
    shot "$a" "$1"; sleep 1; shot "$b" "$1"
    if cmp -s "$a" "$b"; then return; fi
  done
  log "warning: $1 never settled"
}

# The focused window's rectangle in grim's "x,y wxh", from miracle's tree,
# inside the focus border miracle draws round it (2px, and a pixel of blend).
focused_rect() {
  miraclemsg -t get_tree | jq -r '[.. | objects | select(.focused? == true and .type? == "con")][0].rect
    | "\(.x + 3),\(.y + 3) \(.width - 6)x\(.height - 6)"'
}

# Every notification off the screen and out of the list, so none sits over a
# shot it is not about.
clear_notifications() {
  local id
  for id in $(ctl ListNotifications | grep -o 'uint32 [0-9]*' | cut -d' ' -f2); do
    ctl DismissNotification "$id" >/dev/null || true
  done
}

# --- what the session holds -------------------------------------------------

seed_home() { # VARIANT
  local theme
  theme=$(theme_for "$1")
  mkdir -p "$HOME"/{Documents,Downloads,Music,Pictures,Projects/moonswing,Videos,Desktop}
  mkdir -p "$XDG_DATA_HOME/applications" "$XDG_DATA_HOME/moonswing/calendars"
  cp "$repo"/assets/wallpaper-{forest,winter,midnight,autumn}.jpg "$HOME/Pictures/"
  printf '# Moonswing\n\nA Flutter desktop shell.\n' >"$HOME/Projects/moonswing/README.md"
  printf 'Agenda\n- Release notes\n- Theme review\n' >"$HOME/Documents/meeting-notes.md"
  : >"$HOME/Documents/budget-2027.ods"
  : >"$HOME/Downloads/miracle-wm.snap"

  # The apps, as the snap's own desktop entries name them, with `snap run`.
  for f in "$snap_dir"/meta/gui/*.desktop; do
    local app
    app=$(basename "$f" .desktop)
    sed -e "s|^Exec=.*|Exec=snap run moonswing.$app|" -e "s|\${SNAP}|$snap_dir|g" \
      "$f" >"$XDG_DATA_HOME/applications/moonswing_$app.desktop"
  done

  # This week's meetings, as an iCalendar file.
  local ics=$XDG_DATA_HOME/moonswing/calendars/work.ics d
  {
    echo "BEGIN:VCALENDAR"; echo "VERSION:2.0"; echo "PRODID:-//moonswing//media//EN"
    local n=0
    event() { # DAY-OFFSET START END SUMMARY [RRULE]
      d=$(date -d "today $1 days" +%Y%m%d)
      n=$((n + 1))
      echo "BEGIN:VEVENT"; echo "UID:media-$n@moonswing"; echo "DTSTAMP:$(date -u +%Y%m%dT%H%M%SZ)"
      echo "DTSTART:${d}T$2"; echo "DTEND:${d}T$3"; echo "SUMMARY:$4"
      [ -n "${5:-}" ] && echo "RRULE:$5"
      echo "END:VEVENT"
    }
    event -10 093000 094500 "Standup" "FREQ=WEEKLY;BYDAY=MO,TU,WE,TH,FR;COUNT=40"
    event 0 140000 150000 "Theme review"
    event 1 110000 120000 "Design sync"
    event 2 160000 170000 "Release planning"
    event 3 120000 130000 "Lunch with Ada"
    event -2 150000 160000 "Retro"
    event 6 100000 113000 "Sailing club"
    event 9 090000 170000 "Workshop: Wayland"
    event -6 130000 140000 "1:1"
    echo "END:VCALENDAR"
  } >"$ics"

  mkdir -p "$XDG_CONFIG_HOME/moonswing"
  # A config the shell would write, minus what this machine cannot show (no
  # battery, no backlight, no network for the weather), plus the apps on the
  # dock, world clocks and the calendar above.
  cat >"$XDG_CONFIG_HOME/moonswing/config.toml" <<EOF
theme = "$theme"

[panels.top]
height = 32
padding_horizontal = 8
anchor = "top"
layer = "top"

[panels.top.layout]
left = ["workspaces"]
center = ["clock"]
right = ["screenshot", "screen_recorder", "sound_control", "keyboard_layout", "system"]

[panels.bottom]
height = 32
padding_horizontal = 0
anchor = "bottom"
layer = "top"

[panels.bottom.layout]
left = ["mode", "clipboard"]
center = ["dock"]
right = ["notifications", "launcher"]

[modules.dock]
apps = ["moonswing_moonfile", "moonswing_mooncal", "moonswing_moonkan", "moonswing_moonlab", "moonswing_moonmonitor", "moonswing_moonsettings", "foot"]

[[background.entries]]
theme = true
EOF

  mkdir -p "$XDG_CONFIG_HOME/mooncal"
  cat >"$XDG_CONFIG_HOME/mooncal/config.toml" <<EOF
[calendar]
week_start = "monday"

[[calendar.world_clocks]]
zone = "Europe/London"

[[calendar.world_clocks]]
zone = "America/New_York"

[[calendar.world_clocks]]
zone = "Asia/Tokyo"

[[calendar.files]]
path = "$ics"
name = "Work"
color = "#7aa2f7"
EOF
}

seed_shell() {
  local today
  today=$(date +%Y-%m-%d)
  ctl AddTodo "Ship the website redesign" "" in_progress "$today" >/dev/null
  ctl AddTodo "Review the winter theme" "Icicles on the top bar" todo "$today" >/dev/null
  ctl AddTodo "Reply to the miracle-wm issue" "" todo "" >/dev/null
  ctl AddTodo "Record the demo video" "" todo "" >/dev/null
  ctl AddTodo "Update CONFIG.md" "" inbox "" >/dev/null
  ctl AddTodo "Try the new dock" "" inbox "" >/dev/null
  ctl AddTodo "Fix the clock popup's padding" "" finished "" >/dev/null
  ctl AddTodo "Package the nightly snap" "" finished "" >/dev/null
  ctl StartTimer 1500 "Focus" >/dev/null
  ctl StartStopwatch >/dev/null
  notify-send -a Moonfile "Copy finished" "4 wallpapers copied to Pictures"
  sleep 1
}

# Screen coordinates of what the scripts click. The bars are 32px; the top's
# right end and the bottom's ends are the panel's padding from the edge.
CLOCK="960 18"
LAUNCHER="1890 1062"
BELL="1856 1062"
CALENDAR_BUTTON="856 75"   # in the clock's popup

# --- the shots --------------------------------------------------------------

shoot_stills() { # VARIANT
  local v=$1
  clear_notifications

  # Each app alone on a workspace of its own, captured to its window.
  # Moonsettings opens on its Theme page: its first, Network, is a spinner
  # on a machine with no NetworkManager.
  local n=3 app
  for app in moonkan mooncal moonmonitor moonsettings moonfile moonlab mooncalc; do
    wm workspace $n
    if [ $app = moonsettings ]; then
      snap run moonswing.moonsettings shell Theme >/dev/null 2>&1 &
    else
      ctl OpenApp "$app" >/dev/null
    fi
    sleep 10
    # Mooncalc's field has the keyboard as it opens: a tape of the three
    # things it answers, and a calculation typed but not yet kept.
    if [ $app = mooncalc ]; then
      local line
      for line in "1920 * 1080" "ans / 1024" "5 km to mi" "255 in hex"; do
        act type "$line"
        act key Return
      done
      act type "sqrt(2) * 100"
      sleep 1
    fi
    act move 1919 540
    sleep 1
    clear_notifications
    sleep 1
    shot "$out/apps/$app-$v.png" "$(focused_rect)"
    n=$((n + 1))
  done

  # The hero: the bare desktop, the clock's popup open over it. Shot last,
  # because a theme's wallpaper fades in for a while after start-up. The
  # popup's month grid (which, unlike its timers, does not tick) is compared
  # before and after the click, the click repeated until the popup is there,
  # and the shot waits for its opening animation to finish.
  wm workspace 1
  clear_notifications
  act move 1300 640
  act glide $CLOCK 400
  local grid="640,120 260x220" before="$work/popup-before.png" after="$work/popup-after.png" try n
  # A themed popup can take seconds to appear the first time under software
  # rendering, so a click counts as missed only after 15 seconds of nothing —
  # a second click on an open popup closes it.
  local opened=
  for try in 1 2 3; do
    wait_drawn "$grid"
    shot "$before" "$grid"
    act click
    for n in $(seq 15); do
      sleep 1
      shot "$after" "$grid"
      if ! cmp -s "$before" "$after"; then opened=1; break; fi
    done
    [ -n "$opened" ] && break
    log "$v: the clock's popup did not open, clicking again"
  done
  wait_drawn "$grid"
  sleep 0.5
  shot "$out/hero-$v.png"
  act key Escape
  act glide 1300 640 300
  sleep 1
}

# A tour, recorded: the clock's popup, an app started from it, the launcher,
# the dock, notifications, workspaces and a live theme switch.
shoot_video() { # VARIANT
  local v=$1 raw=$work/$v-raw.mkv theme
  theme=$(theme_for "$v")
  # Close everything the stills left open.
  pkill -f "^$snap_dir/moon[a-z]+/moon" || true
  sleep 2
  clear_notifications
  wm workspace 1
  act move 1250 600
  sleep 2

  WAYLAND_DISPLAY=$host_display wf-recorder -y -r 30 -c libx264 \
    -p preset=ultrafast -p crf=12 -f "$raw" >"$work/$v-wfr.log" 2>&1 &
  local rec=$!
  sleep 1.5

  act glide $CLOCK 900          # the clock
  act sleep 300
  act click
  act sleep 2600
  act glide $CALENDAR_BUTTON 700 # its Calendar button
  act sleep 300
  act click
  act sleep 3500
  act glide $LAUNCHER 1000      # the launcher
  act sleep 200
  act click
  act sleep 900
  act type moon
  act sleep 1200
  act type k
  act sleep 600
  act key Return
  act sleep 3500
  wm workspace 2
  act glide 1250 600 700
  act sleep 1200
  notify-send -a Moonlab "Review requested" "Redesign the website — 3 files changed"
  act sleep 2500
  act glide $BELL 900           # the bell
  act sleep 200
  act click
  act sleep 3000
  act click
  act sleep 600
  wm workspace 1
  act glide 1300 640 800
  act sleep 1200
  ctl SetTheme midnight >/dev/null
  act sleep 2500
  ctl SetTheme dracula >/dev/null
  act sleep 2500
  ctl SetTheme "$theme" >/dev/null
  act sleep 3000

  kill -INT $rec
  wait $rec || true
  encode "$raw" "$out/demo-$v"
}

encode() { # RAW OUT-STEM
  # H.264 for every browser, at 30fps, sized for a page: the first frame is the
  # poster, so the page shows it before a byte of video has loaded.
  ffmpeg -loglevel error -y -i "$1" -vf "fps=30,scale=1600:-2:flags=lanczos,format=yuv420p" \
    -c:v libx264 -preset slow -crf 27 -movflags +faststart -an "$2.mp4"
  ffmpeg -loglevel error -y -i "$1" -vf "scale=1600:-2:flags=lanczos" -frames:v 1 \
    -q:v 3 "$2.jpg"
}

# --- main -------------------------------------------------------------------

build_input
for v in "${variants[@]}"; do
  log "$v: starting miracle-wm and Moonswing ($(theme_for "$v"))"
  start_session "$v"
  seed_shell
  if [ "${SHOTS:-all}" != video ]; then log "$v: stills"; shoot_stills "$v"; fi
  if [ "${SHOTS:-all}" != stills ]; then log "$v: video"; shoot_video "$v"; fi
  stop_session
done

# Stills as WebP: a fraction of the PNG and every current browser reads it.
for f in "$out"/hero-*.png "$out"/apps/*.png; do
  [ -e "$f" ] || continue
  ffmpeg -loglevel error -y -i "$f" -c:v libwebp -quality 88 "${f%.png}.webp" && rm "$f"
done
log "done: $out"
