// ignore_for_file: library_private_types_in_public_api

import 'package:flutter/widgets.dart';

import 'package:moonswing_core/hover_region.dart';
import 'package:moonswing_core/icons/shell_glyph.dart';
import 'package:moonswing_core/icons/shell_icon.dart';
import 'package:moonswing_core/shared_scopes.dart';
import 'package:moonswing_core/theme/tokens.dart';
import 'package:moonswing_core/config_store.dart';
import 'package:moonsettings/settings/shell/appearance.dart';
import 'package:moonsettings/settings/shell/background.dart';
import 'package:moonsettings/settings/shell/calendar.dart';
import 'package:moonsettings/settings/shell/code.dart';
import 'package:moonsettings/settings/shell/desktop.dart';
import 'package:moonsettings/settings/shell/lock.dart';
import 'package:moonsettings/settings/shell/modules.dart';
import 'package:moonsettings/settings/shell/panels.dart';
import 'package:moonsettings/settings/shell/power.dart';
import 'package:moonsettings/settings/shell/volume_sound.dart';

import 'package:moonsettings/settings/controls.dart';
import 'package:moonsettings/settings/settings_highlight.dart';
import 'package:moonsettings/settings/settings_route.dart';
import 'package:moonswing_core/theme/theme_store.dart';
import 'package:moonswing_host/moonswing_host.dart'
    show MoonswingMouseNavigation, MoonswingNavigatorHistory;

/// Settings page for moonswing's own configuration (`config.toml`).
///
/// Reads the config file into a [ConfigStore], renders form controls for the
/// theme, module options, panels/layout, and background, and writes every
/// change straight back to disk. The running shell follows nearly all of it
/// live; a banner says so when an edit touches one of the few things that wait
/// for a restart (see [ConfigStore.needsRestart]).
class ShellSettingsPage extends StatefulWidget {
  const ShellSettingsPage({
    super.key,
    this.initialCategory,
    this.initialModule,
    this.initialPanel,
    this.store,
  });

  /// A `_ShellCategory` title to open directly, e.g. `Wallpaper`. Null lands
  /// on the category list, which is the behaviour every existing caller wants.
  final String? initialCategory;

  /// A `[modules.<key>]` config key whose page to open over the module list —
  /// see [SettingsRoute.module]. Read only when [initialCategory] is
  /// Modules.
  final String? initialModule;

  /// A `[panels.<name>]` key whose tab to select — see [SettingsRoute.panel].
  /// Read only when [initialCategory] is Panels & Layout.
  final String? initialPanel;

  /// The store to edit instead of [ConfigStore.instance], which no widget test
  /// initialises.
  @visibleForTesting
  final ConfigStore? store;

  @override
  _ShellSettingsPageState createState() => _ShellSettingsPageState();
}

class _ShellSettingsPageState extends State<ShellSettingsPage> {
  // The process-wide store shared with the running shell. Not disposed here —
  // its lifetime is the whole process, and mutating it live-updates the shell.
  late final ConfigStore _store = widget.store ?? ConfigStore.instance;

  final GlobalKey<NavigatorState> _navigator = GlobalKey<NavigatorState>();

  /// The mouse's back and forward buttons in the pane: back out of a
  /// category, and into it again, before the sidebar's pages.
  late final MoonswingNavigatorHistory _history = MoonswingNavigatorHistory(
    remake: _remakeCategoryRoute,
  );
  late final List<NavigatorObserver> _observers = [_history];

