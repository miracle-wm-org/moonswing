/// The process's icon theme, as GTK holds it: `GtkSettings`'
/// `gtk-icon-theme-name`.
///
/// Every themed icon the shell and its apps draw is resolved by `xdg_icons`
/// against GTK's *default* icon theme, which follows this one property. So
/// setting it is the whole of "use Papirus": the default theme reloads, emits
/// `changed`, and every `XdgIcon` on screen looks its icon up again.
///
/// The alternative — naming the theme on each lookup, which `XdgIcon(theme:)`
/// offers — has the plugin build a fresh `GtkIconTheme` per icon, re-reading
/// the theme's index (and, for a theme with no icon cache, walking its
/// directories) for every row of the launcher.
///
/// Per process, and so applied by each app that draws application icons.
/// Flutter-free, so `tool/icon_theme_spike.dart` can drive it against a real
/// GTK.
library;

import 'dart:ffi' as ffi;

import 'package:ffi/ffi.dart';

/// Where the process's icon theme is read and set. An interface so the store
/// above it is testable without GTK.
abstract interface class AppIconThemeSetting {
  /// The icon theme in effect, or null where it cannot be read.
  String? read();

  /// Makes [name] the process's icon theme, or — null — hands the choice back
  /// to the desktop's own setting. Returns whether it took.
  bool apply(String? name);
}

/// `GValue`: a type tag and two 8-byte slots. Stack-allocated by every C
/// caller, so its layout is ABI.
final class _GValue extends ffi.Struct {
  @ffi.Size()
  external int gType;

  @ffi.Uint64()
  external int data0;

  @ffi.Uint64()
  external int data1;
}

/// `G_TYPE_STRING`: fundamental type 16, shifted as `G_TYPE_MAKE_FUNDAMENTAL`
/// shifts it.
const int _gTypeString = 16 << 2;

const String _kProperty = 'gtk-icon-theme-name';

typedef _SettingsGetDefaultC = ffi.Pointer<ffi.Void> Function();
typedef _SettingsGetDefault = ffi.Pointer<ffi.Void> Function();

typedef _SettingsResetPropertyC =
    ffi.Void Function(ffi.Pointer<ffi.Void>, ffi.Pointer<Utf8>);
typedef _SettingsResetProperty =
    void Function(ffi.Pointer<ffi.Void>, ffi.Pointer<Utf8>);

typedef _ObjectPropertyC =
    ffi.Void Function(
      ffi.Pointer<ffi.Void>,
      ffi.Pointer<Utf8>,
      ffi.Pointer<_GValue>,
    );
typedef _ObjectProperty =
    void Function(
      ffi.Pointer<ffi.Void>,
      ffi.Pointer<Utf8>,
      ffi.Pointer<_GValue>,
    );

typedef _ValueInitC =
    ffi.Pointer<_GValue> Function(ffi.Pointer<_GValue>, ffi.Size);
typedef _ValueInit = ffi.Pointer<_GValue> Function(ffi.Pointer<_GValue>, int);

typedef _ValueSetStringC =
    ffi.Void Function(ffi.Pointer<_GValue>, ffi.Pointer<Utf8>);
typedef _ValueSetString =
    void Function(ffi.Pointer<_GValue>, ffi.Pointer<Utf8>);

typedef _ValueGetStringC = ffi.Pointer<Utf8> Function(ffi.Pointer<_GValue>);
typedef _ValueGetString = ffi.Pointer<Utf8> Function(ffi.Pointer<_GValue>);

typedef _ValueUnsetC = ffi.Void Function(ffi.Pointer<_GValue>);
typedef _ValueUnset = void Function(ffi.Pointer<_GValue>);

/// The real one, over the GTK already loaded into the process.
///
/// Must be called on the thread GTK runs on — which the Dart UI isolate's is.
/// Every failure is an answer rather than a throw: a process with no GTK
/// (`flutter_tester`), or GTK with no display, has no icon theme to set, and
/// the caller carries on with whatever icons it gets.
class GtkAppIconThemeSetting implements AppIconThemeSetting {
  /// [library] is where GTK's symbols are looked up: the running process
  /// unless a tool passes the library it opened itself.
  GtkAppIconThemeSetting({ffi.DynamicLibrary? library})
    : _library = library ?? ffi.DynamicLibrary.process();

  final ffi.DynamicLibrary _library;

  // Looked up on first use, so constructing one costs nothing and a process
  // without GTK fails at the call, inside a `try`.
  late final _settingsGetDefault = _library
      .lookupFunction<_SettingsGetDefaultC, _SettingsGetDefault>(
        'gtk_settings_get_default',
      );
  late final _settingsResetProperty = _library
      .lookupFunction<_SettingsResetPropertyC, _SettingsResetProperty>(
        'gtk_settings_reset_property',
      );
  late final _objectSetProperty = _library
      .lookupFunction<_ObjectPropertyC, _ObjectProperty>(
        'g_object_set_property',
      );
  late final _objectGetProperty = _library
      .lookupFunction<_ObjectPropertyC, _ObjectProperty>(
        'g_object_get_property',
      );
  late final _valueInit = _library.lookupFunction<_ValueInitC, _ValueInit>(
    'g_value_init',
  );
  late final _valueSetString = _library
      .lookupFunction<_ValueSetStringC, _ValueSetString>('g_value_set_string');
  late final _valueGetString = _library
      .lookupFunction<_ValueGetStringC, _ValueGetString>('g_value_get_string');
  late final _valueUnset = _library.lookupFunction<_ValueUnsetC, _ValueUnset>(
    'g_value_unset',
  );

  @override
  String? read() {
    try {
      final settings = _settingsGetDefault();
      if (settings == ffi.nullptr) return null;
      return using((arena) {
        // Zero-filled, which is what `g_value_init` asks of its argument.
        final value = arena<_GValue>();
        _valueInit(value, _gTypeString);
        try {
          _objectGetProperty(
            settings,
            _kProperty.toNativeUtf8(allocator: arena),
            value,
          );
          // Owned by the value: copied out before the unset frees it.
          final name = _valueGetString(value);
          if (name == ffi.nullptr) return null;
          final text = name.toDartString();
          return text.isEmpty ? null : text;
        } finally {
          _valueUnset(value);
        }
      });
    } catch (_) {
      return null;
    }
  }

  @override
  bool apply(String? name) {
    try {
      final settings = _settingsGetDefault();
      if (settings == ffi.nullptr) return false;
      using((arena) {
        final property = _kProperty.toNativeUtf8(allocator: arena);
        if (name == null) {
          // Not "set it to what the desktop says now": an application-set
          // value outranks the desktop's for good, so this process would stop
          // following a later change there. Resetting drops the override.
          _settingsResetProperty(settings, property);
          return;
        }
        final value = arena<_GValue>();
        _valueInit(value, _gTypeString);
        try {
          // Copied by the value, and again by the settings object.
          _valueSetString(value, name.toNativeUtf8(allocator: arena));
          _objectSetProperty(settings, property, value);
        } finally {
          _valueUnset(value);
        }
      });
      return true;
    } catch (_) {
      return false;
    }
  }
}
