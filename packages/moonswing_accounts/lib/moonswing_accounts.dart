/// The accounts every Moonswing app shares: GitHub and GitLab, signed in once
/// and read by the shell, Moonlab and any other client alike.
///
/// The credentials are files in the XDG state directory
/// (`~/.local/state/moonswing/`), private to the user; each account store reads
/// them, writes them atomically and — once an app calls `watch()` — follows
/// them, so a sign-in or sign-out in one app is one in all of them.
library;

export 'account_cards.dart';
export 'brand_marks.dart';
export 'github_account_store.dart';
export 'github_api.dart';
export 'github_link_chip.dart';
export 'github_link_store.dart';
export 'github_links.dart';
export 'github_token_store.dart';
export 'gitlab_account_store.dart';
export 'gitlab_api.dart';
export 'gitlab_token_store.dart';
export 'open.dart';
export 'src/credential_file.dart' show moonswingStateDirectory;
