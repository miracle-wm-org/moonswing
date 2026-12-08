import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:moonswing_core/app_info.dart';
import 'package:moonswing/bar_button.dart';
import 'package:moonswing_core/config.dart';
import 'package:moonswing/context_menus.dart' show ModuleMenuScope;
import 'package:moonswing_core/icons/shell_glyph.dart';
import 'package:moonswing_core/icons/shell_icon.dart';
import 'package:moonswing_core/loading_indicator.dart';
import 'package:moonswing/miracle_manager.dart';
import 'package:moonswing_core/module.dart';
import 'package:moonswing_core/modules/workspace_apps.dart';
import 'package:moonswing/modules/workspace_menu.dart';
import 'package:moonswing/modules/workspace_pod.dart';
import 'package:moonswing/popup.dart';
import 'package:moonswing/popup_coordinator.dart';
import 'package:moonswing/scopes.dart';
import 'package:moonswing/shell_services.dart';
import 'package:moonswing_core/theme/theme_provider.dart';
import 'package:moonswing_core/theme/tokens.dart';
import 'package:miracle/miracle.dart';

export 'package:moonswing_core/modules/workspace_apps.dart'
    show WorkspacesConfig;

class Workspaces extends StatefulWidget {
  const Workspaces({super.key, required this.config});

  final WorkspacesConfig config;

  @override
  WorkspacesState createState() => WorkspacesState();
}

