// What is open on each workspace, for the workspace row's app icons.
//
// The bar module ([modules/workspaces.dart]) renders this; nothing here imports
// Flutter beyond `ChangeNotifier`, so the tree walk and the identity matching
// are plain unit tests.

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:moonswing_core/app_info.dart';
import 'package:moonswing_host/config_reader.dart';
import 'package:moonswing_core/launcher/app_index.dart';
import 'package:miracle/miracle.dart';

// ---------------------------------------------------------------------------
// Config
// ---------------------------------------------------------------------------

class WorkspacesConfig {
  const WorkspacesConfig({
    this.showAppIcons = true,
    this.iconSize = 14,
    this.maxIcons = 4,
    this.flashUrgent = true,
    this.urgentFlashSeconds = 5.0,
    this.showPolicyToggle = true,
    this.showLabels = true,
    this.selectedAppsOnly = false,
  });

  /// Whether each workspace button carries the icons of the applications open on
  /// it. On by default.
  ///
  /// The buttons then size to their contents, so `_WorkspaceButton`'s square 16px
  /// box is a *minimum* rather than a fixed size.
  final bool showAppIcons;

  /// Rendered icon width/height, in logical pixels.
  final int iconSize;

  /// How many icons one button shows before collapsing the rest into a `+N`.
  /// Without a cap a workspace with a dozen windows takes the whole bar.
  final int maxIcons;

  /// Whether a workspace carrying something urgent breathes in the theme's accent
  /// until it is looked at. On by default.
  ///
  /// Costs no I/O: miracle reports urgency on the `GET_WORKSPACES` entry the
  /// button is already built from, and announces a change as a `workspace` event
  /// the row is already subscribed to. See [shouldFlashWorkspace].
  final bool flashUrgent;

  /// How long one full breath of that flash takes, in seconds.
  ///
  /// Deliberately slow: this is a bar dot reporting something that has *already*
  /// happened and stays true until the user goes and looks, so it may be on
  /// screen for minutes, and anything quick enough to read as a blink is a strobe
  /// in the corner of the eye. Clamped, because a period near zero is that strobe
  /// and one past half a minute never visibly moves.
  final double urgentFlashSeconds;

  /// Whether a workspace button's right-click menu carries the rows that switch
  /// that workspace between tiling and floating new windows. On by default.
  ///
  /// It costs nothing in the bar — the menu is only built once it is opened —
  /// and, like the urgency flash, no round-trip: miracle reports the policy on
  /// the `GET_WORKSPACES` entry the button is already built from, so the menu
  /// opens already knowing which of the two placements is checked.
  final bool showPolicyToggle;

  /// Whether each workspace's dot carries its number (or name). On by default.
  ///
  /// Off, a workspace with nothing else to show is a bare dot, and the row is
  /// read by position and by the selection alone.
  final bool showLabels;

  /// Whether only the selected workspace — the one on screen on this bar's
  /// output — shows its app icons. Off by default.
  ///
  /// The others keep their icons in the tree and fold them away, so switching
  /// workspace slides one set out as the other slides in. Nothing is read any
  /// less: the icons of every workspace are one `GET_TREE`, and the next switch
  /// needs them.
  final bool selectedAppsOnly;

  factory WorkspacesConfig.fromMap(Map<String, dynamic>? map) {
    if (map == null) return const WorkspacesConfig();
    return WorkspacesConfig(
      showAppIcons: map.boolOr('show_app_icons', true),
      iconSize: map.intOr('icon_size', 14, min: 8, max: 64),
      maxIcons: map.intOr('max_icons', 4, min: 1, max: 16),
      flashUrgent: map.boolOr('flash_urgent', true),
      urgentFlashSeconds:
          map.doubleOr('urgent_flash_seconds', 5.0, min: 1, max: 30),
      showPolicyToggle: map.boolOr('show_policy_toggle', true),
      showLabels: map.boolOr('show_labels', true),
      selectedAppsOnly: map.boolOr('selected_apps_only', false),
    );
  }
}

// ---------------------------------------------------------------------------
// The tree walk (pure)
// ---------------------------------------------------------------------------

/// The applications open on one workspace of the window tree.
///
/// Identity is carried three ways because [WorkspaceResult] — what the row
/// actually renders — spells it differently from [WorkspaceNode]: `num` and
/// `name` are both nullable there and both non-null here.
@immutable
class WorkspaceApps {
  const WorkspaceApps({
    required this.output,
    required this.num,
    required this.name,
    required this.appIds,
  });

