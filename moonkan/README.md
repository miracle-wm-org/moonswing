# Moonkan

The Moonswing todo board as an app of its own — and the package the shell's
overview embeds it from.

- `lib/todo/` — the board: model, SQLite database, store, CalDAV task-list sync,
  and the board's widgets. Shared, unchanged, by both.
- `lib/app/` + `lib/main.dart` — the standalone app: the board in a
  `MoonswingStandaloneApp`, and the reminder posted through its host.

Everything the board needs from around it — theme, icons, controls, clipboard,
links, notifications — comes from `package:moonswing_host`
(`../packages/moonswing_host`): the shell's host when embedded, the standalone
host here.

```sh
flutter run -d linux
flutter test
```

Both open `~/.local/share/moonswing/notes.db` and see each other's edits as they
land. See "The host interface" and "The todo board" in the repository's
`CLAUDE.md`.
