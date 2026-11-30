// Where Moonsettings opens, from its command line:
//
//   moonsettings                  Network, the first page
//   moonsettings audio            a sidebar page by its id
//   moonsettings shell Wallpaper  a Shell (or Window Manager) category
//
// The page ids are `SettingsRoute.category`'s, so a launcher, a script or the
// shell itself can name the same pages a route does.

import 'package:moonsettings/settings/settings_route.dart';

/// The sidebar ids, in the sidebar's order.
const List<String> kSettingsCategories = [
  'network',
  'bluetooth',
  'display',
  'audio',
  'keyboard',
  'power',
  'default_apps',
  'accounts',
  'shell',
  'miracle',
];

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
  return SettingsRoute(
    category: category,
    shellCategory: category == 'shell' ? sub : null,
    miracleCategory: category == 'miracle' ? sub : null,
  );
}
