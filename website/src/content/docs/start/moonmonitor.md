---
title: Moonmonitor
description: The machine's CPU, memory, network, disks and every running process, as an app of its own.
sidebar:
  order: 7
---

Moonmonitor is the overview's **Monitor** tab in a window of its own: CPU with every core,
memory and swap, load, temperature, network throughput and disk usage on the **Overview**, and
every running process on **Processes** — sort by any column, filter by name, command or PID,
click a row for its details, and quit one from its row. The shell does not have to be running.

## Install and run

It comes with the [snap](../install/): start **Moonmonitor** from your launcher, or run
`moonmonitor` (`moonswing.moonmonitor` if the install script could not add the alias).

From source, `make install` installs it beside the shell (see [Build from source](../build/));
on its own:

```sh
make install-moonmonitor
```

## What it shares with the shell

- **The settings**: [`[modules.system_monitor]`](../../configuration/modules/system-monitor/)
  in `~/.config/moonswing/config.toml` — how often it reads, the temperature unit, how CPU is
  counted, whether kernel threads are listed and whether quitting a process asks first. Edit
  them in Settings › Shell › Modules, or in the file; Moonmonitor follows the file as it changes.
- **The theme.** Moonmonitor is drawn in your active Moonswing theme, and follows a theme switch.
