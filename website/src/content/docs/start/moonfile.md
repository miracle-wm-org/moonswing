---
title: Moonfile
description: The file manager, and the file chooser every application is shown.
sidebar:
  order: 10
---

Moonfile is Moonswing's file manager: browse your folders, open a file with its default
application, and copy, move, rename, trash and restore. It is also the **file chooser** — the
one the shell's settings open, and the one any application gets when it asks the desktop for
a file. The shell does not have to be running to use it as a file manager.

## Install and run

It comes with the [snap](../install/): start **Moonfile** from your launcher, or run
`moonfile` (`moonswing.moonfile` if the install script could not add the alias).

From source, `make install` installs it beside the shell (see [Build from source](../build/));
on its own:

```sh
make install-moonfile
```

Name a folder to open it there: `moonfile ~/Downloads`.

## Getting around

The sidebar lists your folders, the places you pinned, the Trash, and the drives and volumes
you have mounted. The path bar's crumbs go up; click beside them, or press `Ctrl+L`, to type a
path. Type in the search field (`Ctrl+F`) to filter the folder you are in.

| Key | Does |
|---|---|
| `Enter`, double click | Open the folder, or the file with its default application |
| `Backspace`, `Alt+Up` | Up a folder |
| `Alt+Left`, `Alt+Right` | Back, forward |
| `Ctrl+C`, `Ctrl+X`, `Ctrl+V` | Copy, cut, paste |
| `F2` | Rename |
| `Delete`, `Shift+Delete` | Move to the Trash, delete for good |
| `Ctrl+Shift+N` | New folder |
| `Ctrl+H` | Show hidden files |
| `Ctrl+A` | Select everything |
| `Alt+Enter` | Properties |
| `F5`, `Ctrl+R` | Read the folder again |

Right-click a file, or the empty space in a folder, for everything else: **Copy to…** and
**Move to…**, **Duplicate**, **Copy path**, **New file**, and **Properties** — size on disk,
permissions, and whether a file may run as a program. A copy or move that would land on a file
of the same name asks whether to skip it, keep both, or replace it. Long jobs show their
progress in the status bar, where they can be stopped.

Files moved to the Trash are restored from it (**Restore**) or removed with **Empty trash**.
The grid and list views, the sort order and the pinned places are remembered.

## The file chooser

When an application asks the desktop to open or save a file, Moonswing shows Moonfile. It needs
the portal files `make install` and the snap set up; see [Build from source](../build/).

To use another chooser instead, name its backend in
`~/.config/xdg-desktop-portal/mir-portals.conf` and restart `xdg-desktop-portal`:

```ini
[preferred]
org.freedesktop.impl.portal.FileChooser=gtk
```

## From a script

`moonfile --pick` is a chooser for anything that can run a command. It prints what was chosen,
one path a line, and exits `1` if the window was closed without choosing.

```sh
moonfile --pick --title "Choose a wallpaper" --filter "Images:image/*" --filter "All files:*"
moonfile --pick --multiple ~/Downloads
moonfile --pick --directory
moonfile --pick --save --name report.pdf --folder ~/Documents
```

| Option | Does |
|---|---|
| `--multiple` | Allow more than one file |
| `--directory` | Choose a folder |
| `--save` | Ask where to save, with `--name` as the suggestion |
| `--folder DIR` | Where to start |
| `--title TEXT`, `--accept TEXT` | The window's title, and the button's label |
| `--filter "Label:pattern,…"` | A kind of file to offer: globs (`*.png`), extensions (`.png`) or MIME types (`image/*`). Repeat for more |
| `--json` | Print `{"paths": […], "filter": n}` instead |

## What it shares with the shell

- **The theme.** Moonfile is drawn in your active Moonswing theme, and follows a theme switch.
- **Your pinned places.** They are GTK's bookmarks (`~/.config/gtk-3.0/bookmarks`), so GTK's
  own file dialogs and other file managers show the same ones.
