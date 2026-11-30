---
title: Moonkan
description: The Moonswing todo board as an app of its own, sharing its cards with the shell.
sidebar:
  order: 5
---

Moonkan is the todo board from the overview's **Kanban** tab, in a window of its own. It is
the same board over the same cards: move one in Moonkan and it moves on the Kanban tab, and
the other way round. The shell does not have to be running.

## Install and run

It comes with the [snap](../install/): start **Moonkan** from your launcher, or run
`moonkan` (`moonswing.moonkan` if the install script could not add the alias).

From source, `make install` installs it beside the shell (see [Build from source](../build/));
on its own:

```sh
make install-moonkan
```

## What it shares with the shell

- **The cards and notes**, in `~/.local/share/moonswing/notes.db`, and the backup file beside
  it. With both open, each shows the other's changes as they are saved.
- **The theme.** Moonkan is drawn in your active Moonswing theme, and follows a theme switch.
- **Repeating cards and the morning reminder** are made once, by whichever of the two started
  first.

## What stays in the shell

- **Task-list sync.** A CalDAV task list is linked from the Kanban tab, with an account under
  Settings › Accounts. Moonkan does not sync on its own; what you change in it is sent the next
  time the shell syncs.
- **Calendar cards** come from the shell's calendar sync.
- **GitHub links** are drawn as chips only in the shell, where the account is.
