---
title: Moonsettings
description: Every Moonswing setting — the machine's, the shell's and its shortcuts — live in a running shell.
sidebar:
  order: 8
---

Moonsettings is every setting: Network, Bluetooth, Display, Audio, Keyboard, Shortcuts, Power,
Default Apps, Accounts, Shell, Window Manager and My Computer, with a search
(<kbd>Ctrl</kbd>+<kbd>F</kbd>). The shell opens it — **Settings…** on a bar's right-click
menu, the gear in a popup, <kbd>Super</kbd>+<kbd>S</kbd> — and does not have to be running.
The mouse's back and forward buttons go back and forward through the pages you have opened.

**Shortcuts** lists the shell's key bindings and the window manager's; click one of the
shell's and press a new combination (see
[Shortcuts](../../configuration/shortcuts/#changing-shortcuts-in-settings)).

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

The pages are `network`, `bluetooth`, `display`, `audio`, `keyboard`, `shortcuts`, `power`,
`default_apps`, `accounts`, `shell`, `miracle` (Window Manager) and `my_computer`.

## What it shares with the shell

Everything. It edits `~/.config/moonswing/config.toml`, the apps' own
(`~/.config/mooncal/config.toml`, …) and the theme files, signs in and out
of the accounts every Moonswing app uses, and talks to the same system services. A change made
in Moonsettings is live in a running shell — a new theme restyles the bars as you pick it.

The **Window Manager** page edits Miracle WM's own configuration, so it is greyed out when the
session is not Miracle WM.
