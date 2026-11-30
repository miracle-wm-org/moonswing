# Moonkan

The Moonswing todo board as an app of its own — and the package the shell's
overview embeds it from.

- `lib/todo/` — the board: model, SQLite database, store, CalDAV task-list sync,
  and the board's widgets. Shared, unchanged, by both.
- `lib/host/` — the seam (`KanbanHost`): everything the board asks of what it
  runs in — palette, icons, controls, clipboard, links. The shell implements it
  in `lib/kanban/shell_kanban_host.dart`; this app in `lib/app/`.
- `lib/app/` + `lib/main.dart` — the standalone app: its host, its own controls,
  the shell's theme read from `~/.config/moonswing/`, the reminder over D-Bus.

```sh
flutter config --enable-windowing   # the shell's setup; harmless here
flutter run -d linux
flutter test
```

Both open `~/.local/share/moonswing/notes.db` and see each other's edits as they
land. See the "The todo board" section of the repository's `CLAUDE.md`.