  SettingsHighlightController? _highlight;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_highlight != null) return;
    // `readOf`, not `maybeOf`: this pane is a `Navigator`'s owner and must not
    // be rebuilt by a jump landing — what it does about one is push a route,
    // which is not a build. Null outside the settings overlay, which is what a
    // page pumped alone in a widget test is.
    final highlight = SettingsHighlightScope.readOf(context);
    if (highlight == null) return;
    _highlight = highlight;
    highlight.addListener(_onJumpRequested);
  }

  /// Takes the Shell pane to the category — and, for a module row, the
  /// module's page — a search result named.
  ///
  /// Always pops to the landing page and pushes again, even when the page is
  /// the one already showing: the row that claims the jump does so from its own
  /// first build, so re-entering the page is what guarantees there is one.
  /// Every route is instant, so this is one frame with nothing to see.
  void _onJumpRequested() {
    final route = _highlight?.target?.field.route;
    final category = _shellCategoryByTitle(route?.shellCategory);
    if (category == null) return;
    final navigator = _navigator.currentState;
    if (navigator == null) return;
    navigator.popUntil((route) => route.isFirst);
    for (final view in _viewsFor(
      category,
      route?.module,
      _store,
      panel: route?.panel,
    )) {
      navigator.push(_categoryRoute(view));
    }
  }

  @override
  void dispose() {
    _highlight?.removeListener(_onJumpRequested);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: _buildBody()),
        // Only surfaces when a restart-only field actually changed.
        // Selected rather than built on every notify: `needsRestart` walks
        // `[shortcuts]` and allocates a string per key, and this listener fired
        // on every keystroke anywhere in the settings UI.
        StoreSelector<bool>(
          listenable: _store,
          selector: () => _store.needsRestart,
          builder: (context, needsRestart) =>
              needsRestart ? _RestartBanner() : const SizedBox.shrink(),
        ),
      ],
    );
  }

  Widget _buildBody() {
    final store = _store;
    // A jump that arrives *before* this pane exists — the user was on the
    // Audio page and searched for a theme colour — has nothing to push onto,
    // so the pending target seeds the initial route instead. `_onJumpRequested`
    // covers the other order, where the pane is already built.
    // The pending target's route wins only when it names a Shell category; the
    // category and the module are taken from the same route either way.
    final pending = _highlight?.target?.field.route;
    final fromJump = pending?.shellCategory != null;
    final initial = _shellCategoryByTitle(
      fromJump ? pending!.shellCategory : widget.initialCategory,
    );
    final initialModule = fromJump ? pending!.module : widget.initialModule;
    final initialPanel = fromJump ? pending!.panel : widget.initialPanel;
    // A nested Navigator lets the Shell pane drill from the category menu into
    // a single category's settings and back, while the outer Settings bar and
    // sidebar (owned by SettingsOverlay) stay put around this pane.
    return MoonswingMouseNavigation(
      onBack: _history.back,
      onForward: _history.forward,
      child: Navigator(
        key: _navigator,
        observers: _observers,
        onGenerateInitialRoutes: (navigator, initialRoute) => [
          PageRouteBuilder(
            transitionDuration: Duration.zero,
            reverseTransitionDuration: Duration.zero,
            pageBuilder: (context, _, _) => _ShellHome(store: store),
          ),
          // A deep link pushes the category *on top of* the landing page rather
          // than replacing it — and a module's page on top of the module list —
          // so Back still goes where the user expects.
          if (initial != null)
            for (final view in _viewsFor(
              initial,
              initialModule,
              store,
              panel: initialPanel,
            ))
              _categoryRoute(view),
        ],
      ),
    );
  }
}

_ShellCategory? _shellCategoryByTitle(String? title) {
  if (title == null) return null;
  for (final category in _shellCategories) {
    if (category.title == title) return category;
  }
  return null;
}

/// Whether [title] names a Shell settings category.
///
/// The deep-link titles in `SettingsRoute` are plain strings, so this is what
/// keeps them honest: `test/settings_route_test.dart` asserts every route the
/// shell can emit actually lands somewhere.
bool isShellCategory(String title) => _shellCategoryByTitle(title) != null;

/// The views a route stacks over the landing page, bottom first: the
/// category's own, and — when it is Modules and [module] names a page —
/// that module's page over the module list. A [panel] selects that panel's
/// tab when the category is Panels & Layout.
List<Widget> _viewsFor(
  _ShellCategory category,
  String? module,
  ConfigStore store, {
  String? panel,
}) {
  if (category.title == kPanelsSettingsCategory && panel != null) {
    return [
      _SettingsPageView(
        title: category.title,
        route: SettingsRoute.panel(panel),
        sliver: PanelsSection(store: store, initialPanel: panel),
      ),
    ];
  }
  final build = category.build;
  if (build == null) {
    final page = moduleSettingsPageByKey(module);
    return [
      _ModuleList(store: store),
      if (page != null) _modulePageView(page, store),
    ];
  }
  return [
    _SettingsPageView(
      title: category.title,
      route: SettingsRoute(shellCategory: category.title),
      sliver: build(store),
    ),
  ];
}

/// One module's page, pushed from the module list.
Widget _modulePageView(ModuleSettingsPage page, ConfigStore store) =>
    _SettingsPageView(
      title: page.title,
      route: page.route,
      sliver: ModuleSettingsSection(store: store, page: page),
    );

