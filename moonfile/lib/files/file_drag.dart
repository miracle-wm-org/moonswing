// Dragging files out of the window, onto another program.
//
// Flutter's Linux embedder has no drag and drop, so the drag is GTK's own —
// the window is a GTK one — started from the press Flutter is still in the
// middle of. Once it starts, the pointer is the session's: the compositor
// stops sending this window events, the engine cancels the press it was
// tracking when the pointer next comes back, and where the files end up is
// between the session and whatever they were dropped on.
//
// The files are offered as `text/uri-list` and as text (`file_offer.dart`),
// to be copied, moved or linked as the drop's owner chooses: a file manager
// moves or copies them itself, an editor opens them, a terminal takes the
// paths. A move is the other program's to make — nothing here deletes a file
// because a drop said it had been taken — and the folder's own watch is what
// shows it gone.
//
// Asked for by Moonfile's own window. The default source starts nothing,
// which is what a browser embedded in the shell or in Settings gets, and
// what a test gets.

import 'dart:ffi';

import 'package:ffi/ffi.dart';

import 'package:moonfile/files/file_offer.dart';
import 'package:moonfile/files/gtk_native.dart';

/// How a drag out of the window is started.
abstract class FileDragSource {
  const FileDragSource();

  /// The one every browser in the process shares: nothing, until a process
  /// that can drag sets one.
  static FileDragSource instance = const NoFileDrag();

  /// Whether a drag could start at all. False leaves a press and a pull on
  /// an entry meaning what they meant before.
  bool get available;

  /// Starts dragging [paths] from under the pointer, whose primary button
  /// is down. Answers whether a drag began.
  bool start(List<String> paths);
}

/// No way to drag out: a pull on an entry starts nothing.
class NoFileDrag extends FileDragSource {
  const NoFileDrag();

  @override
  bool get available => false;

  @override
  bool start(List<String> paths) => false;
}

// GdkDragAction.
const int _kActionCopy = 1 << 1;
const int _kActionMove = 1 << 2;
const int _kActionLink = 1 << 3;

typedef _DragDataGetNative =
    Void Function(
      Pointer<Void> widget,
      Pointer<Void> context,
      Pointer<Void> selectionData,
      Uint32 info,
      Uint32 time,
      Pointer<Void> data,
    );
typedef _DragEndNative =
    Void Function(Pointer<Void> widget, Pointer<Void> context, Pointer<Void>);

/// A GTK drag from the widget under the pointer.
class GtkFileDragSource extends FileDragSource {
  GtkFileDragSource();

  // Connected for the length of one drag, and kept for the next.
  late final NativeCallable<_DragDataGetNative> _dataGet =
      NativeCallable.isolateLocal(_onDataGet);
  late final NativeCallable<_DragEndNative> _end = NativeCallable.isolateLocal(
    _onEnd,
  );

  /// The drag under way: the widget it is from, the handlers on it, and
  /// what is being dragged.
  ({Pointer<Void> widget, List<int> handlers, List<String> paths})? _active;

  @override
  bool get available => GtkNative.instance?.onMainThread ?? false;

  @override
  bool start(List<String> paths) {
    final gtk = GtkNative.instance;
    if (gtk == null || !gtk.onMainThread || paths.isEmpty) return false;
    // A pull needs a press, and there is one pointer: a drag still on the
    // books when the next begins is one the session never took up (a press
    // it no longer counted as the last thing that happened), and so never
    // said was over.
    _finish(gtk);
    final widget = _widgetUnderPointer(gtk);
    if (widget == nullptr) return false;

    // The widget is what GTK asks for the data and tells of the end, so it
    // is listened to before the drag exists and held until it is over.
    gtk.gObjectRef(widget);
    final handlers = [
      _connect(gtk, widget, 'drag-data-get', _dataGet.nativeFunction.cast()),
      _connect(gtk, widget, 'drag-end', _end.nativeFunction.cast()),
    ];
    _active = (widget: widget, handlers: handlers, paths: List.of(paths));

    final targets = dragOfferTargets();
    final list = gtk.withTargets(targets, gtk.gtkTargetListNew);
    // No event to hand over — the press went to the engine, long ago by
    // GTK's reckoning — so GTK takes the seat's pointer, and GDK the serial
    // of the last input it saw, which is that press.
    final context = gtk.gtkDragBeginWithCoordinates(
      widget,
      list,
      _kActionCopy | _kActionMove | _kActionLink,
      1,
      nullptr,
      -1,
      -1,
    );
    gtk.gtkTargetListUnref(list);
    if (context == nullptr) {
      _finish(gtk);
      return false;
    }
    final icon = 'text-x-generic'.toNativeUtf8();
    gtk.gtkDragSetIconName(context, icon, 0, 0);
    malloc.free(icon);
    return true;
  }

  /// The GTK widget the pointer is over: the one whose window GDK says the
  /// pointer is in, which is how GTK itself finds an event's widget. Null
  /// when the pointer is over no window of this process.
  Pointer<Void> _widgetUnderPointer(GtkNative gtk) {
    final display = gtk.gdkDisplayGetDefault();
    if (display == nullptr) return nullptr;
    final seat = gtk.gdkDisplayGetDefaultSeat(display);
    if (seat == nullptr) return nullptr;
    final pointer = gtk.gdkSeatGetPointer(seat);
    if (pointer == nullptr) return nullptr;
    final window = gtk.gdkDeviceGetWindowAtPosition(pointer, nullptr, nullptr);
    if (window == nullptr) return nullptr;
    final out = calloc<Pointer<Void>>();
    try {
      gtk.gdkWindowGetUserData(window, out);
      return out.value;
    } finally {
      calloc.free(out);
    }
  }

  int _connect(
    GtkNative gtk,
    Pointer<Void> widget,
    String signal,
    Pointer<Void> handler,
  ) {
    final name = signal.toNativeUtf8();
    try {
      return gtk.gSignalConnectData(widget, name, handler, nullptr, nullptr, 0);
    } finally {
      malloc.free(name);
    }
  }

  void _onDataGet(
    Pointer<Void> widget,
    Pointer<Void> context,
    Pointer<Void> selectionData,
    int info,
    int time,
    Pointer<Void> data,
  ) {
    final active = _active;
    final gtk = GtkNative.instance;
    if (active == null || gtk == null) return;
    if (info < 0 || info >= FileOfferKind.values.length) return;
    gtk.answer(
      selectionData,
      encodeFileOffer(FileOfferKind.values[info], active.paths),
    );
  }

  void _onEnd(Pointer<Void> widget, Pointer<Void> context, Pointer<Void> _) {
    final gtk = GtkNative.instance;
    if (gtk != null) _finish(gtk);
  }

  void _finish(GtkNative gtk) {
    final active = _active;
    if (active == null) return;
    _active = null;
    for (final handler in active.handlers) {
      if (handler != 0) gtk.gSignalHandlerDisconnect(active.widget, handler);
    }
    gtk.gObjectUnref(active.widget);
  }
}