class WorkspacesState extends State<Workspaces>
    with SingleTickerProviderStateMixin {
  List<WorkspaceResult> _workspaces = <WorkspaceResult>[];

  /// Every output miracle knows about, for the right-click menu's second page.
  ///
  /// Held rather than fetched when a menu opens, so the menu answers "where
  /// could this go" out of memory instead of on a round-trip — and re-read on
  /// miracle's own `output` event, never on a timer, which is the same rule the
  /// workspace list itself follows. It costs one `GET_OUTPUTS` per bar per
  /// hotplug, alongside the `GET_WORKSPACES` that event already triggers.
  List<OutputResult> _outputs = <OutputResult>[];

  MiracleManager? _manager;
  MiracleConnection? _connection;
  StreamSubscription<Event>? _events;

  /// Coalescing guards for the row's two round-trips, and the spelling of what
  /// each last put on screen.
  ///
  /// The row re-reads on every workspace and output event, and those arrive in
  /// bursts: focus-follows-mouse across the seam between two monitors is a
  /// workspace focus change per crossing, on every bar at once. Without the
  /// in-flight guard that is one `GET_WORKSPACES` per event per bar, all in
  /// flight together and landing in whatever order the socket answers them —
  /// so a stale reply could overwrite a newer one. Without the signature it is
  /// a `setState` per reply, and a bar has no repaint boundary of its own, so
  /// each of those re-records the whole panel picture and damages the whole
  /// output.
  bool _workspacesInFlight = false;
  bool _workspacesQueued = false;
  bool _outputsInFlight = false;
  bool _outputsQueued = false;
  String _workspacesSignature = '';
  String _outputsSignature = '';

  /// What is open on each workspace. Shared with every other bar on the
  /// machine, and only read while somebody's icons are switched on.
  final WorkspaceAppsStore _apps = WorkspaceAppsStore.instance;

  /// Whether this row is one of the holders of [_apps]'s lease.
  bool _leased = false;

  /// The indicator's slide from one dot to the next, 0 → 1. Idle — no ticker
  /// scheduled — except for the quarter-second after a switch; it starts
  /// complete so the first build draws the indicator in place.
  late final AnimationController _slide = AnimationController(
    vsync: this,
    duration: kWorkspaceSelectionSlide,
    value: 1,
  );

  /// The selection [_slide] last moved to: the selected dot's index, and
  /// whether that workspace is the focused one. Null until the first build.
  (int?, bool)? _selection;

  @override
  void initState() {
    super.initState();
    _apps.addListener(_onAppsChanged);
    _syncLease();
  }

  @override
  void didUpdateWidget(Workspaces oldWidget) {
    super.didUpdateWidget(oldWidget);
    // `[modules.workspaces]` moved — the module's config is pushed
    // imperatively, so this is the only notice of it (see
    // [Module.configChanges]).
    _syncLease();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final manager = MiracleScope.of(context);
    if (manager != _manager) {
      _manager?.removeListener(_onManagerChanged);
      _manager = manager..addListener(_onManagerChanged);
    }
    _syncConnection();
  }

  @override
  void dispose() {
    _manager?.removeListener(_onManagerChanged);
    _apps.removeListener(_onAppsChanged);
    if (_leased) _apps.release();
    _events?.cancel();
    _slide.dispose();
    super.dispose();
  }

  /// Holds the store's lease exactly while this row would draw icons, so a
  /// shell with the option off never opens a `GET_TREE` at all — the window
  /// events still arrive, they just wake nothing. The urgency flash is
  /// deliberately not part of this: it reads a flag off the `GET_WORKSPACES`
  /// reply the row fetches for itself, so it costs no round-trip to lease.
  void _syncLease() {
    final wanted = widget.config.showAppIcons;
    if (wanted == _leased) return;
    _leased = wanted;
    if (wanted) {
      _apps.acquire();
    } else {
      _apps.release();
    }
  }

  void _onAppsChanged() {
    if (!mounted) return;
    setState(() {});
  }

  void _onManagerChanged() {
    if (!mounted) return;
    // Rebuild even when the connection itself is unchanged — the connecting
    // flag drives the spinner.
    setState(_syncConnection);
  }

  /// Attaches to the manager's current connection, tearing down the listener on
  /// whichever connection it replaces. The manager drops a dead connection
  /// rather than reusing it, so every reconnect hands us a different instance.
  void _syncConnection() {
    final connection = _manager?.connection;
    if (identical(connection, _connection)) return;

    _events?.cancel();
    _events = null;
    _connection = connection;
    _workspaces = <WorkspaceResult>[];
    _outputs = <OutputResult>[];
    _workspacesSignature = '';
    _outputsSignature = '';
    // Every bar hands the store the same connection; it compares identity and
    // keeps one subscription for the machine.
    _apps.attach(connection);

    if (connection == null) return;
    _events = connection.listen(
      (Event event) {
        // A workspace event is the obvious trigger, and it carries urgency too:
        // miracle.dart 2.1 emits `workspace`/`urgent` alongside the window event
        // precisely so a bar watching workspaces sees it without walking the
        // tree. An output event is the less obvious one: miracle re-homes a
        // removed output's workspaces onto another output and emits no workspace
        // event saying so, which leaves the `workspace -> output` mapping this
        // row filters on stale.
        if (event is WorkspaceEvent || event is OutputEvent) {
          unawaited(_fetchWorkspaces());
        }
        // Only the output event: a workspace moving between monitors changes
        // nothing about which monitors exist, and the menu's second page is
        // built from the monitors alone.
        if (event is OutputEvent) {
          unawaited(_fetchOutputs());
        }
      },
      onError: (Object error) =>
          debugPrint('workspaces: undecodable IPC event: $error'),
    );
    unawaited(_fetchWorkspaces());
    unawaited(_fetchOutputs());
  }

  /// Re-reads the workspace row, coalescing a burst of events into one more
  /// round-trip.
  ///
  /// [WorkspaceAppsStore]'s shape, for [WorkspaceAppsStore]'s reasons and one
  /// more of its own: a request landing mid-flight is queued rather than
  /// dropped, because nothing here polls and a dropped refetch leaves the row
  /// stale until the next unrelated event — and only one reply is ever in
  /// flight, so the row cannot be walked backwards by an older one answering
  /// last.
  ///
  /// A reply from a connection that has since been replaced is discarded, and
  /// the loop re-reads [_connection] rather than returning, so a refetch
  /// [_syncConnection] queued behind a dead socket's round-trip is not lost
  /// with it.
  Future<void> _fetchWorkspaces() async {
    if (_workspacesInFlight) {
      _workspacesQueued = true;
      return;
    }
    _workspacesInFlight = true;
    try {
      do {
        _workspacesQueued = false;
        final connection = _connection;
        if (!mounted || connection == null) break;
        try {
          final workspaces = await connection.getWorkspaces();
          if (mounted && identical(_connection, connection)) {
            _updateWorkspaces(workspaces);
          } else {
            _workspacesQueued = true;
          }
        } catch (error) {
          debugPrint('workspaces: could not re-read the workspaces: $error');
        }
      } while (_workspacesQueued);
    } finally {
      _workspacesInFlight = false;
      _workspacesQueued = false;
    }
  }

  /// The same, for the monitors behind the menu's second page.
  ///
  /// A failure here costs that page and nothing else — the row still renders and
  /// still switches — so it is caught rather than left to surface as an
  /// unhandled rejection.
  Future<void> _fetchOutputs() async {
    if (_outputsInFlight) {
      _outputsQueued = true;
      return;
    }
    _outputsInFlight = true;
    try {
      do {
        _outputsQueued = false;
        final connection = _connection;
        if (!mounted || connection == null) break;
        try {
          final outputs = await connection.getOutputs();
          if (mounted && identical(_connection, connection)) {
            _updateOutputs(outputs);
          } else {
            _outputsQueued = true;
          }
        } catch (error) {
          debugPrint('workspaces: could not read the outputs: $error');
        }
      } while (_outputsQueued);
    } finally {
      _outputsInFlight = false;
      _outputsQueued = false;
    }
  }

  /// Installs a `GET_WORKSPACES` reply, rebuilding only when it draws
  /// differently.
  ///
  /// The store's "a read that finds nothing new must not notify" rule, applied
  /// where the read is the widget's own. The list is kept whatever the
  /// signature says — [_moveToOutput] reads the *globally* focused workspace
  /// out of it, which can be on the other monitor — and only the `setState` is
  /// guarded.
  void _updateWorkspaces(List<WorkspaceResult> workspaces) {
    if (!mounted) return;
    _workspaces = workspaces;
    final signature = workspaceRowSignature(workspaces);
    if (signature == _workspacesSignature) return;
    _workspacesSignature = signature;
    setState(() {});
  }

  void _updateOutputs(List<OutputResult> outputs) {
    if (!mounted) return;
    _outputs = outputs;
    final signature = outputMenuSignature(outputs);
    if (signature == _outputsSignature) return;
    _outputsSignature = signature;
    setState(() {});
  }

  /// Sets what [workspace] does with the windows opened on it next, then
  /// re-reads the row from miracle.
  ///
  /// **The re-read happens whether or not the command succeeded**, and the check
  /// mark in the menu is never moved optimistically: `workspace <n> policy float`
  /// is miracle's own, so a compositor older than it answers with a parse error,
  /// and a menu that had already moved would be reporting a policy nothing took.
  /// Moving it only once miracle has been asked again is what makes a refusal
  /// visible.
  ///
  /// A [policy] the workspace already has is dropped here rather than in the
  /// menu: the checked row stays tappable, and what it should cost is a closed
  /// menu, not a round-trip.
  ///
  /// The re-read is [MiracleConnection.getWorkspaces] — the same round-trip the
  /// row is built from — and it lands on the bar that was clicked. Another bar on
  /// the same output picks the change up from miracle's own `workspace` event,
  /// or, failing that, from the next one it sends.
  Future<void> _setPolicy(
    WorkspaceResult workspace,
    WindowPlacementPolicy policy,
  ) async {
    if (policy == workspace.policy) return;
    final connection = _connection;
    final selector = workspaceSelector(workspace);
    if (connection == null || selector == null) return;
    try {
      await connection.runOrThrow(
          MiracleCommand.workspacePolicy(policy, workspace: selector));
    } catch (error) {
      debugPrint('workspaces: could not set the workspace policy: $error');
    }
    await _reread(connection);
  }

  /// Moves [workspace] onto the output named [outputName].
  ///
  /// The command list is [moveWorkspaceCommands]'s, which is where the reason it
  /// is a *list* is written down: miracle's `move workspace to output` acts on
  /// the focused workspace, so a workspace that is not focused is focused, moved
  /// and left again. [MiracleConnection.runAll] sends the hops as one payload,
  /// so nothing can land between them.
  ///
  /// Re-read afterwards for [_setPolicy]'s reason, and with an extra one of its
  /// own: the workspace has left this bar's output, so the row that was clicked
  /// is one button shorter and cannot wait for an event to say so.
  Future<void> _moveToOutput(
    WorkspaceResult workspace,
    String outputName,
  ) async {
    final connection = _connection;
    final selector = workspaceSelector(workspace);
    if (connection == null || selector == null) return;
    final commands = moveWorkspaceCommands(
      selector: selector,
      output: outputName,
      focused: workspace.focused,
      // The workspace to come back to, which is the focused one — and null when
      // that is the one being moved, or when miracle named it nothing a command
      // could address.
      restore: workspaceSelector(
        _workspaces.firstWhere((ws) => ws.focused, orElse: () => workspace),
      ),
    );
    try {
      // One result per hop; a refusal part-way through is worth naming, because
      // it can leave the focus on the workspace that was to be moved.
      for (final result in await connection.runAll(commands)) {
        if (!result.success) {
          debugPrint('workspaces: could not move the workspace: '
              '${result.error ?? 'refused'}');
        }
      }
    } catch (error) {
      debugPrint('workspaces: could not move the workspace: $error');
    }
    await _reread(connection);
  }

  /// Re-reads the workspace row from [connection], if it is still this row's.
  ///
  /// The socket can die, or be replaced by a reconnect, while a command is in
  /// flight. Through [_fetchWorkspaces], so a command's re-read merges with
  /// whatever miracle's own event for that same command has already asked for
  /// rather than racing it — which is why this returns as soon as the read is
  /// *queued*, and no caller waits on the reply.
  Future<void> _reread(MiracleConnection connection) async {
    if (!mounted || !identical(_connection, connection)) return;
    await _fetchWorkspaces();
  }

  /// The placeholder that stands in for the workspace row while something it
  /// needs is still on its way. One button's worth of space, so the modules
  /// beside it do not shuffle sideways when the row arrives.
  Widget _pending(ThemeConfig theme) => Padding(
        padding: const EdgeInsets.all(4.0),
        child: SizedBox(
          width: 24,
          height: 24,
          child: Center(
            child: LoadingIndicator(
              color: theme.foreground.withValues(alpha: 0.6),
              size: 12,
            ),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final theme = ThemeScope.of(context);
    final connection = _connection;

    // Not Miracle at all — sway, Miriway. Workspaces are miracle's to report,
    // and a retry button for a compositor that will never answer is a broken
    // control in the bar, so the module takes no room.
    if (_manager?.unsupported ?? false) return const SizedBox.shrink();

    if (connection == null) {
      // The IPC connect is started after the shell's first frame, so for the
      // first moments the manager is not yet even *connecting*. Asking the
      // service registry as well is what keeps the retry button — which means
      // "this failed" — from flashing up before anything has been tried.
      final pending = (_manager?.connecting ?? false) ||
          ShellServicesScope.isLoading(context, ShellService.miracle);
      return pending
          ? _pending(theme)
          : Padding(
              padding: BarScope.isVerticalOf(context)
                  ? const EdgeInsets.symmetric(vertical: 4.0)
                  : const EdgeInsets.symmetric(horizontal: 4.0),
              child: const _MiracleRetryButton(),
            );
    }

    // Bars paint before Wayland output enumeration finishes, so which display
    // this one is on may not be known yet — filtering on an unknown name would
    // render an empty row that then popped full. `WaylandOutput.name` is
    // non-nullable and starts empty, so an output bound but not yet named would
    // otherwise pass this guard and filter every workspace away.
    final outputName = DisplayScope.of(context)?.name;
    if (outputName == null || outputName.isEmpty) return _pending(theme);

    final visibleWorkspaces =
        _workspaces.where((ws) => ws.output == outputName).toList();
    // Nothing on this output yet: no pod, and no gap beside it either.
    if (visibleWorkspaces.isEmpty) return const SizedBox.shrink();

    final config = widget.config;
    final urgentPeriod = Duration(
        milliseconds: (config.urgentFlashSeconds * 1000).round());
    final vertical = BarScope.isVerticalOf(context);

    // The selection, and whether it is the *focused* workspace or only the one
    // this monitor is showing — the indicator says the second more quietly.
    final selected = selectedWorkspaceIndex(visibleWorkspaces);
    final focusedHere =
        selected != null && visibleWorkspaces[selected].focused;
    // Restarted from build because the pod compares the same two things and
    // starts its move from wherever it last painted the indicator, so the order
    // of the two does not matter; see [WorkspacePod].
    final selection = (selected, focusedHere);
    if (_selection != null && _selection != selection) {
      _slide.forward(from: 0);
    }
    _selection = selection;

    final pod = WorkspacePod(
      axis: vertical ? Axis.vertical : Axis.horizontal,
      selected: selected,
      indicatorColor: focusedHere
          ? theme.accent
          : theme.accent.withValues(alpha: theme.accent.a * 0.45),
      background: theme.workspaceBackground,
      progress: _slide,
      curve: kWorkspaceSelectionCurve,
      children: [
        for (final (index, workspace) in visibleWorkspaces.indexed)
          _dotFor(
            context,
            connection,
            workspace,
            selected: index == selected,
            focusedHere: focusedHere,
            theme: theme,
            urgentPeriod: urgentPeriod,
          ),
      ],
    );

    return Padding(
      padding: vertical
          ? const EdgeInsets.symmetric(vertical: 4.0)
          : const EdgeInsets.symmetric(horizontal: 4.0),
      // A bar has no repaint boundary of its own, so without this every frame
      // of the indicator's slide would re-record the whole panel picture.
      child: RepaintBoundary(child: pod),
    );
  }

  /// Monotonic, for telling a repeated press from a new one; see
  /// [workspaceClickCommand].
  final Stopwatch _pressClock = Stopwatch()..start();
  String? _lastPressed;
  Duration _lastPressedAt = Duration.zero;

  /// A left-click on the button for [selector]. Every press is recorded,
  /// dropped ones too, so a burst of them is one press however long it runs.
  void _press(
    MiracleConnection connection,
    String selector, {
    required bool focused,
  }) {
    final now = _pressClock.elapsed;
    final command = workspaceClickCommand(
      selector: selector,
      focused: focused,
      sinceLastPress: selector == _lastPressed ? now - _lastPressedAt : null,
    );
    _lastPressed = selector;
    _lastPressedAt = now;
    if (command != null) unawaited(connection.run(command));
  }

  Widget _dotFor(
    BuildContext context,
    MiracleConnection connection,
    WorkspaceResult workspace, {
    required bool selected,
    required bool focusedHere,
    required ThemeConfig theme,
    required Duration urgentPeriod,
  }) {
    final config = widget.config;
    // Null for the one workspace miracle reported neither a number nor a name
    // for: there is no selector to send, so the dot switches nothing and
    // carries no menu rather than spelling `null` into a command.
    final selector = workspaceSelector(workspace);
    return _WorkspaceDot(
      key: ValueKey(workspace.num ?? workspace.name),
      selected: selected,
      label: config.showLabels
          ? workspace.name ?? workspace.num?.toString() ?? '?'
          : null,
      // Handed over whether or not they are shown, so a dot folding its icons
      // away still has them to fold.
      appIds: config.showAppIcons ? _apps.appIdsFor(workspace) : const [],
      showApps: showsWorkspaceApps(config, selected: selected),
      config: config,
      foreground: theme.foreground,
      labelColor: selected && focusedHere ? kOnAccent : theme.foreground,
      urgent: shouldFlashWorkspace(config, workspace),
      urgentColor: theme.accent,
      urgentPeriod: urgentPeriod,
      onPressed: selector == null
          ? null
          : () => _press(connection, selector, focused: workspace.focused),
      // The right-click menu. Built on demand rather than eagerly: a bar with
      // eight workspaces on it would otherwise be building eight menus it will
      // never show on every `GET_WORKSPACES` reply.
      //
      // `close` is called *before* the action, not after: every one of these
      // writes through miracle and re-reads the row, which rebuilds this dot —
      // and, when the workspace leaves this output, removes it — disposing the
      // host that owns the popup mid-callback.
      menuBuilder: selector == null
          ? null
          : (context, close) => WorkspaceMenu(
                workspace: workspace,
                outputs: _outputs,
                showPolicy: shouldShowPolicyToggle(config, workspace),
                onSetPolicy: (policy) {
                  close();
                  unawaited(_setPolicy(workspace, policy));
                },
                onMoveToOutput: (outputName) {
                  close();
                  unawaited(_moveToOutput(workspace, outputName));
                },
                footer: ModuleMenuScope.itemsFor(context, close: close),
              ),
    );
  }
}

/// How long the selection takes to slide from one dot to the next, and how
/// long the dots take to grow, shrink and fold their icons around it — one
/// timing, so the indicator and the dot it is heading for arrive together.
const Duration kWorkspaceSelectionSlide = Duration(milliseconds: 240);

/// The shape of that slide: quick off the mark and settling gently, so a
/// switch reads at once and lands without a bump.
const Curve kWorkspaceSelectionCurve = Curves.easeOutCubic;

/// The smallest a dot is, either way: an empty workspace with no label.
const double _kDotSize = 8;

/// How much longer the selected dot is than it would otherwise be, along the
/// bar.
const double _kSelectedStretch = 12;

/// A pill's corners: past half of any dot's depth, which `BoxDecoration`
/// clamps to a stadium.
const BorderRadius _kPill = BorderRadius.all(Radius.circular(999));

/// One workspace in the pod: a dot, longer when it is the selected one, that
/// carries the workspace's number and — while they are shown — the icons of
/// what is open on it.
///
/// It paints no selection of its own: the pod draws the indicator *under* the
/// dots and slides it between them, so the selected dot's fill is clear and its
/// label is drawn over the indicator. What it does paint is its resting tint,
/// stronger for a bare dot (which is nothing else) than for one carrying a label
/// or icons (whose content is what reads), plus the hover and press feedback.
class _WorkspaceDot extends StatefulWidget {
  const _WorkspaceDot({
    super.key,
    required this.selected,
    required this.label,
    required this.appIds,
    required this.showApps,
    required this.config,
    required this.foreground,
    required this.labelColor,
    required this.urgent,
    required this.urgentColor,
    required this.urgentPeriod,
    required this.onPressed,
    this.menuBuilder,
  });

  final bool selected;

  /// The workspace's number or name, or null with `show_labels` off.
  final String? label;

  /// What is open on the workspace, shown or not.
  final List<String> appIds;

  /// Whether [appIds] are shown, or folded away.
  final bool showApps;

  final WorkspacesConfig config;
  final Color foreground;

  /// The label's colour: legible on the indicator when selected.
  final Color labelColor;

  /// Whether the dot breathes in [urgentColor] to say something on this
  /// workspace wants looking at.
  final bool urgent;
  final Color urgentColor;
  final Duration urgentPeriod;

  final VoidCallback? onPressed;

  /// The card a right-click opens, given a callback that closes it again.
  ///
  /// A builder rather than a widget so a bar full of workspaces builds the one
  /// menu it is asked for instead of one per dot per `GET_WORKSPACES` reply,
  /// and nullable for the one workspace miracle named nothing a command could
  /// address.
  final Widget Function(BuildContext context, VoidCallback close)? menuBuilder;

  @override
  State<_WorkspaceDot> createState() => _WorkspaceDotState();
}

class _WorkspaceDotState extends State<_WorkspaceDot>
    with PopupHost<_WorkspaceDot> {
  bool _hovered = false;
  bool _pressed = false;

  /// Whether the icons are still folding away. The dot keeps the tint of a dot
  /// with content until they are gone, rather than flushing to a bare dot's
  /// while it is still an icon row wide.
  bool _appsLeaving = false;

  @override
  void didUpdateWidget(_WorkspaceDot oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.showApps) {
      _appsLeaving = false;
    } else if (oldWidget.showApps && oldWidget.appIds.isNotEmpty) {
      _appsLeaving = true;
    }
  }

  void _onFolded() {
    if (mounted && _appsLeaving) setState(() => _appsLeaving = false);
  }

  /// Opens the right-click menu under this dot.
  ///
  /// [closePopup] first, because the pointer-down that got here has already
  /// asked the coordinator to dismiss whatever was open — including this dot's
  /// own menu, which is what makes a second right-click a re-open rather than a
  /// second surface. The post-frame hop is the dock's, for the dock's reason:
  /// the close is synchronous but the window it dropped is on screen for
  /// another frame, and `openBarPopup` measures this dot's box against the
  /// panel to place the new one.
  void _openMenu(BuildContext context) {
    final menuBuilder = widget.menuBuilder;
    if (menuBuilder == null) return;
    closePopup();
    afterNextFrame(() {
      if (!mounted) return;
      openBarPopup(
        context,
        // Loose: the menu sizes to its content (see [DesktopMenuCard]). Tall
        // enough for the two placement rows, the move row and a page of
        // outputs, and for the module's own rows under them; wide enough for a
        // connector name and a monitor's model.
        preferredConstraints:
            const BoxConstraints(maxWidth: 320, maxHeight: 560),
        // The card lays out under its own FlutterView, so it carries its own
        // theme — `ThemeScope` is an InheritedWidget and cannot span views.
        child: ThemeProvider(
          child: menuBuilder(context, closePopup),
        ),
      );
    });
  }

  @override
  void dispose() {
    // The mixin answers the awaiting close and tears the window down; a popup
    // outliving the dot that opened it is what [PopupHost] exists to stop.
    closePopup();
    super.dispose();
  }

  /// The dot's own tint over the pod, under its content.
  Color _fill(bool carriesContent) {
    final double alpha;
    if (widget.selected) {
      // Clear, so the indicator beneath shows; hover and press lay a wash over
      // it instead.
      alpha = _pressed ? 0.24 : (_hovered ? 0.14 : 0);
    } else if (carriesContent) {
      alpha = _pressed ? 0.30 : (_hovered ? 0.22 : 0.10);
    } else {
      alpha = _pressed ? 0.75 : (_hovered ? 0.60 : 0.35);
    }
    // The foreground at zero alpha rather than a transparent black, so the
    // tween out of it does not pass through grey.
    return widget.foreground
        .withValues(alpha: widget.foreground.a * alpha);
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onPressed != null;
    final vertical = BarScope.isVerticalOf(context);
    final label = widget.label;
    final config = widget.config;
    final hasApps = widget.appIds.isNotEmpty;

    final content = <Widget>[
      if (label != null)
        Padding(
          padding: vertical
              ? const EdgeInsets.symmetric(vertical: 6, horizontal: 2)
              : const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          child: TweenAnimationBuilder<Color?>(
            tween: ColorTween(end: widget.labelColor),
            duration: kWorkspaceSelectionSlide,
            curve: kWorkspaceSelectionCurve,
            // A name is fitted to a side bar's depth rather than wrapped down
            // it; a number fits as it is.
            builder: (context, color, _) =>
                BarText(label, style: TextStyle(color: color)),
          ),
        ),
      if (config.showAppIcons)
        _Fold(
          visible: widget.showApps && hasApps,
          vertical: vertical,
          onFolded: _onFolded,
          child: Padding(
            // The label's padding already sits between it and the icons.
            padding: label == null
                ? const EdgeInsets.all(3)
                : vertical
                    ? const EdgeInsets.fromLTRB(3, 0, 3, 4)
                    : const EdgeInsets.fromLTRB(0, 3, 4, 3),
            child: _WorkspaceApps(
              appIds: widget.appIds,
              config: config,
              foreground: widget.foreground,
            ),
          ),
        ),
    ];

    final fill = _fill(
        label != null || (hasApps && (widget.showApps || _appsLeaving)));
    final decoration = BoxDecoration(
      color: enabled ? fill : fill.withValues(alpha: fill.a * 0.5),
      borderRadius: _kPill,
    );
    // The selected dot's extra length is padding along the bar, so it is added
    // to whatever the dot already measures — a dot carrying three icons is
    // longer when selected, not merely as long as a bare selected dot.
    final stretch = widget.selected ? _kSelectedStretch / 2 : 0.0;
    final padding = vertical
        ? EdgeInsets.symmetric(vertical: stretch)
        : EdgeInsets.symmetric(horizontal: stretch);
    // Centred without growing: a plain `Center` would take the pod's whole
    // depth across the bar.
    final body = Center(
      widthFactor: 1,
      heightFactor: 1,
      child: vertical
          ? Column(mainAxisSize: MainAxisSize.min, children: content)
          : Row(mainAxisSize: MainAxisSize.min, children: content),
    );
    const minimum = BoxConstraints(minWidth: _kDotSize, minHeight: _kDotSize);

    // The flash is wrapped on only while urgent, so the ticker, the extra
    // layers and the wash exist exactly while something is asking to be looked
    // at. The fill is handed over separately there because the wash goes
    // *between* the two: over the dot's own colour, and under its number.
    final Widget surface = widget.urgent
        ? UrgencyFlash(
            color: widget.urgentColor,
            period: widget.urgentPeriod,
            borderRadius: _kPill,
            background: AnimatedContainer(
              duration: kWorkspaceSelectionSlide,
              curve: kWorkspaceSelectionCurve,
              decoration: decoration,
            ),
            child: AnimatedContainer(
              duration: kWorkspaceSelectionSlide,
              curve: kWorkspaceSelectionCurve,
              constraints: minimum,
              padding: padding,
              child: body,
            ),
          )
        // Boundaried so the dot's own tweens — its tint, its length, its icons
        // folding — repaint this dot alone, and the indicator sliding beneath
        // it re-records none of the dots it passes. The urgent branch is
        // already inside [UrgencyFlash]'s own boundary.
        : RepaintBoundary(
            child: AnimatedContainer(
              duration: kWorkspaceSelectionSlide,
              curve: kWorkspaceSelectionCurve,
              constraints: minimum,
              padding: padding,
              decoration: decoration,
              child: body,
            ),
          );

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() {
        _hovered = false;
        _pressed = false;
      }),
      child: GestureDetector(
        // Opaque: the pod hands every press in this dot's slot to a point
        // inside the dot, and that point may well be over padding.
        behavior: HitTestBehavior.opaque,
        // On tap-*down*, the way every popup toggle in the bar opens: the same
        // pointer-down the coordinator dismisses on, so the menu cannot be
        // opened by a press that has yet to close what is already up.
        onSecondaryTapDown:
            widget.menuBuilder == null ? null : (_) => _openMenu(context),
        onTapDown: enabled ? (_) => setState(() => _pressed = true) : null,
        onTapUp: enabled
            ? (_) {
                setState(() => _pressed = false);
                widget.onPressed?.call();
              }
            : null,
        onTapCancel: enabled ? () => setState(() => _pressed = false) : null,
        child: surface,
      ),
    );
  }
}