  final String output;
  final int num;
  final String name;

  /// The distinct `app_id`s on the workspace, in tree order.
  ///
  /// Distinct rather than one per window: this is a bar dot, and two Firefox
  /// windows saying "Firefox" twice costs the width of an icon to say nothing.
  final List<String> appIds;
}

/// The `app_id` of [node], or null when it is a split container rather than a
/// window.
///
/// XWayland toplevels carry no `app_id`; `window_properties` is where their WM
/// class arrives, the same string `StartupWMClass=` names.
///
/// Deliberately not `ContainerNode.isWindow`, which the library defines as
/// `window != null` — that is the *X11* window id, so under Wayland it is null
/// for very nearly everything on screen.
String? containerAppId(ContainerNode node) =>
    _nonEmpty(node.appId) ??
    _nonEmpty(node.windowProperties.className) ??
    _nonEmpty(node.windowProperties.instance);

String? _nonEmpty(String? value) =>
    value == null || value.isEmpty ? null : value;

/// Walks a `GET_TREE` reply into one [WorkspaceApps] per workspace.
///
/// The traversal is `miracle.dart`'s own (`BaseNode.workspaces`, which is
/// `walk().whereType()`, and `descendants`, which covers tiled and floating
/// children alike), so nothing here has to know the shape of the tree.
List<WorkspaceApps> collectWorkspaceApps(BaseNode tree) => [
      for (final workspace in tree.workspaces)
        WorkspaceApps(
          output: workspace.output,
          num: workspace.num,
          name: workspace.name,
          // A set, because two Firefox windows are one icon; it is a
          // LinkedHashSet, so tree order survives.
          appIds: <String>{
            for (final node in workspace.descendants.whereType<ContainerNode>())
              ?containerAppId(node),
          }.toList(),
        ),
    ];

/// The `app_id`s on the workspace [workspace] names, or empty.
///
/// Two passes, so a name match on the right output always beats a number
/// match: miracle reports a named workspace's `num` as a placeholder, and
/// several of those on one output would otherwise collide.
List<String> appIdsForWorkspace(
  List<WorkspaceApps> apps,
  WorkspaceResult workspace,
) {
  final name = workspace.name;
  if (name != null && name.isNotEmpty) {
    for (final entry in apps) {
      if (entry.output == workspace.output && entry.name == name) {
        return entry.appIds;
      }
    }
  }
  final number = workspace.num;
  if (number != null) {
    for (final entry in apps) {
      if (entry.output == workspace.output && entry.num == number) {
        return entry.appIds;
      }
    }
  }
  return const [];
}

/// Whether the button for [workspace] should breathe in the theme's accent.
///
/// `miracle.dart` 2.1 made `WorkspaceResult.urgent` real, so this is a flag on
/// the `GET_WORKSPACES` entry the button is already built from and the flash
/// costs no round-trip. Urgency propagates up miracle's tree, so the workspace's
/// own flag answers for every window on it.
///
/// **Never the focused workspace**, one guard doing two jobs that agree: the user
/// is already looking at it, and it is the one place the flag can go stale —
/// miracle clears urgency on focus, and the `GET_WORKSPACES` that would say so is
/// still in flight on the frame the switch lands.
bool shouldFlashWorkspace(WorkspacesConfig config, WorkspaceResult workspace) =>
    config.flashUrgent && workspace.urgent && !workspace.focused;

/// How a `workspace` command names [workspace].
///
/// Its number when it has a real one, otherwise its name. miracle reports a
/// named workspace's number as the placeholder `-1`, which addresses nothing,
/// so a bare `num != null` would spell a selector no command could act on.
///
/// Null when miracle reported neither — the one workspace nothing can be sent
/// about, which is why both call sites take a nullable and go inert rather than
/// interpolating the word `null` into a command.
String? workspaceSelector(WorkspaceResult workspace) {
  final number = workspace.num;
  if (number != null && number >= 0) return number.toString();
  final name = workspace.name;
  return name != null && name.isNotEmpty ? name : null;
}

