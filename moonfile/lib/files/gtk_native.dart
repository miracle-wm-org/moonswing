// GTK, reached over `dart:ffi` from the process it is already loaded into:
// what the file clipboard and a drag out of the window need of it, and
// nothing else.
//
// A Flutter Linux window is a GTK one, so the symbols are the process's own
// and nothing is opened by name. Where they are not there — `flutter test`,
// which has no GTK — [GtkNative.instance] is null and both callers say they
// are unavailable. The other thing both need is to be on GTK's thread: the
// callbacks handed to GTK below are `NativeCallable.isolateLocal`, which may
// only be called on the thread the isolate runs on. The embedder runs Dart on
// the GLib main thread, and [GtkNative.onMainThread] is what checks that
// rather than trusts it.

import 'dart:convert';
import 'dart:ffi';

import 'package:ffi/ffi.dart';

import 'package:moonfile/files/file_offer.dart';

/// `GtkTargetEntry`: one type something is offered as.
final class GtkTargetEntry extends Struct {
  external Pointer<Utf8> target;

  @Uint32()
  external int flags;

  @Uint32()
  external int info;
}

class GtkNative {
  GtkNative._(DynamicLibrary lib)
    : gdkAtomIntern = lib
          .lookupFunction<
            Pointer<Void> Function(Pointer<Utf8>, Int32),
            Pointer<Void> Function(Pointer<Utf8>, int)
          >('gdk_atom_intern'),
      gdkDisplayGetDefault = lib
          .lookupFunction<Pointer<Void> Function(), Pointer<Void> Function()>(
            'gdk_display_get_default',
          ),
      gdkDisplayGetDefaultSeat = lib
          .lookupFunction<
            Pointer<Void> Function(Pointer<Void>),
            Pointer<Void> Function(Pointer<Void>)
          >('gdk_display_get_default_seat'),
      gdkSeatGetPointer = lib
          .lookupFunction<
            Pointer<Void> Function(Pointer<Void>),
            Pointer<Void> Function(Pointer<Void>)
          >('gdk_seat_get_pointer'),
      gdkDeviceGetWindowAtPosition = lib
          .lookupFunction<
            Pointer<Void> Function(
              Pointer<Void>,
              Pointer<Int32>,
              Pointer<Int32>,
            ),
            Pointer<Void> Function(
              Pointer<Void>,
              Pointer<Int32>,
              Pointer<Int32>,
            )
          >('gdk_device_get_window_at_position'),
      gdkWindowGetUserData = lib
          .lookupFunction<
            Void Function(Pointer<Void>, Pointer<Pointer<Void>>),
            void Function(Pointer<Void>, Pointer<Pointer<Void>>)
          >('gdk_window_get_user_data'),
      gtkClipboardGet = lib
          .lookupFunction<
            Pointer<Void> Function(Pointer<Void>),
            Pointer<Void> Function(Pointer<Void>)
          >('gtk_clipboard_get'),
      gtkClipboardSetWithData = lib
          .lookupFunction<
            Int32 Function(
              Pointer<Void>,
              Pointer<GtkTargetEntry>,
              Uint32,
              Pointer<NativeFunction<GtkClipboardGetNative>>,
              Pointer<NativeFunction<GtkClipboardClearNative>>,
              Pointer<Void>,
            ),
            int Function(
              Pointer<Void>,
              Pointer<GtkTargetEntry>,
              int,
              Pointer<NativeFunction<GtkClipboardGetNative>>,
              Pointer<NativeFunction<GtkClipboardClearNative>>,
              Pointer<Void>,
            )
          >('gtk_clipboard_set_with_data'),
      gtkClipboardClear = lib
          .lookupFunction<
            Void Function(Pointer<Void>),
            void Function(Pointer<Void>)
          >('gtk_clipboard_clear'),
      gtkClipboardRequestContents = lib
          .lookupFunction<
            Void Function(
              Pointer<Void>,
              Pointer<Void>,
              Pointer<NativeFunction<GtkClipboardReceivedNative>>,
              Pointer<Void>,
            ),
            void Function(
              Pointer<Void>,
              Pointer<Void>,
              Pointer<NativeFunction<GtkClipboardReceivedNative>>,
              Pointer<Void>,
            )
          >('gtk_clipboard_request_contents'),
      gtkSelectionDataSet = lib
          .lookupFunction<
            Void Function(
              Pointer<Void>,
              Pointer<Void>,
              Int32,
              Pointer<Uint8>,
              Int32,
            ),
            void Function(
              Pointer<Void>,
              Pointer<Void>,
              int,
              Pointer<Uint8>,
              int,
            )
          >('gtk_selection_data_set'),
      gtkSelectionDataGetTarget = lib
          .lookupFunction<
            Pointer<Void> Function(Pointer<Void>),
            Pointer<Void> Function(Pointer<Void>)
          >('gtk_selection_data_get_target'),
      gtkSelectionDataGetData = lib
          .lookupFunction<
            Pointer<Uint8> Function(Pointer<Void>),
            Pointer<Uint8> Function(Pointer<Void>)
          >('gtk_selection_data_get_data'),
      gtkSelectionDataGetLength = lib
          .lookupFunction<
            Int32 Function(Pointer<Void>),
            int Function(Pointer<Void>)
          >('gtk_selection_data_get_length'),
      gtkTargetListNew = lib
          .lookupFunction<
            Pointer<Void> Function(Pointer<GtkTargetEntry>, Uint32),
            Pointer<Void> Function(Pointer<GtkTargetEntry>, int)
          >('gtk_target_list_new'),
      gtkTargetListUnref = lib
          .lookupFunction<
            Void Function(Pointer<Void>),
            void Function(Pointer<Void>)
          >('gtk_target_list_unref'),
      gtkDragBeginWithCoordinates = lib
          .lookupFunction<
            Pointer<Void> Function(
              Pointer<Void>,
              Pointer<Void>,
              Int32,
              Int32,
              Pointer<Void>,
              Int32,
              Int32,
            ),
            Pointer<Void> Function(
              Pointer<Void>,
              Pointer<Void>,
              int,
              int,
              Pointer<Void>,
              int,
              int,
            )
          >('gtk_drag_begin_with_coordinates'),
      gtkDragSetIconName = lib
          .lookupFunction<
            Void Function(Pointer<Void>, Pointer<Utf8>, Int32, Int32),
            void Function(Pointer<Void>, Pointer<Utf8>, int, int)
          >('gtk_drag_set_icon_name'),
      gSignalConnectData = lib
          .lookupFunction<
            UnsignedLong Function(
              Pointer<Void>,
              Pointer<Utf8>,
              Pointer<Void>,
              Pointer<Void>,
              Pointer<Void>,
              Int32,
            ),
            int Function(
              Pointer<Void>,
              Pointer<Utf8>,
              Pointer<Void>,
              Pointer<Void>,
              Pointer<Void>,
              int,
            )
          >('g_signal_connect_data'),
      gSignalHandlerDisconnect = lib
          .lookupFunction<
            Void Function(Pointer<Void>, UnsignedLong),
            void Function(Pointer<Void>, int)
          >('g_signal_handler_disconnect'),
      gObjectRef = lib
          .lookupFunction<
            Pointer<Void> Function(Pointer<Void>),
            Pointer<Void> Function(Pointer<Void>)
          >('g_object_ref'),
      gObjectUnref = lib
          .lookupFunction<
            Void Function(Pointer<Void>),
            void Function(Pointer<Void>)
          >('g_object_unref'),
      gMainContextDefault = lib
          .lookupFunction<Pointer<Void> Function(), Pointer<Void> Function()>(
            'g_main_context_default',
          ),
      gMainContextIsOwner = lib
          .lookupFunction<
            Int32 Function(Pointer<Void>),
            int Function(Pointer<Void>)
          >('g_main_context_is_owner');