/// The icons of what is open on one workspace, capped at `max_icons` with the
/// rest counted as `+N`.
class _WorkspaceApps extends StatelessWidget {
  const _WorkspaceApps({
    required this.appIds,
    required this.config,
    required this.foreground,
  });

  final List<String> appIds;
  final WorkspacesConfig config;
  final Color foreground;

  @override
  Widget build(BuildContext context) {
    final shown = appIds.length <= config.maxIcons
        ? appIds
        : appIds.take(config.maxIcons).toList();
    final hidden = appIds.length - shown.length;
    // Beside each other on a top bar, one under the next on a side one.
    return BarFlex(
      spacing: 4,
      children: [
        for (final appId in shown)
          _WorkspaceAppIconView(
            // Keyed by app_id: the row is rebuilt whenever the tree moves, and
            // without a key an icon would animate into a different app's slot.
            key: ValueKey(appId),
            appId: appId,
            size: config.iconSize,
            foreground: foreground,
          ),
        if (hidden > 0)
          BarText(
            '+$hidden',
            style: TextStyle(
              color: foreground.withValues(alpha: 0.7),
              fontSize: ShellFontSizes.caption,
            ),
          ),
      ],
    );
  }
}

/// Folds [child] away — shrinking it both ways from its leading edge, and
/// fading it — when [visible] goes false, and unfolds it when it comes back.
///
/// Both ways, not just along the bar, so a bare dot that was carrying icons
/// shrinks back down to a dot rather than staying an icon's depth until the
/// last frame and then jumping.
///
/// The controller is idle except while it is folding, and once folded the child
/// leaves the tree, so a workspace whose icons are hidden is not decoding them.
/// A dot built folded starts folded and one built shown starts shown: only a
/// *change* animates.
class _Fold extends StatefulWidget {
  const _Fold({
    required this.visible,
    required this.vertical,
    required this.child,
    this.onFolded,
  });