/// One selectable settings category shown on the Shell landing page and pushed
/// as its own view when tapped.
class _ShellCategory {
  const _ShellCategory({
    required this.title,
    required this.subtitle,
    required this.icon,
    required Widget Function(ConfigStore store) this.build,
  });

  /// Modules: a list of the modules rather than a page of rows, each
  /// module pushing a page of its own over it.
  const _ShellCategory.modules({
    required this.title,
    required this.subtitle,
    required this.icon,
  }) : build = null;

  final String title;
  final String subtitle;
  final ShellGlyph icon;

  /// Builds the category's body as a **sliver**, for the [CustomScrollView] in
  /// [_SettingsPageView] — [SliverSettingsSection] in the ordinary case. The
  /// signature is unchanged from when these returned boxes; only the contract
  /// is, because a sliver is a widget like any other.
  ///
  /// Null for [_ShellCategory.modules], which pushes [_ModuleList] instead.
  final Widget Function(ConfigStore store)? build;
}

const List<_ShellCategory> _shellCategories = [
  _ShellCategory(
    title: kPanelsSettingsCategory,
    subtitle: 'Size, anchor, module slots',
    icon: ShellGlyph.columns,
    build: _buildPanels,
  ),
  _ShellCategory.modules(
    title: kModuleSettingsCategory,
    subtitle: 'A page of options for each module',
    icon: ShellGlyph.puzzle,
  ),
  _ShellCategory(
    title: 'Theme',
    subtitle: 'Colors and font',
    icon: ShellGlyph.palette,
    build: _buildAppearance,
  ),
  _ShellCategory(
    title: 'Wallpaper',
    subtitle: 'Pictures, videos and fit',
    icon: ShellGlyph.image,
    build: _buildBackground,
  ),
  _ShellCategory(
    title: 'Desktop Grid',
    subtitle: 'Icon grid and pinned items',
    icon: ShellGlyph.grid,
    build: _buildDesktop,
  ),
  _ShellCategory(
    title: 'Lock Screen',
    subtitle: 'Wallpaper and unlock',
    icon: ShellGlyph.lock,
    build: _buildLock,
  ),
  _ShellCategory(
    title: 'Power Button',
    subtitle: 'What the machine\'s power key does',
    icon: ShellGlyph.power,
    build: _buildPower,
  ),
  _ShellCategory(
    title: 'Volume & Sound',
    subtitle: 'What a volume change sounds like',
    icon: ShellGlyph.volumeHigh,
    build: _buildVolumeSound,
  ),
  _ShellCategory(
    title: 'Calendar',
    subtitle: 'Month grid and Google calendars',
    icon: ShellGlyph.calendarDays,
    build: _buildCalendar,
  ),
  _ShellCategory(
    title: kCodeSettingsCategory,
    subtitle: 'When reviews and changes go stale',
    icon: ShellGlyph.code,
    build: _buildCode,
  ),
];

Widget _buildAppearance(ConfigStore store) => AppearanceSection(store: store);
Widget _buildPanels(ConfigStore store) => PanelsSection(store: store);
Widget _buildBackground(ConfigStore store) => BackgroundSection(store: store);
Widget _buildDesktop(ConfigStore store) => DesktopSection(store: store);
Widget _buildLock(ConfigStore store) => LockSection(store: store);
Widget _buildPower(ConfigStore store) => PowerSection(store: store);
Widget _buildVolumeSound(ConfigStore store) => VolumeSoundSection(store: store);
Widget _buildCalendar(ConfigStore store) => CalendarSection(store: store);
Widget _buildCode(ConfigStore store) => CodeSection(store: store);

/// Landing view: the "Moonswing" header plus a tappable row per category.
class _ShellHome extends StatelessWidget {
  const _ShellHome({required this.store});

  final ConfigStore store;

  @override
  Widget build(BuildContext context) {
    return _MenuView(
      title: 'Moonswing',
      canPop: false,
      entries: [
        for (final category in _shellCategories)
          _MenuEntry(
            title: category.title,
            subtitle: category.subtitle,
            icon: category.icon,
            // Only the category's own view: a module's page is reached from
            // the list this pushes.
            view: () => _viewsFor(category, null, store).first,
          ),
      ],
    );
  }
}

/// Modules: a back button over a tappable row per module, each pushing
/// that module's page.
///
/// A list rather than one page of every module's rows, which grew a section per
/// module until finding one meant scrolling past all the others.
class _ModuleList extends StatelessWidget {
  const _ModuleList({required this.store});

  final ConfigStore store;

