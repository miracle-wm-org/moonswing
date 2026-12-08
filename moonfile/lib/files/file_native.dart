// The two things the file manager needs of libc that dart:io has no word
// for: setting a file's permission bits, and the user's id.

import 'dart:ffi';

import 'package:ffi/ffi.dart';

typedef _ChmodNative = Int32 Function(Pointer<Utf8> path, Uint32 mode);
typedef _Chmod = int Function(Pointer<Utf8> path, int mode);
typedef _GetuidNative = Uint32 Function();
typedef _Getuid = int Function();

final _Chmod? _chmod = _lookup(
  () => DynamicLibrary.process().lookupFunction<_ChmodNative, _Chmod>('chmod'),
);
final _Getuid? _getuid = _lookup(
  () =>
      DynamicLibrary.process().lookupFunction<_GetuidNative, _Getuid>('getuid'),
);

T? _lookup<T>(T Function() find) {
  try {
    return find();
  } catch (_) {
    return null;
  }
}

/// Sets [path]'s permission bits to [mode]'s, and answers whether it did. A
/// copy that keeps the wrong permissions is still a copy, so a failure here
/// is never one of the operation's.
bool setFileMode(String path, int mode) {
  final chmod = _chmod;
  if (chmod == null) return false;
  final native = path.toNativeUtf8();
  try {
    return chmod(native, mode & 0xFFF) == 0;
  } finally {
    malloc.free(native);
  }
}

/// The user's numeric id, which a volume's trash directory is named for.
/// Null where libc could not be asked.
int? currentUserId() => _getuid?.call();
