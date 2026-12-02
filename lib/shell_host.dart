// The shell as a Moonswing environment: its `MoonswingHost`
// (`packages/moonswing_host`).
//
// A client of that package — the todo board (`moonkan`) is the first — cannot
// see the shell, which is what lets it also run as an app of its own.
// Everything it needs from around it is asked of the host, and this is the
// shell's: the active theme as its palette, the theme's icon pack for its
// glyphs, the settings controls for every control it is built from —
// `MoonswingActionButton` is a `SettingsActionButton`, and so on, so an
// embedded client looks exactly like the shell's own surfaces — and the
// shell's own ways of opening a link, copying text, reaching Settings ›
// Accounts, drawing a GitHub link as a chip and posting a notification.
//
// `MoonswingHost.instance` is set to this in `main()`, so a client pumped
// without a `MoonswingHostScope` above it (a test, a surface added later)
// still finds it.

import 'package:flutter/widgets.dart';

import 'package:moonswing_host/moonswing_host.dart';
import 'package:moonswing_core/accounts/accounts_scope.dart';
import 'package:moonswing_core/app_info.dart' show openUriWithDefault;
import 'package:moonswing/desktop/desktop_menu.dart';
import 'package:moonswing_core/emoji/emoji_clipboard.dart';
import 'package:moonswing/github/github_link_chip.dart';
import 'package:moonswing_core/github/github_link_store.dart';
import 'package:moonswing_core/github/github_links.dart';
import 'package:moonswing_core/icons/shell_glyph.dart';
import 'package:moonswing_core/icons/shell_icon.dart';
import 'package:moonswing_core/loading_indicator.dart';
import 'package:moonswing/notification_service.dart';
import 'package:moonsettings/settings/controls.dart';
import 'package:moonswing/overlay/settings_date_picker.dart';
import 'package:moonsettings/settings/settings_route.dart';
import 'package:moonswing/overlay_search_field.dart';
import 'package:moonswing/popup.dart' show TransientScope;
import 'package:moonswing/popup_coordinator.dart';
import 'package:moonswing_core/popup_surface.dart';
import 'package:moonswing_core/shared_scopes.dart';
import 'package:moonswing_core/tab_focus_traversal.dart';
import 'package:moonswing_core/theme/theme_config.dart';
import 'package:moonswing_core/underline_tabs.dart';

/// The board's palette, from the shell theme it is drawn in.
MoonswingStyle moonswingStyleOf(ThemeConfig theme) => MoonswingStyle(
  accent: theme.accent,
  accentText: theme.accentText,
  popupBackground: theme.popupBackground,
  popupForeground: theme.popupForeground,
  controlSurface: theme.controlSurface,
  sliderTrack: theme.sliderTrack,
  divider: theme.divider,
  surfaceHover: theme.surfaceHover,
  popupShadowColor: theme.popupShadowColor,
  scrim: theme.scrim,
  fontFamily: theme.fontFamily,
);

/// The shell glyph each board glyph is drawn as: the member of the same name.
/// `test/kanban_host_test.dart` pins that every board glyph has one.
final Map<MoonswingGlyph, ShellGlyph> kShellGlyphOf = {
  for (final glyph in MoonswingGlyph.values)
    glyph: ShellGlyph.values.byName(glyph.name),
};

class ShellMoonswingHost extends MoonswingHost {
  const ShellMoonswingHost();

  @override
  MoonswingStyle style(BuildContext context) =>
      moonswingStyleOf(ThemeScope.of(context));

  @override
  Widget icon(
    BuildContext context,
    MoonswingGlyph glyph, {
    required double size,
    Color? color,
  }) => ShellIcon(kShellGlyphOf[glyph]!, size: size, color: color);

  /// No `WidgetsApp` is above any shell window, so the editing keys a text
  /// field needs are supplied here, as the settings overlay does, and so is
  /// Tab between the editor's fields; and popups are opaque, for the settings
  /// overlay's reason — the editor's dropdowns float over dense text.
  @override
  Widget wrapSurface(BuildContext context, Widget surface) =>
      DefaultTextEditingShortcuts(
        child: TabFocusTraversal(child: OpaquePopupScope(child: surface)),
      );

