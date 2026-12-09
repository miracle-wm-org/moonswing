// Where Moonsettings opens, from its command line:
//
//   moonsettings                          Network, the first page
//   moonsettings audio                    a sidebar page by its id
//   moonsettings audio --tab=input        one of the Audio page's tabs
//   moonsettings shell Wallpaper          a Shell (or Window Manager) category
//   moonsettings shell Modules --module=clock     one module's page
//   moonsettings shell "Panels & Layout" --panel=top    one panel's tab
//   moonsettings shortcuts                the keyboard shortcut sheet
//
// The page ids are `SettingsRoute.category`'s, so a launcher, a script or the
// shell itself can name the same pages a route does — and the shell does:
// [settingsArguments] is how every "… settings" link on a bar, a menu or the
// desktop is spelled, since the shell has no settings surface of its own.

import 'package:moonsettings/settings/settings_route.dart';
import 'package:moonsettings/settings/settings_view.dart';

/// The sidebar ids, in the sidebar's order: [kSettingsPages]'.
final List<String> kSettingsCategories = [
  for (final page in kSettingsPages) page.id,
];

/// The option [name] among [arguments] — `--name=value` — or null. The last
/// one wins, and an empty value is no value.
String? _option(List<String> arguments, String name) {
  final prefix = '--$name=';
  String? found;
  for (final a in arguments) {
    if (a.startsWith(prefix)) found = a.substring(prefix.length);
  }
  return found == null || found.isEmpty ? null : found;
}

/// The route [arguments] name, or null for none. An id that is not a page
/// is ignored rather than refused: the app still opens.
SettingsRoute? routeFromArguments(List<String> arguments) {
  final words = [
    for (final a in arguments)
      if (!a.startsWith('-')) a,
  ];
  if (words.isEmpty) return null;
  final category = words.first.toLowerCase().replaceAll('-', '_');
  if (!kSettingsCategories.contains(category)) return null;
  final sub = words.length > 1 ? words.sublist(1).join(' ') : null;
  final module = category == 'shell' ? _option(arguments, 'module') : null;
  final panel = category == 'shell' ? _option(arguments, 'panel') : null;
  return SettingsRoute(
    category: category,
    // A module or a panel names its category by itself, so the word may be
    // left off: `moonsettings shell --module=clock`.
    shellCategory: category != 'shell'
        ? null
        : sub ??
              (module != null
                  ? kModuleSettingsCategory
                  : panel != null
                  ? kPanelsSettingsCategory
                  : null),
    miracleCategory: category == 'miracle' ? sub : null,
    module: module,
    panel: panel,
    audioTab: category == 'audio' ? _option(arguments, 'tab') : null,
  );
}

/// [route] as the command line [routeFromArguments] reads back as the same
/// route. Options are always `--name=value`, one argument each, so a panel
/// called `-top` or a category with a space in it is never read as anything
/// else.
List<String> settingsArguments(SettingsRoute route) => [
  route.category,
  if (route.category == 'shell') ?route.shellCategory,
  if (route.category == 'miracle') ?route.miracleCategory,
  if (route.category == 'shell') ...[
    if (route.module case final module?) '--module=$module',
    if (route.panel case final panel?) '--panel=$panel',
  ],
  if (route.category == 'audio')
    if (route.audioTab case final tab?) '--tab=$tab',
];
