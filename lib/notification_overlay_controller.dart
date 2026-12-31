import 'package:flutter/foundation.dart';

import 'package:moonswing_core/request_controller.dart';

/// The seam between anything that wants the notification overlay open and
/// `_MoonswingRootState`, which owns every window.
///
/// Two things ask for it and neither can create the window: the bell module,
/// deep inside a panel's widget tree, and the floating badge, a root-owned
/// surface with no widget ancestry in common with the bell at all. The overlay
/// used to be the bell's, which is exactly what a second trigger cannot reach.
///
/// Making the root the owner is also what makes there be *one*: two hosts each
/// opening their own copy would stack two overlays.
class NotificationOverlayController extends SignalController {
  NotificationOverlayController._();

  static final NotificationOverlayController instance =
      NotificationOverlayController._();

  @visibleForTesting
  factory NotificationOverlayController.forTesting() =>
      NotificationOverlayController._();

  final ValueNotifier<bool> _open = ValueNotifier(false);

  /// Whether the root currently has the overlay up.
  ///
  /// A `ValueListenable` of its own rather than state on this notifier, and that
  /// separation is load-bearing: the root *listens* to this controller for the
  /// toggle, so publishing the open state through the same `notifyListeners`
  /// would have the root's own write come back in as a second toggle.
  ValueListenable<bool> get isOpen => _open;

  /// Root-only. Called when the overlay's window is created and again once its
  /// exit animation has torn it down — never by a trigger, which asks with
  /// [toggle] and lets the root decide.
  void setOpen(bool value) => _open.value = value;

  /// The connector name of the output the last [toggle] came from, or null
  /// when the caller did not know it — a shortcut, or a bar whose output is
  /// still being enumerated — and the compositor then picks the focused one.
  String? get output => _output;
  String? _output;

  /// Asks the shell to open the overlay on [output], or to close it if it is
  /// already up. The root decides which — the controller carries no window
  /// state beyond the flag it is *told*.
  void toggle({String? output}) {
    _output = output;
    signal();
  }

  @override
  void dispose() {
    _open.dispose();
    super.dispose();
  }
}