  @override
  Widget actionButton(BuildContext context, MoonswingActionButton spec) =>
      SettingsActionButton(
        label: spec.label,
        onTap: spec.onTap,
        primary: spec.primary,
        destructive: spec.destructive,
        loading: spec.loading,
        enabled: spec.enabled,
        compact: spec.compact,
        icon: switch (spec.icon) {
          final glyph? => kShellGlyphOf[glyph],
          null => null,
        },
      );

  @override
  Widget banner(BuildContext context, MoonswingBanner spec) => SettingsBanner(
    title: spec.title,
    message: spec.message,
    action: spec.action,
  );

  @override
  Widget dropdown<T>(BuildContext context, MoonswingDropdown<T> spec) =>
      SettingsDropdown<T>(
        items: [
          for (final item in spec.items)
            SettingsDropdownItem<T>(value: item.value, label: item.label),
        ],
        selected: spec.selected,
        onSelected: spec.onSelected,
      );

  @override
  Widget hint(BuildContext context, MoonswingHint spec) =>
      SettingsHint(spec.text);

  @override
  Widget iconButton(BuildContext context, MoonswingIconButton spec) =>
      SettingsIconButton(
        icon: kShellGlyphOf[spec.icon]!,
        onTap: spec.onTap,
        enabled: spec.enabled,
        tooltip: spec.tooltip,
      );

  @override
  Widget optionButton(BuildContext context, MoonswingOptionButton spec) =>
      SettingsOptionButton(
        label: spec.label,
        selected: spec.selected,
        onTap: spec.onTap,
      );

  /// The strip the overview's tabs keep their own pages under — the size the
  /// system monitor's sub-tabs always were, which is the overview's own.
  @override
  Widget tab(BuildContext context, MoonswingTab spec) => UnderlineTab(
    label: spec.label,
    selected: spec.selected,
    onTap: spec.onTap,
    icon: switch (spec.icon) {
      final glyph? => kShellGlyphOf[glyph],
      null => null,
    },
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
  );

  @override
  Widget textField(BuildContext context, MoonswingTextField spec) =>
      SettingsTextField(
        controller: spec.controller,
        focusNode: spec.focusNode,
        hint: spec.hint,
        onChanged: spec.onChanged,
        onSubmitted: spec.onSubmitted,
        maxLines: spec.maxLines,
        minLines: spec.minLines,
        inputFormatters: spec.inputFormatters,
        obscureText: spec.obscureText,
      );

  @override
  Widget toggle(BuildContext context, MoonswingToggle spec) =>
      SettingsToggle(value: spec.value, onChanged: spec.onChanged);

  @override
  Widget tooltip(BuildContext context, MoonswingTooltip spec) =>
      SettingsTooltip(
        message: spec.message,
        delay: spec.delay,
        child: spec.child,
      );

  @override
  Widget datePickerButton(
    BuildContext context,
    MoonswingDatePickerButton spec,
  ) => SettingsDatePickerButton(
    selected: spec.selected,
    today: spec.today,
    weekStart: weekStart(context),
    tooltip: spec.tooltip,
    onPicked: spec.onPicked,
  );

  @override
  Widget list(BuildContext context, MoonswingList spec) => SettingsList(
    itemCount: spec.itemCount,
    itemBuilder: spec.itemBuilder,
    itemKey: spec.itemKey,
    handleOnly: spec.handleOnly,
    numbered: spec.numbered,
    onReorder: spec.onReorder,
    onRemove: spec.onRemove,
    removeTooltip: spec.removeTooltip,
    adder: spec.adder,
  );

  @override
  Widget listAddField(BuildContext context, MoonswingListAddField spec) =>
      SettingsListAddField(
        label: spec.label,
        hint: spec.hint,
        onSubmitted: spec.onSubmitted,
      );

  @override
  Widget menuCard(BuildContext context, MoonswingMenuCard spec) =>
      DesktopMenuCard(
        entries: [
          for (final entry in spec.entries)
            DesktopMenuEntry(
              label: entry.label,
              icon: switch (entry.icon) {
                final glyph? => kShellGlyphOf[glyph],
                null => null,
              },
              enabled: entry.enabled,
              onTap: entry.onTap,
            ),
        ],
      );