  /// GTK as this process has it; null where it has none.
  static final GtkNative? instance = _load();

  static GtkNative? _load() {
    try {
      return GtkNative._(DynamicLibrary.process());
    } catch (_) {
      // A symbol that is not there: no GTK, or not GTK 3.
      return null;
    }
  }

  final Pointer<Void> Function(Pointer<Utf8>, int) gdkAtomIntern;
  final Pointer<Void> Function() gdkDisplayGetDefault;
  final Pointer<Void> Function(Pointer<Void>) gdkDisplayGetDefaultSeat;
  final Pointer<Void> Function(Pointer<Void>) gdkSeatGetPointer;
  final Pointer<Void> Function(Pointer<Void>, Pointer<Int32>, Pointer<Int32>)
  gdkDeviceGetWindowAtPosition;
  final void Function(Pointer<Void>, Pointer<Pointer<Void>>)
  gdkWindowGetUserData;
  final Pointer<Void> Function(Pointer<Void>) gtkClipboardGet;
  final int Function(
    Pointer<Void>,
    Pointer<GtkTargetEntry>,
    int,
    Pointer<NativeFunction<GtkClipboardGetNative>>,
    Pointer<NativeFunction<GtkClipboardClearNative>>,
    Pointer<Void>,
  )
  gtkClipboardSetWithData;
  final void Function(Pointer<Void>) gtkClipboardClear;
  final void Function(
    Pointer<Void>,
    Pointer<Void>,
    Pointer<NativeFunction<GtkClipboardReceivedNative>>,
    Pointer<Void>,
  )
  gtkClipboardRequestContents;
  final void Function(Pointer<Void>, Pointer<Void>, int, Pointer<Uint8>, int)
  gtkSelectionDataSet;
  final Pointer<Void> Function(Pointer<Void>) gtkSelectionDataGetTarget;
  final Pointer<Uint8> Function(Pointer<Void>) gtkSelectionDataGetData;
  final int Function(Pointer<Void>) gtkSelectionDataGetLength;
  final Pointer<Void> Function(Pointer<GtkTargetEntry>, int) gtkTargetListNew;
  final void Function(Pointer<Void>) gtkTargetListUnref;
  final Pointer<Void> Function(
    Pointer<Void>,
    Pointer<Void>,
    int,
    int,
    Pointer<Void>,
    int,
    int,
  )
  gtkDragBeginWithCoordinates;
  final void Function(Pointer<Void>, Pointer<Utf8>, int, int)
  gtkDragSetIconName;
  final int Function(
    Pointer<Void>,
    Pointer<Utf8>,
    Pointer<Void>,
    Pointer<Void>,
    Pointer<Void>,
    int,
  )
  gSignalConnectData;
  final void Function(Pointer<Void>, int) gSignalHandlerDisconnect;
  final Pointer<Void> Function(Pointer<Void>) gObjectRef;
  final void Function(Pointer<Void>) gObjectUnref;
  final Pointer<Void> Function() gMainContextDefault;
  final int Function(Pointer<Void>) gMainContextIsOwner;

