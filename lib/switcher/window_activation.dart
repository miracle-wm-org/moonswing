// Switching to the window the user let go of Alt on.
//
// Two protocols, because neither can do the job alone. The compositor's
// `zwlr_foreign_toplevel_handle_v1.activate` names one window exactly, and
// focuses it when it is on screen — but miracle lets no client bring up a
// workspace nobody is looking at, and marks the window *urgent* instead. Its
// IPC can go to any workspace, but knows nothing of the handle. So
// [activateToplevel] asks the first way, and where the answer is an urgent
// container, that is miracle naming the window in its own terms: the container
// is then focused over IPC. Nothing is matched by what a window calls itself.
//
// [activateWindow] is the way for a compositor with no such protocol, and does
// match: `ext-foreign-toplevel-list-v1` says what is open and has no
// `activate`, and shares no id with miracle's tree, so the two are joined by
// `capture/toplevel_match.dart`, the matcher the window picker uses.
//
// **Why not xdg-activation-v1.** It cannot reach another client's window, by
// construction rather than by omission: `xdg_activation_v1.activate` takes a
// `wl_surface`, and a `wl_surface` is a client-side object, so a shell can only
// ever name one of its own.
//
// Everything above [activateToplevel] is pure, so it is a unit test with no
// socket.

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:miracle/miracle.dart';

import 'package:moonswing/capture/toplevel_match.dart';
import 'package:moonswing_core/modules/workspace_apps.dart' show containerAppId;
import 'package:moonswing/switcher/open_window.dart';

/// Where a window the switcher can see lives in miracle's tree.
@immutable
class WindowLocation {
  const WindowLocation({
    required this.containerId,
    required this.workspace,
    required this.workspaceFocused,
  });

  /// miracle's container id — what `[con_id=N] focus` names.
  final int containerId;

  /// How a `workspace` command names the workspace it is on, or null when
  /// miracle reported neither a usable number nor a name. Null is not a
  /// failure: it costs the hop, not the focus.
  final String? workspace;

  /// Whether that workspace is the one already being looked at, in which case
  /// there is no hop to make.
  final bool workspaceFocused;

  @override
  bool operator ==(Object other) =>
      other is WindowLocation &&
      other.containerId == containerId &&
      other.workspace == workspace &&
      other.workspaceFocused == workspaceFocused;

  @override
  int get hashCode => Object.hash(containerId, workspace, workspaceFocused);

  @override
  String toString() => 'WindowLocation($containerId, workspace: $workspace, '
      'focused: $workspaceFocused)';
}

/// How a `workspace` command names [workspace].
///
/// `workspaceSelector` in `modules/workspace_apps.dart` is the same rule
/// against miracle's `GET_WORKSPACES` reply, which spells a workspace
/// differently from the tree: there both fields are nullable and a named
/// workspace's number is the placeholder `-1`, here both are non-null and the
/// placeholder is the only thing to guard against.
String? treeWorkspaceSelector(WorkspaceNode workspace) {
  if (workspace.num >= 0) return workspace.num.toString();
  return workspace.name.isNotEmpty ? workspace.name : null;
}

/// Where in [tree] the toplevel [identifier] is, or null when no single
/// container is it.
///
/// [toplevels] is the whole foreign-toplevel list, not just the one being
/// looked for: [matchToplevel] answers a container only when exactly one
/// toplevel can be it, and it needs the others to know that. The same
/// narrowing runs the other way round here — a container whose match is
/// ambiguous is skipped rather than guessed at, and two containers resolving to
/// the one identifier is a refusal too, because switching to somebody's *other*
/// Firefox window is worse than the switcher appearing not to have worked.
WindowLocation? locateWindow(
  BaseNode tree,
  List<ToplevelDescriptor> toplevels,
  String identifier,
) {
  if (identifier.isEmpty) return null;
  WindowLocation? found;
  for (final workspace in tree.workspaces) {
    for (final node in workspace.descendants.whereType<ContainerNode>()) {
      final appId = containerAppId(node);
      if (appId == null && node.name.isEmpty) continue;
      final match = matchToplevel(
        toplevels,
        appId: appId ?? '',
        title: node.name,
      );
      if (match != identifier) continue;
      if (found != null) return null; // ambiguous — decline rather than guess
      found = WindowLocation(
        containerId: node.id,
        workspace: treeWorkspaceSelector(workspace),
        workspaceFocused: workspace.focused,
      );
    }
  }
  return found;
}

/// The commands that switch to [location], in the order they must run.
///
/// The workspace first and the window second, which is what the two halves of
/// the act actually are: miracle's `focus` selects a container, and a container
/// on a workspace nobody is looking at is a focus the user cannot see. A
/// workspace already focused contributes no command — `workspace <n>` on the
/// current one is miracle's own back-and-forth toggle, so sending it anyway
/// would switch *away* from the window we are switching to.
///
/// Both go out in one [MiracleConnection.runAll] payload, so nothing can land
/// between the hop and the focus.
List<MiracleCommand> switchToWindowCommands(WindowLocation location) => [
  if (!location.workspaceFocused && location.workspace != null)
    MiracleCommand.workspace(location.workspace!, noAutoBackAndForth: true),
  MiracleCommand.focusMatching(Criteria(containerId: location.containerId)),
];