  @override
  Widget popupCard(BuildContext context, MoonswingPopupCard spec) =>
      PopupCard(child: spec.child);

  @override
  Widget searchField(BuildContext context, MoonswingSearchField spec) =>
      OverlaySearchField(
        controller: spec.controller,
        focusNode: spec.focusNode,
        theme: ThemeScope.of(context),
        hint: spec.hint,
        onChanged: spec.onChanged,
      );

  @override
  Widget loadingIndicator(
    BuildContext context,
    MoonswingLoadingIndicator spec,
  ) => LoadingIndicator(size: spec.size, color: spec.color);

  @override
  Future<bool> confirm(
    BuildContext context, {
    required String title,
    required String message,
    required String confirmLabel,
    String? warning,
  }) => showSettingsConfirm(
    context,
    title: title,
    message: message,
    confirmLabel: confirmLabel,
    warning: warning,
  );

  /// The pickers' weeks start where the Calendar tab's do. Absent in a test
  /// that pumps the board alone.
  @override
  int weekStart(BuildContext context) =>
      LiveConfigScope.maybeOf(context)?.calendar.weekStart ?? DateTime.sunday;

  /// A date picker floats in the overview's root overlay, out of the board's
  /// reach, and registers with the coordinator as a child of the overview —
  /// so it is the coordinator that knows it is open.
  @override
  bool dismissFloats(BuildContext context) => PopupCoordinator.instance
      .dismissChildren(TransientScope.maybeOf(context));

  /// Asks the root to open Settings › Accounts; the overview passes its own
  /// tab switch instead.
  @override
  VoidCallback? get openAccountSettings =>
      () => SettingsController.instance.open(SettingsRoute.accounts);

  @override
  MoonswingLinkChips? linkChips(BuildContext context) =>
      _GithubLinkChips.of(AccountsScope.githubLinksOf(context));

  @override
  bool openUri(String uri) => openUriWithDefault(uri);

  @override
  Future<MoonswingCopyResult> copyText(String text) async =>
      switch (await copyTextToClipboard(text)) {
        ClipboardResult.copied => MoonswingCopyResult.copied,
        ClipboardResult.unavailable => MoonswingCopyResult.unavailable,
        ClipboardResult.failed => MoonswingCopyResult.failed,
      };

  @override
  String get copyToolPackage => kClipboardPackage;

  @override
  String get copyToolCommand => kClipboardCommand;

  /// Into the shell's own notification list: the shell is the session's
  /// notification daemon, so this is a store write rather than a D-Bus round
  /// trip to itself. No timeout: what a client posts has to still be there
  /// when somebody looks.
  @override
  Future<void> notify({
    required String appName,
    required String summary,
    String body = '',
  }) async {
    final store = NotificationStore.instance;
    store.addOrReplace(
      NotificationItem(
        id: store.allocateId(),
        appName: appName,
        summary: summary,
        body: body,
        actions: const [],
        expireTimeout: 0,
        arrivedAt: DateTime.now(),
      ),
    );
  }
}

/// A link to a GitHub issue or pull request, drawn as a chip with its title
/// and state while there is a GitHub account to read it as.
///
/// One per [GithubLinkStore], so a card's `ListenableBuilder` is handed the
/// same listenable on every build rather than re-subscribing.
class _GithubLinkChips implements MoonswingLinkChips {
  _GithubLinkChips(this._store);

  static final Expando<_GithubLinkChips> _cache = Expando('github chips');

  static _GithubLinkChips of(GithubLinkStore store) =>
      _cache[store] ??= _GithubLinkChips(store);

  final GithubLinkStore _store;

  @override
  bool handles(String url) => parseGithubRef(url) != null;

  @override
  bool get enabled => _store.enabled;

  @override
  InlineSpan chip(
    String url, {
    required bool highlighted,
    required double fontSize,
    required VoidCallback onOpen,
  }) => githubLinkChipSpan(
    GithubLinkChip(
      store: _store,
      ref: parseGithubRef(url)!,
      highlighted: highlighted,
      fontSize: fontSize,
      onOpen: onOpen,
    ),
  );

  @override
  void addListener(VoidCallback listener) => _store.addListener(listener);

  @override
  void removeListener(VoidCallback listener) => _store.removeListener(listener);
}