  /// Whether this is the thread GTK runs on, with a display to talk to: the
  /// two things anything below needs before it calls GTK at all.
  bool get onMainThread =>
      gMainContextIsOwner(gMainContextDefault()) != 0 &&
      gdkDisplayGetDefault() != nullptr;

  /// The atom for [name].
  Pointer<Void> atom(String name) {
    final native = name.toNativeUtf8();
    try {
      return gdkAtomIntern(native, 0);
    } finally {
      malloc.free(native);
    }
  }

  /// [targets] as an array GTK can read, handed to [use] and freed after:
  /// GTK copies what it is given.
  T withTargets<T>(
    List<(String, FileOfferKind)> targets,
    T Function(Pointer<GtkTargetEntry> entries, int count) use,
  ) {
    final entries = calloc<GtkTargetEntry>(targets.length);
    final names = <Pointer<Utf8>>[];
    try {
      for (var i = 0; i < targets.length; i++) {
        final name = targets[i].$1.toNativeUtf8();
        names.add(name);
        entries[i]
          ..target = name
          ..flags = 0
          ..info = targets[i].$2.index;
      }
      return use(entries, targets.length);
    } finally {
      names.forEach(malloc.free);
      calloc.free(entries);
    }
  }

  /// Answers a request for one of the offered types with [text], as the
  /// type that was asked for.
  void answer(Pointer<Void> selectionData, String text) {
    final target = gtkSelectionDataGetTarget(selectionData);
    final bytes = utf8.encode(text);
    final native = malloc<Uint8>(bytes.isEmpty ? 1 : bytes.length);
    try {
      native.asTypedList(bytes.length).setAll(0, bytes);
      gtkSelectionDataSet(selectionData, target, 8, native, bytes.length);
    } finally {
      malloc.free(native);
    }
  }
}

typedef GtkClipboardGetNative =
    Void Function(
      Pointer<Void> clipboard,
      Pointer<Void> selectionData,
      Uint32 info,
      Pointer<Void> data,
    );
typedef GtkClipboardClearNative =
    Void Function(Pointer<Void> clipboard, Pointer<Void> data);
typedef GtkClipboardReceivedNative =
    Void Function(
      Pointer<Void> clipboard,
      Pointer<Void> selectionData,
      Pointer<Void> data,
    );
