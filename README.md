<p align="center">
  <img src="assets/moonswing-banner.svg" alt="A silhouette of someone with long hair on a swing hung from a branch, in front of a full moon" width="720">
</p>

<h1 align="center">Moonswing</h1>

<p align="center">
  A largely AI-coded, very unserious, just for fun desktop<br>
  environment for Linux, built entirely in Flutter.
</p>

<p align="center">
  <a href="https://miracle-wm-org.github.io/moonswing/"><b>Website &amp; wiki</b></a> &middot;
  <a href="https://miracle-wm-org.github.io/moonswing/start/install/">Install</a> &middot;
  <a href="https://miracle-wm-org.github.io/moonswing/configuration/">Configuration</a>
</p>

<p align="center">
  <a href="https://github.com/miracle-wm-org/moonswing/actions/workflows/sloc.yml"><img src="https://img.shields.io/endpoint?url=https%3A%2F%2Fraw.githubusercontent.com%2Fmiracle-wm-org%2Fmoonswing%2Fbadges%2Fsloc.json" alt="Source lines of code"></a>
</p>

The purpose of this project is to:

1. Stress test Flutter
2. Explore the bounds of building new desktops for Wayland
3. Experiment with new Wayland protocols, portals, and everything else
4. Have fun

**Use this project at your own risk!**

This project may be entirely unstable. The snap will be the only supported packaging
from my end. The config format is subject to change at any time.

![Moonswing demo](demo.png)
![Moonswing demo ](demo2.png)

## Install

To get the latest nightly snap (amd64):

```sh
curl -fsSL https://raw.githubusercontent.com/miracle-wm-org/moonswing/main/install.sh | sh
```

Then, in your environment of choice (miracle-wm, Miriway, Sway, etc.), run:
```sh
moonswing
```

To have miracle-wm start Moonswing with every session, add `--miracle-autostart`:

```sh
curl -fsSL https://raw.githubusercontent.com/miracle-wm-org/moonswing/main/install.sh | sh -s -- --miracle-autostart
```

This adds Moonswing to the `startup_apps` of `~/.config/miracle-wm/config.yaml`,
restarted whenever it exits and run in its own systemd scope:

```yaml
startup_apps:
  - command: /snap/bin/moonswing
    restart_on_death: true
    in_systemd_scope: true
```

An existing config is kept and the entry added to it (the original is saved
alongside as `config.yaml.<timestamp>.bak`); with no config, one is created holding
just this. If Moonswing is already a startup app there, the file is left untouched.

Re-run the same command to update. snapd will not replace the snap while Moonswing or one
of its apps is running; `--force` kills whatever is in the way first, and lists what it killed:

```sh
curl -fsSL https://raw.githubusercontent.com/miracle-wm-org/moonswing/main/install.sh | sh -s -- --force
```

To remove:

```sh
sudo snap remove moonswing
```

FYI! The snap cannot install the PAM service file for you.

- **The PAM service file.** `/etc/pam.d/moonswing` needs root, so the lock
  screen falls back to the system `login` service — it still authenticates, it
  just attributes unlock attempts to `login` in the auth logs.

## Building Locally

### Dependencies

- `libgtk3`
- `gtk-layer-shell`
- `libasound2-dev`
- `libmpv-dev`

On Ubuntu 26.04:

```sh
sudo apt install libgtk-3-dev libgtk-layer-shell-dev libasound2-dev libmpv-dev
```

You will also need Flutter:

```sh
sudo snap install flutter --classic
flutter channel master
flutter upgrade
flutter config --enable-windowing
```

Some dependencies are needed for the runtime to work properly, but they
are not necessary if you plan to to not use these features:

```sh
sudo apt install libgtk-session-lock0  # Lock screen
```

### Building

Build and install to `~/.local` (default), or to a custom prefix:

```sh
make install
make install PREFIX=/usr/local
```

Then run:

```sh
moonswing
```

Optionally, install the lock screen's PAM service file (needs root, and writes
to `/etc/pam.d` rather than the prefix):

```sh
sudo make install-pam
```

Without it the lock screen falls back to the system `login` service, which works
but attributes unlock attempts to `login` in the auth logs.

To uninstall:

```sh
make uninstall
sudo make uninstall-pam   # if you installed the PAM service file
```

## AI agents (MCP)