/// The best-effort commands for a window the tree could not be joined to.
///
/// By `app_id` alone, which is the only thing left that miracle can match on:
/// `title` is a regular expression in criteria, so a window called `Untitled —
/// Foo (2/3) [modified]` would be asking miracle to parse the user's document
/// name as a pattern. miracle focuses the first container the criteria select,
/// so this lands on *a* window of the right application rather than on none at
/// all; an empty `app_id` has nothing to say and asks for nothing.
List<MiracleCommand> switchToAppCommands(String appId) => [
  if (appId.isNotEmpty) MiracleCommand.focusMatching(Criteria(appId: appId)),
];

/// Where in [tree] the container [id] is, or null when it is on no workspace.
WindowLocation? locateContainer(BaseNode tree, int id) {
  for (final workspace in tree.workspaces) {
    for (final node in workspace.descendants.whereType<ContainerNode>()) {
      if (node.id != id) continue;
      return WindowLocation(
        containerId: id,
        workspace: treeWorkspaceSelector(workspace),
        workspaceFocused: workspace.focused,
      );
    }
  }
  return null;
}

/// How long miracle is given to answer an activation with an urgent container.
///
/// It is an event over a local socket, so this is a bound on hearing nothing —
/// the window was on screen and simply took the focus — and nobody waits on it.
const Duration kUrgencyTimeout = Duration(milliseconds: 300);

/// Focuses [window] with [activate], the compositor's own request for it, and
/// goes to its workspace if that is what it takes. [isActive] is whether the
/// compositor now says it has the focus.
///
/// Never throws, as [activateWindow] never does.
Future<void> activateToplevel(
  MiracleConnection? connection,
  OpenWindow window, {
  required void Function() activate,
  required bool Function() isActive,
}) async {
  if (connection == null) {
    activate();
    return;
  }
  try {
    // Before the activation: which containers were urgent already.
    final tree = await connection.getTree();
    final answer = Completer<int?>();
    final events = connection.listen(
      (event) {
        if (event case WindowEvent(
          change: WindowChange.urgent,
          :final container,
        ) when container.urgent && !answer.isCompleted) {
          answer.complete(container.id);
        }
      },
      onError: (Object _) {},
    );
    activate();
    final int? urgent;
    try {
      urgent = await answer.future.timeout(
        kUrgencyTimeout,
        onTimeout: () => null,
      );
    } finally {
      unawaited(events.cancel());
    }
    if (isActive()) return;

    var container = urgent;
    if (container == null) {
      // One that was urgent already is not announced again. The only one there
      // was is it; of several, its title has to say which.
      final before = [
        for (final node in tree.urgentWindows) node.id,
      ];
      if (before.length == 1) container = before.single;
    }
    final location =
        container == null ? null : locateContainer(tree, container);
    final List<MiracleCommand> commands;
    if (location != null) {
      commands = switchToWindowCommands(location);
    } else if (container != null) {
      // On no workspace: stashed on the scratchpad, or opened since the read.
      commands = [
        MiracleCommand.focusMatching(Criteria(containerId: container)),
      ];
    } else if (window.title.isNotEmpty) {
      commands = [
        MiracleCommand.focusMatching(
          Criteria(title: exactTitlePattern(window.title)),
        ),
      ];
    } else {
      return;
    }
    await _run(connection, window, commands);
  } catch (error) {
    debugPrint('switcher: could not switch to "${window.label}": $error');
  }
}

/// [title] as a miracle criterion that matches it and nothing longer.
///
/// miracle reads the value as a regular expression, and its command parser has
/// no escape for a quote, so punctuation is matched as any one character.
String exactTitlePattern(String title) =>
    '^${title.replaceAll(RegExp(r'[^A-Za-z0-9 \u0080-\u{10ffff}]', unicode: true), '.')}\$';

/// Switches to [window]: its workspace first, then the window itself.
///
/// Never throws. Every way this can fail — no IPC connection, a tree that will
/// not arrive, a window the join cannot resolve, a command miracle refuses —
/// costs the switch and nothing else, because the overlay has already gone and
/// there is nothing left to tell the user with.
///
/// [toplevels] is the switcher's whole list at the moment the user let go, not
/// the compositor's list now: the join has to be made against the same set the
/// selection was made from, or a window that opened during the gesture could
/// turn a clean match into an ambiguous one.
Future<void> activateWindow(
  MiracleConnection? connection,
  OpenWindow window,
  List<OpenWindow> toplevels,
) async {
  if (connection == null) {
    debugPrint('switcher: not connected to miracle; cannot switch to '
        '"${window.label}"');
    return;
  }
  final descriptors = [for (final w in toplevels) w.descriptor];
  List<MiracleCommand> commands;
  try {
    final tree = await connection.getTree();
    final location = locateWindow(tree, descriptors, window.identifier);
    if (location == null) {
      debugPrint('switcher: no single window in miracle\'s tree is '
          '"${window.label}"; falling back to its application');
      commands = switchToAppCommands(window.appId);
    } else {
      commands = switchToWindowCommands(location);
    }
  } catch (error) {
    debugPrint('switcher: could not read the window tree: $error');
    commands = switchToAppCommands(window.appId);
  }

  await _run(connection, window, commands);
}

Future<void> _run(
  MiracleConnection connection,
  OpenWindow window,
  List<MiracleCommand> commands,
) async {
  if (commands.isEmpty) return;
  try {
    for (final result in await connection.runAll(commands)) {
      if (result.success) continue;
      debugPrint('switcher: could not switch to "${window.label}": '
          '${result.error ?? 'refused'}');
    }
  } catch (error) {
    debugPrint('switcher: could not switch to "${window.label}": $error');
  }
}
