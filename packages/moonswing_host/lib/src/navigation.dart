// Back and forward between an app's pages, on the mouse's own buttons: the
// thumb buttons a browser and every GTK file manager step through history with.
//
// Two pieces. `MoonswingHistory` is the record — a `ValueNotifier` of the page
// showing, with the pages it came from and the ones a Back left behind.
// `MoonswingMouseNavigation` is where the buttons are heard: the outermost one
// in a window listens to every press in it, wherever the pointer is, and asks
// the ones nested inside it first — a page's own drill-down (a nested
// `Navigator`, a folder in view) backs out before the app's page does.

import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

/// The most steps a [MoonswingHistory] remembers back.
const int kMoonswingHistoryLimit = 50;

/// The page an app is showing, and the way back and forward from it.
///
/// Setting [value] is a step: the page left is remembered behind it and
/// whatever was ahead is forgotten, as a browser does. Setting it to the page
/// already showing is nothing. [back] and [forward] move along what is
/// remembered without adding to it.
class MoonswingHistory<T> extends ValueNotifier<T> {
  MoonswingHistory(super.value, {this.limit = kMoonswingHistoryLimit});

  /// The most pages remembered behind the one showing; the oldest go first.
  final int limit;

  final List<T> _back = [];
  final List<T> _forward = [];

  bool get canGoBack => _back.isNotEmpty;
  bool get canGoForward => _forward.isNotEmpty;

  @override
  set value(T page) {
    if (page == value) return;
    _back.add(value);
    if (_back.length > limit) _back.removeAt(0);
    _forward.clear();
    super.value = page;
  }

  /// Back to the page before; false, and nothing moved, when there is none.
  bool back() {
    if (_back.isEmpty) return false;
    _forward.add(value);
    super.value = _back.removeLast();
    return true;
  }

  /// Forward to the page a [back] left; false when there is none.
  bool forward() {
    if (_forward.isEmpty) return false;
    _back.add(value);
    super.value = _forward.removeLast();
    return true;
  }
}

/// Answers a back or forward button: whether it went anywhere.
typedef MoonswingNavigate = bool Function();

/// The mouse's back and forward buttons, anywhere over [child].
///
/// The outermost one in a window is the one that listens — to every press
/// over it, whatever is under the pointer, since a back button is the app's
/// and not the control's. It asks the ones nested inside it first, newest
/// first, and each answers through [onBack] or [onForward] whether it moved;
/// the first that did ends it, and the outermost's own is asked last. So a
/// page with places of its own nests one around them, answering false where
/// it has nowhere to go, and the app's page history is the last word.
///
/// A nested one that must not let a press past it (a browser in a dialog,
/// whose app is behind it) answers true even where it went nowhere.
class MoonswingMouseNavigation extends StatefulWidget {
  const MoonswingMouseNavigation({
    super.key,
    this.onBack,
    this.onForward,
    required this.child,
  });

  /// Over [history]: its [MoonswingHistory.back] and
  /// [MoonswingHistory.forward].
  MoonswingMouseNavigation.history(
    MoonswingHistory<Object?> history, {
    super.key,
    required this.child,
  }) : onBack = history.back,
       onForward = history.forward;

  final MoonswingNavigate? onBack;
  final MoonswingNavigate? onForward;
  final Widget child;

  @override
  State<MoonswingMouseNavigation> createState() =>
      _MoonswingMouseNavigationState();
}

class _MoonswingMouseNavigationState extends State<MoonswingMouseNavigation> {
  /// The one this is nested in, which listens on its behalf; null for the
  /// outermost.
  _MoonswingMouseNavigationState? _outer;

  /// The ones nested in this, in the order they came.
  final List<_MoonswingMouseNavigationState> _inner = [];

  /// The buttons each pointer held at its last event, so a button pressed
  /// while another is held — which arrives as a move — is heard as a press.
  final Map<int, int> _held = {};

