---
title: Build from source
description: Dependencies, Flutter setup, and installing Moonswing to a prefix.
sidebar:
  order: 2
---

## Dependencies

Ubuntu 26.04:

```sh
sudo apt install libgtk-3-dev libgtk-layer-shell-dev libasound2-dev libmpv-dev
```

Optional, loaded at run time — each feature is unavailable without its library:

| Package | Needed for |
|---|---|
| `libgtk-session-lock0`, `libpam` | the lock screen |
| `libeis1` | input capture (Deskflow, Input Leap) |
| `libnm0` | importing a VPN file (OpenVPN and PPTP also need their `NetworkManager-*` plugin) |
| `power-profiles-daemon` or `tuned-ppd` | Settings › Power modes |

## Flutter

Moonswing uses Flutter's experimental windowing API on the `master` channel:

```sh
sudo snap install flutter --classic
flutter channel master
flutter upgrade
flutter config --enable-windowing   # once per machine; the build fails without it
```

:::note[Build fails with `Type 'X' not found` in `_window.dart`?]
Flutter `master` renamed a windowing API. Bump the
[`layer_shell`](https://github.com/mattkae/layer_shell.dart) pin in `pubspec.yaml` to a
revision that builds, then apply the same rename here.
:::

## Build and install

```sh
make install                    # to ~/.local
make install PREFIX=/usr/local  # or elsewhere
```

This installs the bundle to `$PREFIX/lib/moonswing`, wallpapers to `$PREFIX/share/moonswing`,
a `moonswing` launcher to `$PREFIX/bin` (put it on your `PATH`), and registers the portal
backend. It also installs the apps that come with the shell: [Moonkan](../moonkan/), the todo
board, [Moonlab](../moonlab/), the code dashboard, [Moonmonitor](../moonmonitor/), the system
monitor, [Moonsettings](../moonsettings/), the settings, [Mooncal](../mooncal/), the calendar,
[Moonfile](../moonfile/), the file manager and file chooser, and [Mooncalc](../mooncalc/), the
calculator. To build only: `make build` (and `make build-moonkan`, `make build-moonlab`,
`make build-moonmonitor`, `make build-moonsettings`, `make build-mooncal`, `make build-moonfile`,
`make build-mooncalc`).

### Outside the prefix

**Portal backend** (`make install-portal`, run by `make install`) — installs
`moonswing.portal` under `XDG_DATA_HOME`, and a `mir-portals.conf` under `XDG_CONFIG_HOME`
unless you already have one. If you do, add:

```ini
[preferred]
org.freedesktop.impl.portal.ScreenCast=moonswing
org.freedesktop.impl.portal.InputCapture=moonswing
org.freedesktop.impl.portal.FileChooser=moonswing
```

Then `systemctl --user restart xdg-desktop-portal`. The last line makes
[Moonfile](../moonfile/) the file chooser applications are shown; leave it out to keep the one
you have.

**PAM service** — `sudo make install-pam` writes `/etc/pam.d/moonswing`. Without it the lock
screen uses the `login` service.

## Uninstall

```sh
make uninstall
sudo make uninstall-pam
```

`mir-portals.conf` is left in place.
