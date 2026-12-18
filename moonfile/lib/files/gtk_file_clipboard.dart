// The session's clipboard through GTK, for a window that has the keyboard:
// the copied files offered as every type a program might ask for them by
// (`file_offer.dart`), and answered from this process for as long as they
// are what the clipboard holds.
//
// This is what makes a file copied here paste into VS Code's or Zed's file
// tree: those read `text/uri-list`, and `wl-copy` — the other way to the
// clipboard — can offer one type, which has to be the file managers' own.
// It is asked for by Moonfile's window and by nothing embedded in the shell,
// whose surfaces mostly have no keyboard focus: a compositor takes a
// selection only from the client that has it.
//
// Reading goes through GTK first as well, so a paste needs no `wl-paste`;
// what GTK cannot answer falls through to the clipboard handed in.

import 'dart:async';
import 'dart:convert';
import 'dart:ffi';

import 'package:moonfile/files/file_clipboard.dart';
import 'package:moonfile/files/file_offer.dart';
import 'package:moonfile/files/gtk_native.dart';

class GtkFileClipboard implements OwnedFileClipboard {
  GtkFileClipboard({SystemFileClipboard? fallback})
    : _fallback = fallback ?? const WlClipboard();

  final SystemFileClipboard _fallback;

  /// Whether GTK can be reached from here at all.
  bool get available => GtkNative.instance?.onMainThread ?? false;

  /// What this process has on the clipboard; null once somebody else has
  /// copied something.
  FileClip? _held;

  /// Which write [_held] is, handed to GTK with it: GTK tells the old
  /// write it is cleared when a new one replaces it, and that is not the
  /// clipboard being lost.
  int _generation = 0;

  void Function()? _onLost;

  @override
  set onLost(void Function()? callback) => _onLost = callback;

  @override
  bool get owns => _held != null;

  // GTK keeps these for as long as it may call them, which is until the
  // clipboard is somebody else's; they are made once and never closed.
  late final NativeCallable<GtkClipboardGetNative> _get =
      NativeCallable.isolateLocal(_onGet);
  late final NativeCallable<GtkClipboardClearNative> _clear =
      NativeCallable.isolateLocal(_onClear);
  late final NativeCallable<GtkClipboardReceivedNative> _received =
      NativeCallable.isolateLocal(_onReceived);

  final Map<int, Completer<String?>> _reads = {};
  int _nextRead = 1;

  Pointer<Void> _clipboard(GtkNative gtk) =>
      gtk.gtkClipboardGet(gtk.atom('CLIPBOARD'));

  @override
  Future<bool> write(FileClip clip) async {
    final gtk = GtkNative.instance;
    if (gtk == null || !gtk.onMainThread) return _fallback.write(clip);
    if (clip.isEmpty) {
      // Emptied — a cut that has been pasted. Only what is this process's
      // can be given up through GTK; anybody else's is `wl-copy`'s to
      // replace.
      if (_held == null) return _fallback.write(clip);
      // Clearing tells this write it is cleared, which is `_onClear`'s to
      // hear as the clipboard having gone.
      gtk.gtkClipboardClear(_clipboard(gtk));
      return true;
    }
    final generation = ++_generation;
    final set = gtk.withTargets(
      clipboardOfferTargets(cut: clip.cut),
      (entries, count) => gtk.gtkClipboardSetWithData(
        _clipboard(gtk),
        entries,
        count,
        _get.nativeFunction,
        _clear.nativeFunction,
        Pointer.fromAddress(generation),
      ),
    );
    if (set == 0) return false;
    _held = clip;
    return true;
  }

  void _onGet(
    Pointer<Void> clipboard,
    Pointer<Void> selectionData,
    int info,
    Pointer<Void> data,
  ) {
    final clip = _held;
    final gtk = GtkNative.instance;
    if (clip == null || gtk == null) return;
    if (info < 0 || info >= FileOfferKind.values.length) return;
    gtk.answer(
      selectionData,
      encodeFileOffer(FileOfferKind.values[info], clip.paths, cut: clip.cut),
    );
  }

  void _onClear(Pointer<Void> clipboard, Pointer<Void> data) {
    // An older write, cleared by the one that replaced it.
    if (data.address != _generation) return;
    _held = null;
    _onLost?.call();
  }

  @override
  Future<FileClip?> read() async {
    final held = _held;
    if (held != null) return held;
    final gtk = GtkNative.instance;
    if (gtk != null && gtk.onMainThread) {
      for (final type in const [kCopiedFilesType, kUriListType]) {
        final text = await _request(gtk, type);
        final clip = text == null ? null : FileClip.decode(text);
        if (clip != null) return clip;
      }
    }
    return _fallback.read();
  }

  /// What the clipboard holds as [type]; null when it is not offered as
  /// that, or its owner does not answer.
  Future<String?> _request(GtkNative gtk, String type) {
    final id = _nextRead++;
    final completer = Completer<String?>();
    _reads[id] = completer;
    gtk.gtkClipboardRequestContents(
      _clipboard(gtk),
      gtk.atom(type),
      _received.nativeFunction,
      Pointer.fromAddress(id),
    );
    return completer.future.timeout(
      const Duration(seconds: 2),
      onTimeout: () {
        _reads.remove(id);
        return null;
      },
    );
  }

  void _onReceived(
    Pointer<Void> clipboard,
    Pointer<Void> selectionData,
    Pointer<Void> data,
  ) {
    final completer = _reads.remove(data.address);
    final gtk = GtkNative.instance;
    if (completer == null || completer.isCompleted || gtk == null) return;
    final length = gtk.gtkSelectionDataGetLength(selectionData);
    final bytes = gtk.gtkSelectionDataGetData(selectionData);
    if (length <= 0 || bytes == nullptr) {
      completer.complete(null);
      return;
    }
    // Copied out before this returns: the data is GTK's, and freed after.
    completer.complete(
      utf8.decode(bytes.asTypedList(length).toList(), allowMalformed: true),
    );
  }
}
