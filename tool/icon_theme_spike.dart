// Drives `icon_theme` against a real GTK, which no test can: flutter_tester
// links none.
//
//   dart run tool/icon_theme_spike.dart              # what Settings would list
//   dart run tool/icon_theme_spike.dart Papirus      # apply it, look icons up
//
// With a theme named it sets GTK's icon theme the way the shell does, asks
// GTK where a few icons now come from, then hands the choice back and asks
// again — so the output shows the override taking and the reset undoing it.
// Needs a display (`xvfb-run -a` will do).

import 'dart:ffi' as ffi;
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:moonswing_core/app_icon_theme/gtk_icon_theme_setting.dart';
import 'package:moonswing_core/app_icon_theme/icon_theme_catalog.dart';

typedef _InitCheckC =
    ffi.Int Function(ffi.Pointer<ffi.Void>, ffi.Pointer<ffi.Void>);
typedef _InitCheck = int Function(ffi.Pointer<ffi.Void>, ffi.Pointer<ffi.Void>);
typedef _GetDefaultC = ffi.Pointer<ffi.Void> Function();
typedef _GetDefault = ffi.Pointer<ffi.Void> Function();
typedef _LookupC =
    ffi.Pointer<ffi.Void> Function(
      ffi.Pointer<ffi.Void>,
      ffi.Pointer<Utf8>,
      ffi.Int,
      ffi.Int,
    );
typedef _Lookup =
    ffi.Pointer<ffi.Void> Function(
      ffi.Pointer<ffi.Void>,
      ffi.Pointer<Utf8>,
      int,
      int,
    );
typedef _FilenameC = ffi.Pointer<Utf8> Function(ffi.Pointer<ffi.Void>);
typedef _Filename = ffi.Pointer<Utf8> Function(ffi.Pointer<ffi.Void>);
typedef _UnrefC = ffi.Void Function(ffi.Pointer<ffi.Void>);
typedef _Unref = void Function(ffi.Pointer<ffi.Void>);
typedef _IterateC = ffi.Int Function(ffi.Pointer<ffi.Void>, ffi.Int);
typedef _Iterate = int Function(ffi.Pointer<ffi.Void>, int);

void main(List<String> arguments) {
  if (arguments.isEmpty) {
    stdout.writeln('search path:');
    for (final dir in iconThemeSearchPath()) {
      stdout.writeln('  $dir');
    }
    stdout.writeln('installed:');
    for (final theme in listIconThemes()) {
      stdout.writeln(
        '  ${theme.id}  "${theme.name}"  ${theme.previews.length} previews',
      );
      for (final path in theme.previews) {
        stdout.writeln('      $path');
      }
    }
    return;
  }

  final name = arguments.first;
  final gtk = ffi.DynamicLibrary.open('libgtk-3.so.0');
  final initCheck = gtk.lookupFunction<_InitCheckC, _InitCheck>(
    'gtk_init_check',
  );
  if (initCheck(ffi.nullptr, ffi.nullptr) == 0) {
    stderr.writeln('no display: run under a compositor, or xvfb-run -a');
    exitCode = 2;
    return;
  }
  final themeDefault = gtk.lookupFunction<_GetDefaultC, _GetDefault>(
    'gtk_icon_theme_get_default',
  );
  final lookup = gtk.lookupFunction<_LookupC, _Lookup>(
    'gtk_icon_theme_lookup_icon',
  );
  final filename = gtk.lookupFunction<_FilenameC, _Filename>(
    'gtk_icon_info_get_filename',
  );
  final unref = gtk.lookupFunction<_UnrefC, _Unref>('g_object_unref');
  final iterate = gtk.lookupFunction<_IterateC, _Iterate>(
    'g_main_context_iteration',
  );

  /// Where GTK's default theme — the one `xdg_icons` asks — finds [icon].
  String where(String icon) => using((arena) {
    final info = lookup(
      themeDefault(),
      icon.toNativeUtf8(allocator: arena),
      48,
      0,
    );
    if (info == ffi.nullptr) return '(not found)';
    try {
      final path = filename(info);
      return path == ffi.nullptr ? '(no file)' : path.toDartString();
    } finally {
      unref(info);
    }
  });

  void report(String heading, AppIconThemeSetting setting) {
    // The default theme reloads from an idle: let it run.
    while (iterate(ffi.nullptr, 0) != 0) {}
    stdout.writeln('$heading — gtk-icon-theme-name = ${setting.read()}');
    for (final icon in const ['folder', 'firefox', 'utilities-terminal']) {
      stdout.writeln('  $icon -> ${where(icon)}');
    }
  }

  final setting = GtkAppIconThemeSetting(library: gtk);
  report('before', setting);
  stdout.writeln('installed: ${iconThemeInstalled(name)}');
  stdout.writeln('apply($name) -> ${setting.apply(name)}');
  report('applied', setting);
  stdout.writeln('apply(null) -> ${setting.apply(null)}');
  report('reset', setting);
}