/// Which of [onOutput] — the workspaces of one output, in row order — the row
/// marks as selected, or null when it marks none.
///
/// The focused workspace when it is on this output; otherwise the one this
/// output is *showing*. `focused` is global: there is exactly one focused
/// workspace across every monitor, so a row that marked only that would show no
/// selection at all on every other monitor, and under focus-follows-mouse the
/// indicator would blink out of a bar each time the pointer crossed a seam.
/// [WorkspaceResult.visible] is what each output is showing, which is the
/// answer to "where am I" on that monitor whether it has the focus or not.
int? selectedWorkspaceIndex(List<WorkspaceResult> onOutput) {
  final focused = onOutput.indexWhere((ws) => ws.focused);
  if (focused >= 0) return focused;
  final visible = onOutput.indexWhere((ws) => ws.visible);
  return visible >= 0 ? visible : null;
}

/// Whether [workspace]'s dot shows its app icons.
///
/// Always, unless `selected_apps_only` is set — then only on the [selected]
/// one, and the others fold theirs away.
bool showsWorkspaceApps(WorkspacesConfig config, {required bool selected}) =>
    config.showAppIcons && (!config.selectedAppsOnly || selected);

/// Whether the right-click menu for [workspace] carries the tile/float rows.
///
/// **Any workspace, not just the focused one.** It used to be the focused one
/// alone, because the toggle was a glyph in the bar and five more of those are
/// five switch-workspace clicks waiting to be missed. Inside a menu that cost is
/// gone, and `workspace <n> policy` names its workspace anyway — so the row is
/// offered wherever it can be acted on, which is every workspace a selector can
/// address.
bool shouldShowPolicyToggle(
  WorkspacesConfig config,
  WorkspaceResult workspace,
) =>
    config.showPolicyToggle && workspaceSelector(workspace) != null;

/// A spelling of everything the workspace row draws, for the guard that keeps a
/// `GET_WORKSPACES` reply finding nothing new off every bar on every monitor.
///
/// The store's `_publish` rule, one level up: the row re-reads on *every*
/// workspace and output event, most of which change nothing it renders, and a
/// bar has no repaint boundary of its own — so a `setState` that redraws the
/// identical row re-records the whole panel picture and damages the whole
/// output, on each monitor.
///
/// Carries exactly the fields the row and its menu read — the label, the output
/// it is filtered onto, the focus and the `visible` flag the selection is
/// chosen by (see [selectedWorkspaceIndex]), the urgency flash and the
/// placement the menu checks — and nothing else, so a reply differing only in
/// something invisible (a rect) costs no rebuild.
String workspaceRowSignature(List<WorkspaceResult> workspaces) => workspaces
    .map((ws) => '${ws.output}\u0000${ws.num}\u0000${ws.name}'
        '\u0000${ws.focused}\u0000${ws.visible}\u0000${ws.urgent}'
        '\u0000${ws.policy}')
    .join('\u0001');

/// The same guard for the right-click menu's second page, over the fields
/// `outputMenuLabel` and its filter read.
String outputMenuSignature(List<OutputResult> outputs) => outputs
    .map((output) => '${output.name}\u0000${output.make}'
        '\u0000${output.model}\u0000${output.active}')
    .join('\u0001');

// ---------------------------------------------------------------------------
// Store
// ---------------------------------------------------------------------------

/// What [WorkspaceAppsStore] needs from a Miracle connection, behind a seam a
/// test can satisfy without a socket.
///
/// [token] is the identity the store compares on, because a [MiracleConnection]
/// is single-use and every reconnect hands the bars a different instance.
@immutable
class WorkspaceTreeSource {
  const WorkspaceTreeSource({
    required this.token,
    required this.getTree,
    required this.events,
  });

  factory WorkspaceTreeSource.of(MiracleConnection connection) =>
      WorkspaceTreeSource(
        token: connection,
        getTree: connection.getTree,
        // MiracleConnection *is* the event stream.
        events: connection,
      );

  final Object token;
  final Future<BaseNode> Function() getTree;
  final Stream<Event> events;
}

