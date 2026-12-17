# Moonmonitor

The machine's CPU, memory, network, disks and every running process — and what
is filling those disks.

- `lib/system/` — the model: `/proc` and `/sys` readers, the off-isolate
  process walk, `df`, the leased `SystemStatsStore` (which the shell's
  `system_monitor` bar module leases too), the killer, `[modules.system_monitor]`.
  Flutter-free below the store.
- `lib/storage/` — the Storage page's model: a disk scan over raw syscalls
  (`getdents64`, `statx`) shared between worker isolates, the tree it fills
  (typed arrays, not objects), the volumes from `mountinfo` and `statvfs`, and
  `StorageStore`. Flutter-free below the store.
- `lib/monitor/` — the monitor's widgets: `MonitorView` (the pages of the
  sidebar), the overview cards and charts, the process table, and
  `storage/` — the Storage page: its targets, summary, sunburst and lists.
- `lib/app/` + `lib/main.dart` — the standalone app: the monitor in a
  `MoonswingStandaloneApp`, `[modules.system_monitor]` read from the shell's
  `config.toml` and followed as it changes.

Everything the monitor needs from around it — theme, icons, controls, the
kill confirmation — comes from `package:moonswing_host`.

```sh
flutter run -d linux
flutter test
dart run tool/storage_scan.dart ~   # time the scan, or hold it against `du -sx`
```

See "The host interface" and "The system monitor" in the repository's
`CLAUDE.md`.
