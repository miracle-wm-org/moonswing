# Moonkan

The Moonswing todo board.

- `lib/todo/` — the board: model, SQLite database, store, CalDAV task-list sync,
  and the board's widgets. The shell depends on the package for the store (its
  clock popup lists today's cards) and runs the sync; it draws none of the board.
- `lib/app/` + `lib/main.dart` — the app: the board in a
  `MoonswingStandaloneApp`, the reminder posted through its host, and the
  task-list page's link to a running shell (`shell_task_list_sync.dart`).

Everything the board needs from around it — theme, icons, controls, clipboard,
links, notifications — comes from `package:moonswing_host`
(`../packages/moonswing_host`).

```sh
flutter run -d linux
flutter test
```

Both open `~/.local/share/moonkan/notes.db` and see each other's edits as they
land. See "The host interface" and "The todo board" in the repository's
`CLAUDE.md`.