/// Whether [event] can have changed which applications are on which workspace.
///
/// The filter is the point of the event-driven design rather than an optimisation
/// on top: `window` fires on every focus change, so an unfiltered listener would
/// re-read the whole tree on each alt-tab — and, since miracle.dart 2.1, on every
/// urgency hint raised or cleared anywhere, which moves no window. Both switches
/// are exhaustive, so a change miracle.dart grows later forces a decision here.
@visibleForTesting
bool wakesWorkspaceApps(Event event) => switch (event) {
      WorkspaceEvent(:final change) => switch (change) {
          // A workspace being created, emptied, renamed, moved to another
          // output, or reloaded.
          WorkspaceChange.init ||
          WorkspaceChange.empty ||
          WorkspaceChange.move ||
          WorkspaceChange.rename ||
          WorkspaceChange.reload =>
            true,
          // `focused`'s exclusion three arms down, and the load-bearing one on
          // *this* event: switching workspace moves no window between
          // workspaces, and under focus-follows-mouse every pass of the pointer
          // across the seam between two monitors is one of these. A `GET_TREE`
          // per crossing is the whole window tree fetched, decoded and walked on
          // the UI isolate for icons that cannot have changed — which is exactly
          // what the row's own re-read then finds, since the signature it
          // publishes carries no focus in it.
          //
          // Neither case where the *set* of workspaces moves is lost with it:
          // switching to a workspace that did not exist yet emits `init` first,
          // and the one left behind empty emits `empty`.
          WorkspaceChange.focus => false,
          // miracle.dart 2.1's other new arm, and the `focused` exclusion's
          // twin: miracle sends this alongside the window event so a bar watching
          // workspaces sees urgency without walking the tree — which is what the
          // row does, off `GET_WORKSPACES`. Waking here would be a whole
          // `GET_TREE` per notification, for icons that cannot have moved.
          WorkspaceChange.urgent => false,
          WorkspaceChange.unknown => true,
        },
      // miracle never says *which* output changed, and a removed one has its
      // workspaces re-homed onto another with no workspace event of its own —
      // which is exactly what `MiracleManager.outputsRevision` used to stand in
      // for, back when this event could not be decoded.
      OutputEvent() => true,
      WindowEvent(:final change) => switch (change) {
          WindowChange.created ||
          WindowChange.closed ||
          WindowChange.moved =>
            true,
          // None of these move a window between workspaces, and `focused`
          // alone fires on every alt-tab. `urgent` is miracle.dart 2.1's
          // addition and belongs with them for the same reason: a window
          // asking to be looked at has not gone anywhere, and the flash reads
          // the flag off `GET_WORKSPACES` rather than out of the tree.
          WindowChange.focused ||
          WindowChange.fullscreenMode ||
          WindowChange.floating ||
          WindowChange.marked ||
          WindowChange.urgent =>
            false,
          // A change this package does not model yet: re-read rather than go
          // quietly stale.
          WindowChange.unknown => true,
        },
      _ => false,
    };

/// The window tree reduced to "which applications are on which workspace", for
/// every bar on the machine.
///
/// The singleton-`ChangeNotifier` shape, with `SystemStatsStore`'s lease rule:
/// the `GET_TREE` round-trip runs only while at least one workspace row is on
/// screen *and* has its icons switched on.
///
/// **It is driven by events, never by a timer.** miracle.dart 2.0 decodes
/// `window` and `output` events; before it, every type but `workspace` threw from
/// inside the socket's own data handler, which is why this store polled.
/// [wakesWorkspaceApps] is the filter.
///
/// Three things a change here has to keep true:
///
/// - **A fetch that arrives mid-flight is coalesced, not dropped.** With no timer
///   behind this, a discarded refetch leaves the row stale until the next
///   unrelated event.
/// - **A read that finds nothing new must not notify**, or every bar on every
///   monitor re-lays to redraw identical icons. [_publish] compares a signature.
/// - **A tree that will not parse costs the icons, never the row.** The workspace
///   buttons must still render and still switch.
class WorkspaceAppsStore extends ChangeNotifier {
  WorkspaceAppsStore._();

  static final WorkspaceAppsStore instance = WorkspaceAppsStore._();

  @visibleForTesting
  factory WorkspaceAppsStore.forTesting() => WorkspaceAppsStore._();

  WorkspaceTreeSource? _source;
  StreamSubscription<Event>? _events;
  int _leases = 0;

  /// A `GET_TREE` is a socket round-trip; a request that lands while one is
  /// still in flight sets [_fetchQueued] rather than starting a second.
  bool _fetchInFlight = false;
  bool _fetchQueued = false;

  List<WorkspaceApps> _apps = const [];
  String _signature = '';

  final _AppIconCache _icons = _AppIconCache();

  /// Whether anything is holding a lease — the bar reads this to tell "no
  /// windows" from "not asked yet".
  bool get active => _leases > 0;

  List<WorkspaceApps> get apps => _apps;

  /// The `app_id`s on [workspace], or empty.
  List<String> appIdsFor(WorkspaceResult workspace) =>
      appIdsForWorkspace(_apps, workspace);