  /// The last press acted on, by whichever window's listener: two outermost
  /// ones can share a hit path where a float in an `Overlay` lies over the
  /// page beside it, and a press must move only one of them.
  static Object? _lastTaken;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // No dependency: which one is outside never changes what this builds.
    final outer = context
        .getInheritedWidgetOfExactType<_MouseNavigationScope>()
        ?.state;
    if (identical(outer, _outer)) return;
    _outer?._inner.remove(this);
    _outer = outer;
    outer?._inner.add(this);
  }

  @override
  void dispose() {
    _outer?._inner.remove(this);
    super.dispose();
  }

  bool _back() {
    for (final inner in _inner.reversed.toList()) {
      if (inner._back()) return true;
    }
    return widget.onBack?.call() ?? false;
  }

  bool _forward() {
    for (final inner in _inner.reversed.toList()) {
      if (inner._forward()) return true;
    }
    return widget.onForward?.call() ?? false;
  }

  void _onPointer(PointerEvent event) {
    if (event.kind != PointerDeviceKind.mouse) return;
    final before = _held[event.pointer] ?? 0;
    final now = event is PointerUpEvent || event is PointerCancelEvent
        ? 0
        : event.buttons;
    if (now == 0) {
      _held.remove(event.pointer);
    } else {
      _held[event.pointer] = now;
    }
    // A nested one is asked by the outermost, never acts on its own.
    if (_outer != null) return;
    final pressed = now & ~before;
    if (pressed & (kBackMouseButton | kForwardMouseButton) == 0) return;
    // The same press, however each listener was handed it.
    final press = event.original ?? event;
    if (identical(press, _lastTaken)) return;
    _lastTaken = press;
    if (pressed & kBackMouseButton != 0) {
      _back();
    } else {
      _forward();
    }
  }

  @override
  Widget build(BuildContext context) => Listener(
    // Always in the tree, nested or not, so a change of nesting moves no
    // element under it. Translucent: it hears presses over every control
    // and over nothing, and takes none from anything.
    behavior: HitTestBehavior.translucent,
    onPointerDown: _onPointer,
    onPointerMove: _onPointer,
    onPointerUp: _onPointer,
    onPointerCancel: _onPointer,
    child: _MouseNavigationScope(state: this, child: widget.child),
  );
}

class _MouseNavigationScope extends InheritedWidget {
  const _MouseNavigationScope({required this.state, required super.child});

  final _MoonswingMouseNavigationState state;

  @override
  bool updateShouldNotify(_MouseNavigationScope oldWidget) => false;
}

/// Back and forward over a nested [Navigator] whose pages can be made again:
/// given to it as an observer, [back] pops and [forward] pushes again what a
/// pop took off.
///
/// [remake] is asked, as a route comes off, for a fresh route showing the
/// same page — a popped route is spent — or null where it cannot say, which
/// forgets the way forward. A push other than [forward]'s forgets it too.
class MoonswingNavigatorHistory extends NavigatorObserver {
  MoonswingNavigatorHistory({required this.remake});

  final Route<Object?>? Function(Route<Object?> popped) remake;

  final List<Route<Object?>> _forward = [];
  bool _replaying = false;

  bool get canGoForward => _forward.isNotEmpty;

  /// Pops the page showing; false where it is the first.
  bool back() {
    final navigator = this.navigator;
    if (navigator == null || !navigator.canPop()) return false;
    navigator.pop();
    return true;
  }

  /// Pushes again the page the last [back] (or any pop) took off.
  bool forward() {
    final navigator = this.navigator;
    if (navigator == null || _forward.isEmpty) return false;
    _replaying = true;
    try {
      navigator.push(_forward.removeLast());
    } finally {
      _replaying = false;
    }
    return true;
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (!_replaying) _forward.clear();
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    final again = remake(route);
    if (again == null) {
      _forward.clear();
    } else {
      _forward.add(again);
    }
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _forward.clear();

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) =>
      _forward.clear();
}