  @override
  Widget build(BuildContext context) {
    return _MenuView(
      title: kModuleSettingsCategory,
      canPop: true,
      entries: [
        for (final page in moduleSettingsPages)
          _MenuEntry(
            title: page.title,
            subtitle: page.subtitle,
            icon: page.icon,
            view: () => _modulePageView(page, store),
          ),
      ],
    );
  }
}

/// One row of a [_MenuView]: what its card shows, and the view it pushes.
class _MenuEntry {
  const _MenuEntry({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.view,
  });

  final String title;
  final String subtitle;
  final ShellGlyph icon;

  /// Built when the card is tapped, not when the menu is.
  final Widget Function() view;
}

/// A header over a column of [_CategoryCard]s, each pushing its entry's view
/// onto the pane's nested [Navigator].
class _MenuView extends StatelessWidget {
  const _MenuView({
    required this.title,
    required this.canPop,
    required this.entries,
  });

  final String title;

  /// Whether the header carries a back button — every menu but the landing
  /// page, which has nothing beneath it.
  final bool canPop;

  final List<_MenuEntry> entries;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _PageHeader(title: title, canPop: canPop),
        Expanded(
          // A handful of cards do not need laziness, but `SliverList` gives
          // each one its own repaint boundary for free, which is what a hover
          // on one of them needs — see [SettingsRow].
          child: CustomScrollView(
            slivers: [
              SliverSettingsPage(
                sliver: SliverList.list(
                  children: [
                    for (final entry in entries)
                      _CategoryCard(
                        entry: entry,
                        onTap: () => Navigator.of(
                          context,
                        ).push(_categoryRoute(entry.view())),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// A pushed view's title, with a back button when there is somewhere to go
/// back to.
class _PageHeader extends StatelessWidget {
  const _PageHeader({required this.title, required this.canPop});

  final String title;
  final bool canPop;

  @override
  Widget build(BuildContext context) => SettingsPageHeader(
    title: title,
    onBack: canPop ? () => Navigator.of(context).pop() : null,
  );
}

/// Detail view: a back button + title header over one page of settings — a
/// Shell category's, or one module's.
class _SettingsPageView extends StatelessWidget {
  const _SettingsPageView({
    required this.title,
    required this.route,
    required this.sliver,
  });

  final String title;

  /// The address of this page, compared against a search jump's route to tell
  /// whether the jump is for a row on it.
  final SettingsRoute route;

  /// The page's body, as a sliver — see [_ShellCategory.build].
  final Widget sliver;

  @override
  Widget build(BuildContext context) {
    // Depends on the scope deliberately, unlike the rows and the pane above:
    // this widget's whole reaction to a jump *is* a rebuild, and it is two of
    // them — one when the target lands and one when the row clears it.
    final target = SettingsHighlightScope.maybeOf(context)?.target;
    // A result with no row to land on — the "Theme", "Wallpapers" and "Pinned
    // items" entries name a collection rather than a field — navigates here
    // and nothing more. Holding the page mounted for one of those would be
    // paying the whole cost of the mechanism for a jump that has nothing to
    // scroll to, and paying it until the target expires.
    final jumping =
        target != null &&
        target.field.highlights &&
        target.field.route.shellCategory == route.shellCategory &&
        target.field.route.module == route.module;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _PageHeader(title: title, canPop: true),
        Expanded(
          // No `ListenableBuilder` here, deliberately. [ConfigStore] notifies on
          // every `set` — once per keystroke in any field on any pane — so a
          // builder at this level rebuilt every row of the category for one digit
          // typed into one of them. Each section subscribes to the values it
          // renders instead; see `ConfigValue` and `StoreSelector`.
          //
          // The rule that leaves behind: every `store.get`/`getList` under
          // `settings/shell/` is either inside one of those builders or inside an
          // event handler. A read left in a bare `build` does not throw — it
          // silently stops updating, which reads as "I typed and nothing
          // happened".
          //
          // Every category builder returns a **sliver**. A
          // `SingleChildScrollView` laid the whole category out at once and,
          // with no repaint boundary on its child, re-recorded the entire page's
          // display list on every scroll frame.
          //
          // `cacheExtent` is raised well past the default 250: a `SliverList`
          // unmounts a child that far past the edge, and these controls own their
          // state — a [SettingsTextField]'s controller reads its seed once, so a
          // remount mid-word would reset the selection.
          child: CustomScrollView(
            // Ordinarily 600. While a search jump for *this* category is pending
            // it is effectively unbounded, which is the whole mechanism behind
            // "take me to that field": a `SliverList` never builds a child far
            // past the viewport edge, so a row forty settings down has no element
            // for `Scrollable.ensureVisible` to scroll to. Holding the page
            // mounted for the one frame the jump lands in is what gives it one,
            // and the row clears the target as soon as it has scrolled.
            scrollCacheExtent: jumping
                ? const ScrollCacheExtent.pixels(1e6)
                : const ScrollCacheExtent.pixels(600),
            slivers: [SliverSettingsPage(sliver: sliver)],
          ),
        ),
      ],
    );
  }
}

/// Instant route for pushing a category view.
///
/// Deliberately no transition. Every route in this nested [Navigator] fills the
/// same box against the same opaque panel fill, so an animated push spends its
/// whole duration showing the outgoing page *through* the incoming one — which
/// reads as the pane flickering rather than as movement. `transitionsBuilder` is
/// left at its default, which returns the child unwrapped.
PageRoute<T> _categoryRoute<T>(Widget child) => _CategoryRoute<T>(child);

/// A popped category's route made again, for the mouse's forward button.
Route<Object?>? _remakeCategoryRoute(Route<Object?> popped) =>
    popped is _CategoryRoute ? _categoryRoute(popped.view) : null;

class _CategoryRoute<T> extends PageRouteBuilder<T> {
  _CategoryRoute(this.view)
    : super(
        transitionDuration: Duration.zero,
        reverseTransitionDuration: Duration.zero,
        pageBuilder: (context, animation, secondaryAnimation) => view,
      );

  /// What it shows — a widget, so the same can be shown again.
  final Widget view;
}

/// Tappable, hover-aware row on a [_MenuView]. Styled after the sidebar's
/// [_SidebarItem]: icon + title + subtitle + trailing chevron.
class _CategoryCard extends StatelessWidget {
  const _CategoryCard({required this.entry, required this.onTap});

  final _MenuEntry entry;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = ThemeScope.of(context);
    // Everything but the leading glyph and the card's own fill is
    // hover-invariant, so it is built once here and handed to the builder as a
    // captured child. An identical widget is one the framework skips outright,
    // which is what keeps the rebuild the RepaintBoundary contains down to a
    // decoration — see [SettingsRow].
    final label = Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            entry.title,
            style: TextStyle(
              fontSize: ShellFontSizes.label,
              fontFamily: theme.fontFamily,
              color: theme.popupForeground,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            entry.subtitle,
            style: TextStyle(
              fontSize: ShellFontSizes.secondary,
              fontFamily: theme.fontFamily,
              color: theme.popupForeground.withValues(alpha: 0.6),
            ),
          ),
        ],
      ),
    );
    final chevron = ShellIcon(
      ShellGlyph.chevronRight,
      size: ShellFontSizes.secondary,
      color: theme.popupForeground.withValues(alpha: 0.4),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      // Not inside a [SettingsRow], so it carries its own — see that class for
      // the rule.
      child: RepaintBoundary(
        child: HoverRegion(
          onTap: onTap,
          builder: (context, hovered) => Container(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
            decoration: BoxDecoration(
              color: hovered ? theme.surfaceHover : theme.controlSurface,
              borderRadius: BorderRadius.circular(ShellRadii.card),
              border: Border.all(color: hovered ? theme.accent : theme.divider),
            ),
            child: Row(
              children: [
                ShellIcon(
                  entry.icon,
                  size: ShellFontSizes.title,
                  color: hovered
                      ? theme.accentText
                      : theme.popupForeground.withValues(alpha: 0.8),
                ),
                const SizedBox(width: 14),
                label,
                const SizedBox(width: 10),
                chevron,
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Theme
// ---------------------------------------------------------------------------

/// Theme picker + editor.
///
/// The palette no longer lives in `config.toml` — [ThemeStore] owns a file per
/// theme and `config.toml` only names the active one. So this section talks to
/// [ThemeStore], not [store]; the parameter stays because every category builder
/// takes one.

class _RestartBanner extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final theme = ThemeScope.of(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 10),
      decoration: BoxDecoration(color: theme.accent.withValues(alpha: 0.12)),
      child: Row(
        children: [
          ShellIcon(ShellGlyph.refresh, size: 12, color: theme.accentText),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Changes are saved automatically. Restart Moonswing for '
              'them to take effect.',
              style: TextStyle(
                fontSize: 12,
                fontFamily: theme.fontFamily,
                color: theme.popupForeground.withValues(alpha: 0.75),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
