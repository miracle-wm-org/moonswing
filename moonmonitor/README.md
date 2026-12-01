# Moonmonitor

The machine's CPU, memory, network, disks and every running process — as an
app of its own, and the package the shell's Monitor tab embeds it from.

- `lib/system/` — the model: `/proc` and `/sys` readers, the off-isolate
  process walk, `df`, the leased `SystemStatsStore` (which the shell's
  `system_monitor` bar module leases too), the killer, `[modules.system_monitor]`.
  Flutter-free below the store.
- `lib/monitor/` — the monitor's widgets: `MonitorView` (the two pages under a
  tab strip), the overview cards and charts, the process table. Shared,
  unchanged, by both.
- `lib/app/` + `lib/main.dart` — the standalone app: the monitor in a
  `MoonswingStandaloneApp`, `[modules.system_monitor]` read from the shell's
  `config.toml` and followed as it changes.

Everything the monitor needs from around it — theme, icons, controls, the
kill confirmation — comes from `package:moonswing_host`.

```sh
flutter run -d linux
flutter test
```

See "The host interface" and "The system monitor" in the repository's
`CLAUDE.md`.
