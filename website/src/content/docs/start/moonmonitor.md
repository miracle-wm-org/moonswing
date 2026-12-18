---
title: Moonmonitor
description: The machine's CPU, memory, network, disks, every running process, and what is filling those disks.
sidebar:
  order: 7
---

Moonmonitor is the system monitor: CPU with every core,
memory and swap, load, temperature, network throughput and disk usage on the **Overview**,
every running process on **Processes** — sort by any column, filter by name, command or PID,
click a row for its details, and quit one from its row — and what is filling your disks on
**Storage**. The shell does not have to be running. The mouse's back and forward buttons step
between the pages, and on **Storage** through the folders you have opened.

## Storage

Opening **Storage** scans your home folder; the tiles along the top scan a whole disk instead.
While a scan runs the page fills in, and **Stop** keeps what it has found.

- **The bar** is what the space is made of: videos, images, audio, documents, archives, code,
  apps and everything else.
- **Folders** is a ring chart of the folder you are in beside the list of what is in it,
  largest first. Click a folder — in the list or on the chart — to go into it; click the
  chart's centre, or the path above the list, to go back up. Pointing at a row offers to show
  it in your file manager or copy its path.
- **Largest files** is the biggest files anywhere under the scan. Click one to see its folder.

A scan stays on the disk it started on: a folder another disk is mounted on is listed and not
counted. Folders you may not read are listed too, and the summary says how many there were.
Files under 64K are counted in their folder but not listed by name.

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
