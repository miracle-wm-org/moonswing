import 'package:flutter/foundation.dart';

import 'package:moonfile/picker.dart';
import 'package:moonswing_core/request_controller.dart';

/// The seam between "a surface that cannot host a modal wants a file picker" and
/// `_MoonswingRootState`, which owns the windows.
///
/// `showFilePicker` floats the chooser in the nearest root [Overlay], which is
/// fine inside the settings overlay and useless on the desktop: the background
/// surface is on the *background* layer, so a chooser drawn there would be
/// under every application window. The root puts a `FilePickerWindow` on the
/// overlay layer instead.
///
/// [pick] resolves to the chosen absolute paths, or null when cancelled — the
/// decline/supersede/teardown rules are [RequestController]'s.
///
/// The request and the chooser are Moonfile's (`package:moonfile/picker.dart`);
/// only this seam is the shell's, because only the shell has a root to ask.
class FilePickerController
    extends RequestController<FilePickerRequest, List<String>> {
  FilePickerController._();

  static final FilePickerController instance = FilePickerController._();

  @visibleForTesting
  factory FilePickerController.forTesting() => FilePickerController._();
}
