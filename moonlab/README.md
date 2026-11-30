# Moonlab

The status of all of your code — everything waiting on you across GitHub and
GitLab — as an app of its own, and the package the shell's Code tab embeds it
from.

- `lib/code/` — the dashboard: the model, the GitHub (GraphQL) and GitLab
  (REST) reads, the store, and the dashboard's widgets. Shared, unchanged, by
  both.
- `lib/github/` — the GitHub notification inbox, which the shell's bar module
  polls too.
- `lib/app/` + `lib/main.dart` — the standalone app: the dashboard and an
  accounts page in a `MoonswingStandaloneApp`, `[code]` read from the shell's
  `config.toml`.

The accounts are `package:moonswing_accounts` (`../packages/moonswing_accounts`):
linked once for every Moonswing app, in `~/.local/state/moonswing/`, and
followed by each — sign in here or in the shell and both are signed in.
Everything else the dashboard needs from around it — theme, icons, controls —
comes from `package:moonswing_host`.

```sh
flutter run -d linux
flutter test
```

See "The host interface" and "Moonlab" in the repository's `CLAUDE.md`.
