/// Asking for a file: everything another package needs of Moonfile.
///
/// `showFilePicker` floats the chooser in the caller's own window;
/// `FilePickerWindow` is the same card for a window of its own. A program
/// outside this process runs `moonfile --pick` instead.
library;

export 'package:moonfile/files/file_filter.dart' show FilePickerFilter;
export 'package:moonfile/picker/file_picker.dart';
export 'package:moonfile/picker/file_picker_request.dart';
