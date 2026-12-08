---
title: Moonsettings
description: Every Moonswing setting, as an app of its own — the same pages as the shell's Settings, and live in both.
sidebar:
  order: 8
---

Moonsettings is the overview's **Settings** tab in a window of its own: Network, Bluetooth,
Display, Audio, Keyboard, Power, Default Apps, Accounts, Shell, Window Manager and My Computer,
with the same search (<kbd>Ctrl</kbd>+<kbd>F</kbd>). The shell does not have to be running.

**My Computer** says what the machine is — hardware, input devices, operating system and
desktop session. Click any value to copy it.

## Install and run

It comes with the [snap](../install/): start **Moonsettings** from your launcher, or run
`moonsettings` (`moonswing.moonsettings` if the install script could not add the alias).

From source, `make install` installs it beside the shell (see [Build from source](../build/));
on its own:

```sh
make install-moonsettings
```

Name a page to open on it:

```sh
moonsettings audio
moonsettings shell Wallpaper
moonsettings miracle "Gaps & Borders"
```

The pages are `network`, `bluetooth`, `display`, `audio`, `keyboard`, `power`,
`default_apps`, `accounts`, `shell`, `miracle` (Window Manager) and `my_computer`.

## What it shares with the shell

Everything. It edits the same `~/.config/moonswing/config.toml` and theme files, signs in and
out of the same accounts, and talks to the same system services. A change made in Moonsettings
is live in a running shell — a new theme restyles the bars as you pick it — and a change made
in the shell's Settings shows up in Moonsettings the same way.

The **Window Manager** page edits Miracle WM's own configuration, so it is greyed out when the
session is not Miracle WM.
