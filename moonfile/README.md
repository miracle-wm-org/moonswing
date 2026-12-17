# Moonfile

Moonswing's file manager, and the chooser every other program on the desktop
asks for a file with.

```sh
flutter run -d linux                  # the file manager
flutter run -d linux -a ~/Pictures    # at a folder
flutter test
```

```sh
moonfile                      # the home folder
moonfile ~/Pictures           # a folder
moonfile ~/notes.txt          # a file's folder, with the file selected
moonfile trash:///            # the trash

moonfile --pick                                   # choose a file: its path is printed
moonfile --pick --multiple --filter 'Images:image/*' --filter 'All files:*'
moonfile --pick --directory                       # choose a folder
moonfile --pick --save --name report.pdf          # choose where to save
moonfile --help
```

`--pick` exits with 1, having printed nothing, when the chooser was cancelled.

## Layout

| Directory | What it is |
|---|---|
| `lib/files/` | The model, Flutter-free but for `ChangeNotifier`: listing, sorting, the copy/move/trash engine, the freedesktop trash, places and bookmarks, the search of the whole disk, the file clipboard and the drag out of the window (and the GTK both go through, over `dart:ffi`), saved preferences |
| `lib/browser/` | The browser: its controller, and the widgets — toolbar and path bar, tiles and list, menus, dialogs, status line |
| `lib/picker/`, `lib/picker.dart` | The chooser for a surface in this process: `showFilePicker`, `FilePickerWindow` |
| `lib/app/` | The standalone window and its command line |

Everything is drawn through `package:moonswing_host`, so the browser looks like
the window it is in: Moonfile's own, Moonsettings', or a shell surface's.
