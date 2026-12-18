---
title: Moonlab
description: Everything waiting on you across GitHub and GitLab, sharing its accounts with the shell.
sidebar:
  order: 6
---

Moonlab is the code dashboard: review requests, your open pull and merge requests, issues
assigned to you, your inbox, and what you shipped, with anything left too long called stale.
The shell does not have to be running. The mouse's back and forward buttons step between its
pages.

## Install and run

It comes with the [snap](../install/): start **Moonlab** from your launcher, or run
`moonlab` (`moonswing.moonlab` if the install script could not add the alias).

From source, `make install` installs it beside the shell (see [Build from source](../build/));
on its own:

```sh
make install-moonlab
```

## Accounts

GitHub and GitLab are linked once for every Moonswing app. Sign in under Moonlab's
**Accounts** page or under Settings › **Accounts** — it is the same sign-in, and signing
out of one signs out of both. The tokens are kept in `~/.local/state/moonswing/`, readable
only by you.

## What it shares with the shell

- **The accounts**, as above.
- **The settings**: `[code]` (when things go stale) and `[modules.github]` (what the GitHub
  inbox lists) in `~/.config/moonswing/config.toml`. Edit them under Settings › Shell › Code
  Dashboard, or in the file; Moonlab follows the file as it changes. Its sliders button opens
  Settings when the shell is running.
- **The theme.** Moonlab is drawn in your active Moonswing theme, and follows a theme switch.
