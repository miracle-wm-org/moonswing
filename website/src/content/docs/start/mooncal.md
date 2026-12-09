---
title: Mooncal
description: The calendar, as an app of its own — every linked calendar's events and your world clocks.
sidebar:
  order: 9
---

Mooncal is the overview's **Calendar** tab in a window of its own: the month, week and day with
the events of every calendar you have switched on — Google, CalDAV and calendar files — beside
the local time and your world clocks. Click an event for its details and its **Join** button.
The shell does not have to be running.

## Install and run

It comes with the [snap](../install/): start **Mooncal** from your launcher, or run `mooncal`
(`moonswing.mooncal` if the install script could not add the alias).

From source, `make install` installs it beside the shell (see [Build from source](../build/));
on its own:

```sh
make install-mooncal
```

## Choosing what it shows

**Calendar settings**, at the top of the window, opens [Moonsettings](../moonsettings/) on
Settings › Shell › Calendar: the first day of the week, which of each account's calendars are
shown, and calendar files. Sign in to Google or a CalDAV server under Settings › Accounts. In the
shell's overview, the ⚙ beside the calendar's arrows goes to the same page.

The world clocks are edited in Mooncal itself: **+** adds one, **✕** removes it, drag to
reorder.

## What it shares with the shell

- **The settings**: [`[calendar]`](../../configuration/overlays/#calendar), `[google]` and `[caldav]`
  in `~/.config/moonswing/config.toml`. Mooncal follows the file as it changes, so a calendar
  switched on in Moonsettings or the shell appears at once, and a world clock added in either
  calendar appears in the other.
- **The accounts.** Sign in once, in the shell or Moonsettings, and Mooncal is signed in too.
- **The theme.** Mooncal is drawn in your active Moonswing theme, and follows a theme switch.
