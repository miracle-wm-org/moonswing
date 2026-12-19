// The `mode` module: the window manager's binding mode, as a word on the bar —
// Default, Resize, Dragging, Moving, Overview, Locked.
//
// The module owns nothing. Each bar's button holds a lease on the one
// [BindingModeStore], which listens to miracle's `mode` event on the shell's one
// IPC connection; the button points the store at whatever connection
// [MiracleManager] holds, as the workspace row points `WorkspaceAppsStore` at
// it. Miracle-only: on any other compositor the panel leaves it out.

import 'package:flutter/widgets.dart';

import 'package:moonswing/bar_button.dart';
import 'package:moonswing/binding_mode/binding_mode_store.dart';
import 'package:moonswing/miracle_manager.dart';
import 'package:moonswing/popup.dart';
import 'package:moonswing/popup_coordinator.dart';
import 'package:moonswing/scopes.dart';
import 'package:moonswing_core/icons/shell_glyph.dart';
import 'package:moonswing_core/icons/shell_icon.dart';
import 'package:moonswing_core/module.dart';
import 'package:moonswing_core/theme/popup_effect.dart';
import 'package:moonswing_core/theme/theme_provider.dart';
import 'package:moonswing_core/theme/tokens.dart';

export 'package:moonswing/binding_mode/binding_mode_store.dart'
    show bindingModeLabel;

/// What the hover label says: the mode, and why it cannot be read when it
/// cannot.
String bindingModeTooltip({String? mode, String? error}) => [
  mode == null
      ? 'Window manager mode'
      : 'Window manager mode: ${bindingModeLabel(mode)}',
  if (error != null) ...[error, 'Click to retry'],
].join('\n');

class BindingModeButton extends StatefulWidget {
  const BindingModeButton({super.key, this.store});

  /// The store this reads. Defaults to the singleton; a widget test passes its
  /// own, which is what keeps this testable with no compositor behind it.
  final BindingModeStore? store;

  @override
  State<BindingModeButton> createState() => _BindingModeButtonState();
}

class _BindingModeButtonState extends State<BindingModeButton>
    with PopupHost<BindingModeButton> {
  BindingModeStore get _store => widget.store ?? BindingModeStore.instance;

  MiracleManager? _manager;

  /// Whether the pointer is over the button. A field, not state — see the
  /// scratchpad's.
  bool _hovered = false;

  @override
  void initState() {
    super.initState();
    _store.acquire();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // `maybeOf`: a test with no manager above it drives the store directly.
    final manager = MiracleScope.maybeOf(context);
    if (manager == _manager) return;
    _manager?.removeListener(_onManagerChanged);
    _manager = manager?..addListener(_onManagerChanged);
    if (manager != null) _store.attach(manager.connection);
  }

  @override
  void didUpdateWidget(BindingModeButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.store == widget.store) return;
    (oldWidget.store ?? BindingModeStore.instance).release();
    _store.acquire();
    final manager = _manager;
    if (manager != null) _store.attach(manager.connection);
  }

  @override
  void dispose() {
    closePopup();
    _manager?.removeListener(_onManagerChanged);
    _store.release();
    super.dispose();
  }

  void _onManagerChanged() {
    if (!mounted) return;
    // Every bar attaches the same connection; the store compares identity and
    // keeps one listener for the machine. Rebuilt even when the connection is
    // unchanged, since the manager's error is part of what is drawn.
    setState(() => _store.attach(_manager?.connection));
  }

  /// Why nothing can be read right now, or null: the store's own failure, or —
  /// with no connection at all — the manager's.
  String? _error() {
    final manager = _manager;
    if (manager != null && manager.connection == null) {
      return manager.connecting ? null : manager.lastError;
    }
    return _store.error;
  }

  void _retry() {
    final manager = _manager;
    if (manager != null && manager.connection == null) {
      manager.connect();
    } else {
      _store.retry();
    }
  }

  void _openTooltip(BuildContext context) {
    if (isPopupOpen) return;
    final store = _store;
    final manager = _manager;
    openBarPopup(
      context,
      child: ThemeProvider(
        // Listening, so a mode change or a failure while the label is up shows
        // on the label rather than on the next hover.
        child: ListenableBuilder(
          listenable: Listenable.merge([store, ?manager]),
          builder: (context, _) => TooltipLabel(
            text: bindingModeTooltip(mode: store.mode, error: _error()),
          ),
        ),
      ),
      preferredConstraints: const BoxConstraints(maxWidth: 320, maxHeight: 96),
      // A hover label displaces nothing, and never attaches to the bar — see
      // the dock's tooltip.
      policy: TransientPolicy.tooltip,
      attach: false,
      effect: PopupEffect.none,
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _store,
      builder: (context, _) {
        final mode = _store.mode;
        final error = _error();
        // Nothing read yet and nothing wrong — the first read in flight, or a
        // connect under way: no room taken, so the bar does not flash a
        // placeholder for the moment it takes.
        if (mode == null && error == null) return const SizedBox.shrink();

        final theme = ThemeScope.of(context);
        final broken = error != null;
        return MouseRegion(
          onEnter: (_) {
            _hovered = true;
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted && _hovered) _openTooltip(context);
            });
          },
          onExit: (_) {
            _hovered = false;
            closePopup();
          },
          child: BarButton(
            // A click retries only when there is something to retry; the
            // mode itself is not a control.
            onTapDown: broken ? (_) => _retry() : null,
            child: BarRotated(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 4,
                children: [
                  Text(
                    // The last mode read stays beside the warning.
                    mode == null ? '—' : bindingModeLabel(mode),
                    maxLines: 1,
                    softWrap: false,
                    style: TextStyle(
                      fontSize: ShellFontSizes.body,
                      color: broken ? theme.muted : theme.foreground,
                    ),
                  ),
                  if (broken)
                    const ShellIcon(
                      ShellGlyph.warning,
                      size: ShellFontSizes.caption,
                      color: kErrorColor,
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

final Module modeModule = Module.plain(
  configKey: 'mode',
  builder: (context) => const BindingModeButton(),
  requiresMiracle: true,
);