Moonswing ships `moonswing-mcp` (`moonswing.mcp` in the snap), a [Model Context
Protocol](https://modelcontextprotocol.io) server. Point Claude, an OpenAI model or a
local open-source model at it and ask it to arrange your windows through miracle-wm,
switch themes, add todo cards, start timers or look at your screen:

```sh
claude mcp add --scope user moonswing -- moonswing-mcp
```

Setup for Claude Code, Codex, the OpenAI Agents SDK, LM Studio, Ollama, Open WebUI and
others is on the [AI agents page](https://miracle-wm-org.github.io/moonswing/start/agents/).

## The apps

The shell is the bars, the desktop and what pops out of them. Everything that is a
workspace is an app of its own, started from the launcher, from the popup it belongs to
(the clock's opens the calendar and the board) or by name, with or without the shell
running.

## Moonkan, the todo board

The todo board is [`moonkan/`](moonkan/): cards in five columns, kept in
`~/.local/share/moonkan/notes.db`. The clock's popup lists the cards due today, and the
shell keeps the board in step with a CalDAV task list and your calendars. The snap includes
it (`moonkan`, or `moonswing.moonkan`); from source, `make install` installs it beside the
shell, or on its own:

```sh
make install-moonkan
```

See [the website](https://miracle-wm-org.github.io/moonswing/start/moonkan/) for what it
shares with the shell.

## Moonlab, the code dashboard

Everything waiting on you across GitHub and GitLab is [`moonlab/`](moonlab/). It shares the shell's
GitHub and GitLab accounts (`~/.local/state/moonswing/`): sign in in either and both are
signed in. The snap includes it (`moonlab`, or `moonswing.moonlab`); from source,
`make install` installs it beside the shell, or on its own:

```sh
make install-moonlab
```

See [the website](https://miracle-wm-org.github.io/moonswing/start/moonlab/) for what it
shares with the shell.

## Moonmonitor, the system monitor

CPU, memory, network and disks at a glance, every running process, sortable,
filterable and killable, and what is filling your disks, folder by folder, is
[`moonmonitor/`](moonmonitor/). It reads the same
`~/.config/moonmonitor/config.toml` as the shell and follows them as they change. The snap
includes it (`moonmonitor`, or `moonswing.moonmonitor`); from source, `make install` installs
it beside the shell, or on its own:

```sh
make install-moonmonitor
```

See [the website](https://miracle-wm-org.github.io/moonswing/start/moonmonitor/) for what it
shares with the shell.

## Moonsettings, the settings

Every setting — the machine's (network, Bluetooth, displays, audio, keyboard, power,
default apps, accounts) and the shell's own (panels, modules, theme, wallpaper, shortcuts,
the window manager) — is [`moonsettings/`](moonsettings/), with a search across all of
them. It edits the files the shell reads, so a change is live in a running shell; the shell
does not have to be running. The snap includes it (`moonsettings`, or
`moonswing.moonsettings`); from source, `make install` installs it beside the shell, or on
its own:

```sh
make install-moonsettings
```

Name a page to open it there: `moonsettings audio`, `moonsettings shell Wallpaper`. See
[the website](https://miracle-wm-org.github.io/moonswing/start/moonsettings/) for more.

## Mooncal, the calendar

The month, week and day with the events of every calendar you have switched on (Google,
CalDAV, calendar files), beside your world clocks, is [`mooncal/`](mooncal/). It reads the same
`~/.config/mooncal/config.toml` and accounts as the shell and follows them as they change;
its **Calendar settings** button opens Moonsettings on Settings › Shell › Calendar, where you
choose what it shows. The snap includes it (`mooncal`, or `moonswing.mooncal`); from source,
`make install` installs it beside the shell, or on its own:

```sh
make install-mooncal
```

See [the website](https://miracle-wm-org.github.io/moonswing/start/mooncal/) for more.

## Moonfile, the file manager

[`moonfile/`](moonfile/) is the file manager: browse folders, open a file with its default
application, copy, move, rename, trash and restore. It is also the file chooser — the one the
shell and Moonsettings open, and, through the shell's FileChooser portal backend, the one any
application asking the desktop for a file is shown. `moonfile --pick` is the same chooser for
a script. The snap includes it (`moonfile`, or `moonswing.moonfile`); from source,
`make install` installs it beside the shell, or on its own:

```sh
make install-moonfile
```

See [the website](https://miracle-wm-org.github.io/moonswing/start/moonfile/) for its keys and
options.

## Mooncalc, the calculator

Calculations with a tape and a keypad, plain or scientific, a quantity in every unit of its
kind, a whole number in binary, octal, decimal and hexadecimal, and a time in every form from Unix
seconds to ISO 8601, in any time zone, is [`mooncalc/`](mooncalc/). Its arithmetic
is the launcher's — the launcher answers `6*7`, `5 km to mi` and `0xff` with the same code.
The snap includes it (`mooncalc`, or `moonswing.mooncalc`); from source, `make install`
installs it beside the shell, or on its own:

```sh
make install-mooncalc
```

See [the website](https://miracle-wm-org.github.io/moonswing/start/mooncalc/) for more.

## Running in development

```sh
flutter run
```

## Documentation
The docs are very AI generated, and probably somewhat useless.

The full configuration reference is in [`CONFIG.md`](CONFIG.md), and the same content — plus
install, build and wiki pages — is published at
<https://miracle-wm-org.github.io/moonswing/>.

The site lives in [`website/`](website/) and is built with
[Astro](https://astro.build) and [Starlight](https://starlight.astro.build). To run it
locally:

```sh
cd website
npm install
npm run dev          # http://localhost:4321/moonswing/
```

Its configuration pages are generated from `CONFIG.md` and its artwork from `assets/`, so
neither is maintained twice. See [`website/README.md`](website/README.md).

## Contributing
Bug reports and feature requests are very welcome. Please make an issue on the Github
project to suggest one.

Because of how AI-coded this project is, I am not accepting pull requests on it, unless
they are for very minor bug fixes. I cannot feasibly read large pull requests and feel
satisfied that they are not malicious. As a result, any large pull request that includes
a full feature will be closed.
