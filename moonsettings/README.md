# Moonsettings

Every Moonswing setting — the machine's and the shell's. The shell opens it
for every settings link, and draws its own surfaces with its form controls.

- `lib/settings/` — the settings: every page, the themed form controls the
  pages (and the shell's own surfaces) are built from, the catalogue every
  field is described in, the search, and `SettingsView` — the sidebar and the
  page it selects. `shortcuts/` is the Shortcuts page: the shell's key
  bindings, rebound by a key press, and the window manager's.
- A page that asks for a file floats Moonfile's chooser
  (`package:moonfile/picker.dart`).
- `lib/app/` + `lib/main.dart` — the standalone app: `SettingsView` under a
  header with the search, in the shell's own theme; a page named on the
  command line (`moonsettings audio`, `moonsettings shell Wallpaper`).

What the pages edit is `package:moonswing_core` (`../packages/moonswing_core`):
`config.toml` and its sections, the theme, and the stores and system clients
behind each page — the shell's own, shared. This app and a running shell each
follow the other's writes, so a change made in either is live in both.

```sh
flutter run -d linux
flutter test
```

See "Moonsettings" in the repository's `CLAUDE.md`.