  /// How [appId] should be drawn. Memoised, because this runs per icon per
  /// build and each miss is a GIO lookup.
  WorkspaceAppIcon iconFor(String appId) => _icons.lookup(appId);

  /// Points the store at the shell's current Miracle connection, or at nothing.
  void attach(MiracleConnection? connection) => attachSource(
      connection == null ? null : WorkspaceTreeSource.of(connection));

  @visibleForTesting
  void attachSource(WorkspaceTreeSource? source) {
    if (identical(source?.token, _source?.token)) return;

    _events?.cancel();
    _events = null;
    _source = source;
    // Cleared without notifying: `attachSource` is reached from the module's
    // `didChangeDependencies`, which runs during build, and a notify from
    // there is a `setState` in the build phase.
    _apps = const [];
    _signature = '';

    if (source == null) return;
    _events = source.events.listen(
      (event) {
        if (wakesWorkspaceApps(event)) unawaited(_fetch());
      },
      // miracle.dart 2.0 reports an undecodable payload as a stream error
      // rather than killing the stream; an event we cannot read is one refetch
      // we do not make, and nothing more.
      onError: (Object error) =>
          debugPrint('workspaces: undecodable IPC event: $error'),
    );
    if (_leases > 0) unawaited(_fetch());
  }

  /// Takes a lease. The first one reads immediately, so a bar never waits for
  /// the user to move a window before its icons appear.
  void acquire() {
    _leases++;
    if (_leases == 1) {
      AppIndex.instance.addListener(_onApplicationsChanged);
      unawaited(_fetch());
    }
  }

  void release() {
    if (_leases > 0) _leases--;
    if (_leases == 0) AppIndex.instance.removeListener(_onApplicationsChanged);
  }

  /// An install or a removal can change what an `app_id` resolves to, and the
  /// cache is keyed on the `app_id` alone. So can the index's *first* build:
  /// it lands last of the start-up services, after the row has drawn, and an
  /// `app_id` that only the index can place — a snap's `firefox` against its
  /// `firefox_firefox.desktop` — drew its first-letter fallback until the
  /// window set next changed. Hence the notify, but only when something the
  /// row has drawn now resolves differently.
  void _onApplicationsChanged() {
    if (_icons.refresh()) notifyListeners();
  }

  Future<void> _fetch() async {
    if (_fetchInFlight) {
      _fetchQueued = true;
      return;
    }
    _fetchInFlight = true;
    try {
      do {
        _fetchQueued = false;
        final source = _source;
        // The lease is checked *before* the round-trip as well as after it: the
        // event listener is attached whether or not anybody is drawing icons,
        // and a shell with `show_app_icons = false` must open no GET_TREE.
        if (source == null || _leases == 0) return;
        try {
          final tree = await source.getTree();
          // A release, or a reconnect, can land while the round-trip is in
          // flight.
          if (_leases == 0 || !identical(_source?.token, source.token)) return;
          _publish(collectWorkspaceApps(tree));
        } catch (error) {
          debugPrint('workspaces: could not read the window tree: $error');
        }
      } while (_fetchQueued);
    } finally {
      _fetchInFlight = false;
      _fetchQueued = false;
    }
  }

  void _publish(List<WorkspaceApps> apps) {
    final signature = apps
        .map((a) => '${a.output}\u0000${a.num}\u0000${a.name}'
            '\u0000${a.appIds.join('\u0001')}')
        .join('\u0002');
    if (signature == _signature) return;
    _signature = signature;
    _apps = apps;
    notifyListeners();
  }

  @override
  void dispose() {
    _events?.cancel();
    if (_leases > 0) AppIndex.instance.removeListener(_onApplicationsChanged);
    _leases = 0;
    super.dispose();
  }
}

// ---------------------------------------------------------------------------
// app_id -> icon
// ---------------------------------------------------------------------------

/// How one `app_id` is drawn: a GIO icon name for [AppIconImage], and the
/// display name behind its first-letter fallback.
@immutable
class WorkspaceAppIcon {
  const WorkspaceAppIcon({required this.iconName, required this.name});

  final String iconName;
  final String name;

  @override
  bool operator ==(Object other) =>
      other is WorkspaceAppIcon &&
      other.iconName == iconName &&
      other.name == name;

  @override
  int get hashCode => Object.hash(iconName, name);
}

