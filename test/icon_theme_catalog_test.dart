import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:moonswing_core/app_icon_theme/icon_theme_catalog.dart';

/// Pins what Settings offers for `icon_theme`: the search path is GTK's, a
/// theme is listed once however many places hold it, and the things that live
/// in the same folders without being icon themes — cursor themes, the hidden
/// fallback — are left out.
void main() {
  late Directory root;
  late Map<String, String> env;

  setUp(() {
    root = Directory.systemTemp.createTempSync('icon_themes_');
    env = {
      'HOME': '${root.path}/home',
      'XDG_DATA_DIRS': '${root.path}/usr/local/share:${root.path}/usr/share',
    };
  });

  tearDown(() => root.deleteSync(recursive: true));

  /// Writes a theme under [base] (relative to the temp root).
  void theme(
    String base,
    String id, {
    String? name,
    String? comment,
    bool hidden = false,
    String? inherits,
    Map<String, String> directories = const {
      '48x48/apps': 'Size=48\nContext=Applications\nType=Fixed',
      '48x48/places': 'Size=48\nContext=Places\nType=Fixed',
    },
    List<String> icons = const [],
  }) {
    final dir = Directory('${root.path}/$base/$id')
      ..createSync(recursive: true);
    final index = StringBuffer('[Icon Theme]\n');
    if (name != null) index.writeln('Name=$name');
    if (name != null) index.writeln('Name[de]=$name auf Deutsch');
    if (comment != null) index.writeln('Comment=$comment');
    if (hidden) index.writeln('Hidden=true');
    if (inherits != null) index.writeln('Inherits=$inherits');
    if (directories.isNotEmpty) {
      index.writeln('Directories=${directories.keys.join(',')}');
    }
    for (final MapEntry(:key, :value) in directories.entries) {
      index
        ..writeln()
        ..writeln('[$key]')
        ..writeln(value);
    }
    File('${dir.path}/index.theme').writeAsStringSync(index.toString());
    for (final icon in icons) {
      File('${dir.path}/$icon')
        ..createSync(recursive: true)
        ..writeAsStringSync('');
    }
  }

  group('iconThemeSearchPath', () {
    test('is the user data dir, ~/.icons, then each system data dir', () {
      expect(iconThemeSearchPath(env), [
        '${root.path}/home/.local/share/icons',
        '${root.path}/home/.icons',
        '${root.path}/usr/local/share/icons',
        '${root.path}/usr/share/icons',
      ]);
    });

    test('honours XDG_DATA_HOME, and falls back when the dirs are unset', () {
      expect(iconThemeSearchPath({'HOME': '/h', 'XDG_DATA_HOME': '/data/'}), [
        '/data/icons',
        '/h/.icons',
        '/usr/local/share/icons',
        '/usr/share/icons',
      ]);
      // Empty is unset, per the base-directory specification.
      expect(
        iconThemeSearchPath({'HOME': '/h', 'XDG_DATA_DIRS': ''}),
        contains('/usr/share/icons'),
      );
    });

    test('names a directory once', () {
      expect(
        iconThemeSearchPath({
          'HOME': '/h',
          'XDG_DATA_DIRS': '/usr/share:/usr/share/:/h/.local/share',
        }),
        ['/h/.local/share/icons', '/h/.icons', '/usr/share/icons'],
      );
    });
  });

  group('isIconThemeId', () {
    test('is one path segment', () {
      expect(isIconThemeId('Papirus-Dark'), isTrue);
      expect(isIconThemeId(''), isFalse);
      expect(isIconThemeId('..'), isFalse);
      expect(isIconThemeId('../etc'), isFalse);
      expect(isIconThemeId('a/b'), isFalse);
    });
  });

  group('listIconThemes', () {
    test('lists system and downloaded themes, sorted by name', () {
      theme('usr/share/icons', 'Adwaita', name: 'Adwaita');
      theme('usr/share/icons', 'breeze', name: 'Breeze', comment: 'By KDE');
      theme('home/.local/share/icons', 'Papirus', name: 'Papirus');
      theme('home/.icons', 'Tela-circle');

      final themes = listIconThemes(environment: env);
      expect(
        [for (final t in themes) t.id],
        ['Adwaita', 'breeze', 'Papirus', 'Tela-circle'],
      );
      expect(themes[1].name, 'Breeze');
      expect(themes[1].comment, 'By KDE');
      // No `Name=`: the directory's.
      expect(themes[3].name, 'Tela-circle');
    });

    test('a localised name is not the name', () {
      theme('usr/share/icons', 'Yaru', name: 'Yaru');
      expect(listIconThemes(environment: env).single.name, 'Yaru');
    });

    test('leaves out cursor themes and the hidden fallback', () {
      theme('usr/share/icons', 'Papirus', name: 'Papirus');
      // A cursor theme: an index with no Directories.
      theme('usr/share/icons', 'Bibata', name: 'Bibata', directories: const {});
      theme('usr/share/icons', 'hicolor', name: 'Hicolor', hidden: true);
      // A folder that is not a theme at all.
      Directory('${root.path}/usr/share/icons/stray').createSync();
      File('${root.path}/usr/share/icons/README').writeAsStringSync('hi');

      expect(
        [for (final t in listIconThemes(environment: env)) t.id],
        ['Papirus'],
      );
    });

    test('a theme in two places is listed once, as the first reads', () {
      theme('home/.local/share/icons', 'Papirus', name: 'Mine');
      theme('usr/share/icons', 'Papirus', name: 'Theirs');
      expect(listIconThemes(environment: env).single.name, 'Mine');
    });

    test('a link to a theme is a theme', () {
      theme('usr/share/icons', 'Papirus', name: 'Papirus');
      Directory('${root.path}/home/.icons').createSync(recursive: true);
      Link(
        '${root.path}/home/.icons/Alias',
      ).createSync('${root.path}/usr/share/icons/Papirus');
      expect(
        [for (final t in listIconThemes(environment: env)) t.id],
        ['Alias', 'Papirus'],
      );
    });

    test('an unreadable index costs that theme alone', () {
      theme('usr/share/icons', 'Papirus', name: 'Papirus');
      final broken = Directory('${root.path}/usr/share/icons/Broken')
        ..createSync(recursive: true);
      // Not UTF-8, and no group anything could read.
      File('${broken.path}/index.theme').writeAsBytesSync([0xff, 0xfe, 0x00]);
      expect(
        [for (final t in listIconThemes(environment: env)) t.id],
        ['Papirus'],
      );
    });

    test('nothing installed is an empty list, not a throw', () {
      expect(listIconThemes(environment: env), isEmpty);
    });
  });

  group('previews', () {
    test('are the theme\'s own files, nearest the preview size first', () {
      theme(
        'usr/share/icons',
        'Papirus',
        directories: const {
          '16x16/apps': 'Size=16\nContext=Applications',
          '48x48/apps': 'Size=48\nContext=Applications',
          '64x64/apps': 'Size=64\nContext=Applications',
          '48x48/places': 'Size=48\nContext=Places',
          '48x48/actions': 'Size=48\nContext=Actions',
        },
        icons: const [
          '16x16/apps/firefox.png',
          '64x64/apps/firefox.svg',
          '48x48/apps/utilities-terminal.svg',
          '16x16/apps/utilities-terminal.png',
          '48x48/places/folder.svg',
          // Never looked in: not an application or a place.
          '48x48/actions/folder.svg',
        ],
      );
      final base = '${root.path}/usr/share/icons/Papirus';
      expect(listIconThemes(environment: env).single.previews, [
        '$base/48x48/places/folder.svg',
        // 64 before 16: a larger drawing scales down, a smaller one does not
        // scale up.
        '$base/64x64/apps/firefox.svg',
        '$base/48x48/apps/utilities-terminal.svg',
      ]);
    });

    test('a directory with no Context is read by its name', () {
      theme(
        'usr/share/icons',
        'Old',
        directories: const {'scalable/apps': 'Size=48\nType=Scalable'},
        icons: const ['scalable/apps/web-browser.svg'],
      );
      expect(listIconThemes(environment: env).single.previews, [
        '${root.path}/usr/share/icons/Old/scalable/apps/web-browser.svg',
      ]);
    });

    test('HiDPI directories and ones outside the theme are skipped', () {
      theme(
        'usr/share/icons',
        'Odd',
        directories: const {
          '48x48@2/apps': 'Size=48\nScale=2\nContext=Applications',
          '../Other/apps': 'Size=48\nContext=Applications',
          '48x48/apps': 'Size=48\nContext=Applications',
        },
        icons: const ['48x48@2/apps/firefox.png'],
      );
      Directory(
        '${root.path}/usr/share/icons/Other/apps',
      ).createSync(recursive: true);
      File(
        '${root.path}/usr/share/icons/Other/apps/firefox.png',
      ).writeAsStringSync('');
      expect(listIconThemes(environment: env).single.previews, isEmpty);
    });

    test('icons are found in every place the theme is installed', () {
      // The index in the user's copy, the pictures in the system's.
      theme('home/.local/share/icons', 'Papirus');
      theme(
        'usr/share/icons',
        'Papirus',
        icons: const ['48x48/places/folder.png'],
      );
      expect(listIconThemes(environment: env).single.previews, [
        '${root.path}/usr/share/icons/Papirus/48x48/places/folder.png',
      ]);
    });

    test('what a theme lacks is drawn from the themes it inherits', () {
      theme(
        'usr/share/icons',
        'Papirus',
        icons: const [
          '48x48/places/folder.svg',
          '48x48/apps/firefox.svg',
          '48x48/apps/utilities-terminal.svg',
        ],
      );
      // A dark variant: its own folder, its parent's applications.
      theme(
        'usr/share/icons',
        'Papirus-Dark',
        inherits: 'Papirus,hicolor',
        icons: const ['48x48/places/folder.svg'],
      );
      // The fallback is never a theme's preview: it holds applications' own
      // icons, the same under every theme.
      theme(
        'usr/share/icons',
        'hicolor',
        hidden: true,
        icons: const ['48x48/apps/accessories-calculator.png'],
      );
      final base = '${root.path}/usr/share/icons';
      final dark = listIconThemes(
        environment: env,
      ).firstWhere((t) => t.id == 'Papirus-Dark');
      expect(dark.previews, [
        '$base/Papirus-Dark/48x48/places/folder.svg',
        '$base/Papirus/48x48/apps/firefox.svg',
        '$base/Papirus/48x48/apps/utilities-terminal.svg',
      ]);
    });

    test('themes that inherit each other do not loop', () {
      theme('usr/share/icons', 'A', inherits: 'B, ../C, Missing');
      theme(
        'usr/share/icons',
        'B',
        inherits: 'A',
        icons: const ['48x48/places/folder.png'],
      );
      final a = listIconThemes(environment: env).first;
      expect(a.id, 'A');
      expect(a.previews, [
        '${root.path}/usr/share/icons/B/48x48/places/folder.png',
      ]);
    });

    test('previews false looks for none', () {
      theme(
        'usr/share/icons',
        'Papirus',
        icons: const ['48x48/places/folder.png'],
      );
      expect(
        listIconThemes(environment: env, previews: false).single.previews,
        isEmpty,
      );
    });
  });

  group('iconThemeInstalled', () {
    test('is an index.theme under that name on the search path', () {
      theme('home/.icons', 'Papirus');
      // Hidden, and so not listed — but there, and so installed.
      theme('usr/share/icons', 'hicolor', hidden: true);
      Directory('${root.path}/usr/share/icons/empty').createSync();

      expect(iconThemeInstalled('Papirus', environment: env), isTrue);
      expect(iconThemeInstalled('hicolor', environment: env), isTrue);
      expect(iconThemeInstalled('empty', environment: env), isFalse);
      expect(iconThemeInstalled('Nope', environment: env), isFalse);
    });

    test('a name that climbs out of the search path is not a theme', () {
      theme('usr/share/icons', 'Papirus');
      expect(iconThemeInstalled('../icons/Papirus', environment: env), isFalse);
      expect(iconThemeInstalled('', environment: env), isFalse);
    });
  });

  group('parseIconThemeIndex', () {
    test('reads groups and keys, skipping comments and stray lines', () {
      final index = parseIconThemeIndex('''
# a comment
stray line before any group
[Icon Theme]
Name = Papirus
Name[fr]=Papirus FR
Directories=a,b

[a]
Size=16
not a key
''');
      expect(index['Icon Theme'], {'Name': 'Papirus', 'Directories': 'a,b'});
      expect(index['a'], {'Size': '16'});
    });
  });
}