  final bool visible;
  final bool vertical;
  final Widget child;

  /// Called once a fold has finished and [child] has left the tree.
  final VoidCallback? onFolded;

  @override
  State<_Fold> createState() => _FoldState();
}

class _FoldState extends State<_Fold> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: kWorkspaceSelectionSlide,
    value: widget.visible ? 1 : 0,
  )..addStatusListener(_onStatus);

  late final CurvedAnimation _curved = CurvedAnimation(
    parent: _controller,
    curve: kWorkspaceSelectionCurve,
  );

  @override
  void didUpdateWidget(_Fold oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.visible == oldWidget.visible) return;
    if (widget.visible) {
      _controller.forward();
    } else {
      _controller.reverse();
    }
  }

  /// Rebuilds once the fold completes, which is what drops the child.
  void _onStatus(AnimationStatus status) {
    if (status != AnimationStatus.dismissed || !mounted) return;
    setState(() {});
    widget.onFolded?.call();
  }

  @override
  void dispose() {
    _curved.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.visible && _controller.isDismissed) {
      return const SizedBox.shrink();
    }
    return ClipRect(
      child: AnimatedBuilder(
        animation: _curved,
        child: FadeTransition(opacity: _curved, child: widget.child),
        builder: (context, child) => Align(
          alignment:
              widget.vertical ? Alignment.topCenter : Alignment.centerLeft,
          widthFactor: _curved.value,
          heightFactor: _curved.value,
          child: child,
        ),
      ),
    );
  }
}

