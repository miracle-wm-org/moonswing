/// Which modifier keys are down, as the compositor last said.
library;

import 'dart:ffi' as ffi;

import 'package:moonswing_core/native/ffi_util.dart';

typedef _KeymapForDisplay = ffi.Pointer<ffi.Void> Function(
    ffi.Pointer<ffi.Void> display);
final _KeymapForDisplay _gdkKeymapGetForDisplay = processLibrary
    .lookupFunction<_KeymapForDisplay, _KeymapForDisplay>(
        'gdk_keymap_get_for_display');

typedef _ModifierStateC = ffi.Uint32 Function(ffi.Pointer<ffi.Void> keymap);
typedef _ModifierStateDart = int Function(ffi.Pointer<ffi.Void> keymap);
final _ModifierStateDart _gdkKeymapGetModifierState = processLibrary
    .lookupFunction<_ModifierStateC, _ModifierStateDart>(
        'gdk_keymap_get_modifier_state');

/// Shift, Control, Mod1 (Alt), Mod4, Super and Meta — never the locks.
const int _kHeldMask = 1 | 1 << 2 | 1 << 3 | 1 << 6 | 1 << 26 | 1 << 28;

/// Whether a modifier is held down.
///
/// Flutter hears only of keys that move while a view has the keyboard, so a
/// key let go of before it got it is news to nobody. The compositor states the
/// whole set as a surface takes the keyboard, and GDK keeps it: this is true to
/// life while one of the shell's surfaces has the keyboard, and stale at any
/// other time.
bool anyModifierHeld() =>
    _gdkKeymapGetModifierState(_gdkKeymapGetForDisplay(gdkDisplayGetDefault())) &
        _kHeldMask !=
    0;