/// Resolves compositor `app_id`s to installed applications, once each.
///
/// Deliberately keeps *strings*, never the [AppEntry] they came from: an entry
/// out of [AppIndex] holds a `GAppInfo*` the index unrefs on its next rebuild,
/// and one out of [loadAppById] is ours to dispose. Copying the two fields the
/// row draws makes both lifetimes somebody else's problem.
class _AppIconCache {
  final Map<String, WorkspaceAppIcon> _entries = {};

  /// Re-resolves every `app_id` already asked about, and says whether any of
  /// them now draws differently.
  bool refresh() {
    final before = Map.of(_entries);
    _entries.clear();
    var changed = false;
    for (final MapEntry(:key, :value) in before.entries) {
      if (lookup(key) != value) changed = true;
    }
    return changed;
  }

  WorkspaceAppIcon lookup(String appId) =>
      _entries[appId] ??= _resolve(appId);

  WorkspaceAppIcon _resolve(String appId) {
    // A Wayland `app_id` is usually the desktop-file id verbatim, and often
    // differs only in case.
    final direct = _byDesktopId(appId) ??
        (appId == appId.toLowerCase() ? null : _byDesktopId(appId.toLowerCase()));
    if (direct != null) return direct;

    final indexed = _byIndex(appId);
    if (indexed != null) return indexed;

    // Unresolved is not the same as unrenderable: icon themes name a great
    // many icons exactly as the app_id, so hand it to XdgIcon anyway and let
    // AppIconImage's first-letter fallback answer if it is not there either.
    return WorkspaceAppIcon(iconName: appId, name: appId);
  }

  WorkspaceAppIcon? _byDesktopId(String id) {
    try {
      final entry = loadAppById(id);
      if (entry == null) return null;
      final icon =
          WorkspaceAppIcon(iconName: entry.iconName, name: entry.name);
      // Read and released in the same breath — nothing outlives this call.
      disposeAppEntries([entry]);
      return icon;
    } catch (_) {
      // No GLib in this process (flutter_tester links none).
      return null;
    }
  }

  WorkspaceAppIcon? _byIndex(String appId) {
    try {
      final entry = entryForAppId(appId, AppIndex.instance.apps);
      if (entry == null) return null;
      return WorkspaceAppIcon(iconName: entry.iconName, name: entry.name);
    } catch (_) {
      // Same as above: an index that could not be built is simply empty.
      return null;
    }
  }

}

/// The installed application a window's `app_id` belongs to, from [apps], or
/// null when nothing claims it.
///
/// Ranked, because the looser spellings collide: `StartupWMClass=` is the entry
/// declaring this very mapping, so it wins outright; then the desktop id itself,
/// or its last reverse-DNS segment (`org.gnome.Nautilus` → `nautilus`); then a
/// snap's. snapd names every desktop file `<snap>_<app>.desktop` while the
/// window is usually just `<app>` — Firefox's is `firefox_firefox`, its window
/// `firefox` — so the app half is tried before the snap half, which every app
/// in a multi-app snap shares (`firefox_geckodriver` must not draw Firefox's
/// window just because it sorts first).
AppEntry? entryForAppId(String appId, Iterable<AppEntry> apps) {
  final wanted = appId.toLowerCase();
  if (wanted.isEmpty) return null;
  final tail = _lastSegment(wanted);
  AppEntry? byId, byAppHalf, bySnapHalf;
  for (final entry in apps) {
    if (entry.startupWmClass.isNotEmpty &&
        entry.startupWmClass.toLowerCase() == wanted) {
      return entry;
    }
    final id = entry.id.toLowerCase();
    if (byId == null && (id == wanted || _lastSegment(id) == tail)) {
      byId = entry;
      continue;
    }
    final underscore = id.indexOf('_');
    if (underscore <= 0 || underscore == id.length - 1) continue;
    final snap = id.substring(0, underscore);
    final app = id.substring(underscore + 1);
    if (byAppHalf == null && (app == wanted || _lastSegment(app) == tail)) {
      byAppHalf = entry;
    } else if (bySnapHalf == null && snap == wanted) {
      bySnapHalf = entry;
    }
  }
  return byId ?? byAppHalf ?? bySnapHalf;
}

/// `org.gnome.nautilus` -> `nautilus`; anything undotted is its own tail.
String _lastSegment(String id) {
  final dot = id.lastIndexOf('.');
  return dot < 0 || dot == id.length - 1 ? id : id.substring(dot + 1);
}