/// One application icon in the workspace row.
class _WorkspaceAppIconView extends StatelessWidget {
  const _WorkspaceAppIconView({
    super.key,
    required this.appId,
    required this.size,
    required this.foreground,
  });

  final String appId;
  final int size;
  final Color foreground;

  @override
  Widget build(BuildContext context) {
    // Memoised in the store: this runs per icon per build, and a miss is a GIO
    // lookup.
    final icon = WorkspaceAppsStore.instance.iconFor(appId);
    return AppIconImage(
      iconName: icon.iconName,
      name: icon.name,
      size: size,
      foreground: foreground,
    );
  }
}

/// Stands in for the workspace row while the shell has no Miracle connection.
/// One click retries for every bar at once — the connection is shell-wide.
class _MiracleRetryButton extends StatefulWidget {
  const _MiracleRetryButton();

  @override
  State<_MiracleRetryButton> createState() => _MiracleRetryButtonState();
}

class _MiracleRetryButtonState extends State<_MiracleRetryButton>
    with PopupHost<_MiracleRetryButton> {
  bool _hovered = false;
  bool _pressed = false;

  void _openTooltip(BuildContext context) {
    if (isPopupOpen) return;
    final error = MiracleScope.of(context).lastError;
    openBarPopup(
      context,
      child: ThemeProvider(
        child: TooltipLabel(
          text: error == null
              ? 'Not connected to Miracle — click to retry'
              : 'Not connected to Miracle — click to retry\n$error',
        ),
      ),
      preferredConstraints: const BoxConstraints(maxWidth: 260, maxHeight: 64),
      // A hover label displaces nothing, and never attaches to the bar — see
      // the dock's tooltip.
      policy: TransientPolicy.tooltip,
      attach: false,
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = ThemeScope.of(context);
    final color = _pressed
        ? theme.surfacePressed
        : _hovered
            ? theme.surfaceHover
            : theme.workspaceBackground;
    return MouseRegion(
      onEnter: (_) {
        setState(() => _hovered = true);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _hovered) _openTooltip(context);
        });
      },
      onExit: (_) {
        setState(() {
          _hovered = false;
          _pressed = false;
        });
        closePopup();
      },
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => setState(() => _pressed = true),
        onTapCancel: () => setState(() => _pressed = false),
        onTapUp: (_) {
          setState(() => _pressed = false);
          closePopup();
          MiracleScope.of(context).connect();
        },
        // Boundaried for the same reason as a dot: the tint tweens, and a bar
        // has no repaint boundary of its own.
        child: RepaintBoundary(
          child: AnimatedContainer(
            duration: ShellDurations.fast,
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(color: color, borderRadius: _kPill),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 16, minHeight: 16),
              child: BarFill(
                child: ShellIcon(
                  ShellGlyph.refresh,
                  size: 10,
                  color: theme.foreground,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

final Module workspacesModule = Module.simple(
  configKey: 'workspaces',
  fromMap: WorkspacesConfig.fromMap,
  builder: (context, config) => Workspaces(config: config),
  requiresMiracle: true,
);

// ---------------------------------------------------------------------------
// The urgency flash
// ---------------------------------------------------------------------------

/// Where in one breath the shell is at [now], as a fraction of [period].
///
/// Read off the **wall clock**, which is what makes every urgent button agree.
/// Each bar is its own FlutterView with its own ticker, so two monitors — or two
/// workspaces going urgent a second apart — would otherwise breathe out of step,
/// and a row of dots pulsing at random phases reads as a rendering fault rather
/// than as one alarm. Offsetting each controller by the phase it *started* at
/// cancels its own start time out of the sum.
@visibleForTesting
double urgencyFlashPhase(DateTime now, Duration period) {
  final millis = period.inMilliseconds;
  // A degenerate period cannot be divided by; the caller clamps, so this is
  // only reachable from a test.
  if (millis <= 0) return 0;
  return (now.millisecondsSinceEpoch % millis) / millis;
}

/// How strongly the flash colour is laid over the button at [t] of a breath.
///
/// A raised cosine, so the two ends are *still* rather than merely slow: a
/// linear ping-pong reverses at a corner, and a corner is the one thing in a
/// slow animation the eye reliably catches — which puts the emphasis on the
/// moment the flash is quietest instead of on the colour it is fading up to.
/// Resting at 0 (and not at some floor) is what keeps an urgent workspace
/// passing through exactly the colour its neighbours are, once a breath, so the
/// flash reads as the same button changing rather than as a different one.
@visibleForTesting
double urgencyFlashWash(double t) => 0.5 - 0.5 * math.cos(2 * math.pi * t);

/// Breathes [color] across [background], very slowly, under [child], for as long
/// as it is in the tree.
///
/// Deliberately three layers rather than a lerp of one fill: the button goes on
/// animating its own hover and press colours exactly as it does at rest, and
/// [child] — the number the user switches by — is painted last and never
/// touched. A wash over the whole button is the obvious shape and it *erases the
/// label* at the top of every breath, which reads as the bar glitching.
///
/// Four things a change here has to keep true:
///
/// - **Nothing about it exists at rest.** The caller wraps this only while the
///   workspace is urgent, so the ticker is created when the alarm is raised and
///   disposed when it clears. An always-mounted version gated on a flag would be
///   a `Ticker` per workspace button per monitor.
/// - **[child] is the one unpositioned layer, and it is listed last.** It sizes
///   the surface, and being last is what puts the wash under it rather than over
///   it — reordering for the paint would take the sizing with it.
/// - **The repaint stops here, twice.** A bar has no repaint boundary of its own,
///   so a colour changing every frame in one dot would re-record the whole panel
///   picture sixty times a second. The outer boundary keeps the damage inside
///   this button; the inner one keeps its label and app icons out of the layer
///   that is actually repainting.
/// - **The wash never takes a click.** `RenderDecoratedBox.hitTestSelf` answers
///   for any non-null fill, so a full-size box would swallow the tap that
///   switches workspace — `HoverRegion`'s trap from the other side.
class UrgencyFlash extends StatefulWidget {
  const UrgencyFlash({
    super.key,
    required this.color,
    required this.period,
    required this.borderRadius,
    required this.background,
    required this.child,
  });

  /// The colour at the top of each breath — the theme's, so a flash is the
  /// shell's own accent rather than a red this file chose.
  final Color color;

  /// One full breath: out of the resting colour, up to [color], and back.
  final Duration period;

  /// The button's own corner rounding, so the wash stops where it does.
  final BorderRadius borderRadius;

  /// The button's resting fill, which the wash is laid over. Sized by [child].
  final Widget background;

  /// The button's content. Sizes the surface, and is painted over the wash.
  final Widget child;

  @override
  State<UrgencyFlash> createState() => _UrgencyFlashState();
}

class _UrgencyFlashState extends State<UrgencyFlash>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller =
      AnimationController(vsync: this, duration: widget.period);

  /// Where in the breath the wall clock was when this one started; see
  /// [urgencyFlashPhase].
  double _phase = 0;

  @override
  void initState() {
    super.initState();
    _start();
  }

  @override
  void didUpdateWidget(UrgencyFlash oldWidget) {
    super.didUpdateWidget(oldWidget);
    // A `[modules.workspaces]` edit is the only thing that moves this, and
    // re-deriving the phase is what keeps the new period aligned with every
    // other bar's — which is the whole reason the phase exists.
    if (widget.period != oldWidget.period) {
      _controller.duration = widget.period;
      _start();
    }
  }

  void _start() {
    _phase = urgencyFlashPhase(DateTime.now(), widget.period);
    // Unbounded and unreversed: the breath's shape is [urgencyFlashWash]'s, so
    // the controller is a bare 0..1 sawtooth the phase can be added to. A
    // `reverse: true` repeat would run at twice this period on the way back
    // and leave nothing to add an offset to.
    _controller.repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: Stack(
        // Non-directional, so this needs no `Directionality` of its own:
        // `Positioned.fill` supplies all four edges, and the alignment is the
        // only other thing in a `Stack` that would ask for one.
        alignment: Alignment.topLeft,
        children: [
          Positioned.fill(child: widget.background),
          Positioned.fill(
            child: IgnorePointer(
              child: AnimatedBuilder(
                animation: _controller,
                builder: (context, _) => DecoratedBox(
                  decoration: BoxDecoration(
                    color: widget.color.withValues(
                      alpha: widget.color.a *
                          urgencyFlashWash((_controller.value + _phase) % 1.0),
                    ),
                    borderRadius: widget.borderRadius,
                  ),
                ),
              ),
            ),
          ),
          // Last, so the wash goes under it; unpositioned, so it is what sizes
          // the stack; and boundaried, so the wash repainting does not
          // re-record the label and the app icons.
          RepaintBoundary(child: widget.child),
        ],
      ),
    );
  }
}
