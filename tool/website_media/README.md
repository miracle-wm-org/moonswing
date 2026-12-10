# Website screenshots and video

Shoots `website/public/media/`: the landing page's hero screenshot, its demo video, and a
screenshot of each app, once in Moonswing's default theme (`-dark`, shown when the site is
dark) and once in Forest (`-light`).

Everything runs in an Ubuntu 26.04 root, since miracle-wm is built for the newest Ubuntu
only and the capture must not touch your own session:

```sh
sudo tool/website_media/setup-root.sh            # once: debootstrap + miracle-wm + tools
sudo tool/website_media/shoot.sh                 # the nightly snap, both themes
```

`shoot.sh` downloads the nightly snap, unpacks it, bind-mounts the repository into the root and
runs `capture.sh` there. `SNAP=path/to/moonswing.snap` shoots a snap of your own (a branch's
build); `SHOTS=stills` or `SHOTS=video` reshoots only that half; `dark` or `light` as arguments
reshoots one theme.

## How it works

`capture.sh` starts a headless sway as the clock and the camera, miracle-wm nested inside it on
Mir's Wayland platform, and the shell inside that, all with a private `HOME` and runtime
directory. It seeds the home with demo folders, a calendar file and a config, adds todo cards
and timers over `org.moonswing.Shell1`, then drives the session with `input.c` — a virtual
pointer and keyboard, built from the two protocol XMLs here — and `miraclemsg`. Stills are
`grim`, the video `wf-recorder`, encoded with ffmpeg.

What the video does is `shoot_video` in `capture.sh`; the stills are `shoot_stills`. Both use
fixed screen coordinates for the default bar layout the script writes, so a change to where
the clock, launcher or bell sit on the bar is a change to the constants near the top.
