---
title: Moonkan
description: The Moonswing todo board, which the shell reads today's cards from and keeps in sync.
sidebar:
  order: 5
---

Moonkan is the todo board: cards in five columns, standup summaries and backups (see
[Todo board](../../configuration/todo/)). **Board** in the clock's popup opens it, and that
popup lists the cards due today. The shell does not have to be running. The mouse's back and
forward buttons step between the board and the pages beside it.

## Install and run

It comes with the [snap](../install/): start **Moonkan** from your launcher, or run
`moonkan` (`moonswing.moonkan` if the install script could not add the alias).

From source, `make install` installs it beside the shell (see [Build from source](../build/));
on its own:

```sh
make install-moonkan
```

## What it shares with the shell

- **The cards**, in `~/.local/share/moonkan/notes.db`, and the backup file beside it. A card
  finished from the clock's popup is finished on the board as it is saved.
- **The theme.** Moonkan is drawn in your active Moonswing theme, and follows a theme switch.
- **Repeating cards and the morning reminder** are made once, by whichever of the two started
  first.

## What stays in the shell

- **Task-list sync.** Link a CalDAV task list under **Backups**, with an account under
  Settings › Accounts. The shell does the syncing, so linking needs it running; what you
  change with the shell stopped is sent the next time it syncs.
- **Calendar cards** come from the shell's calendar sync.
