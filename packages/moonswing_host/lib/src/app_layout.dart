// The layout every Moonswing app window shares: a header across the top, a
// sidebar of pages down the left that folds to its icons, and the page it has
// picked beside it — a page being a header and a content column, centred and
// capped so a line of prose never runs the width of a wide window.
//
// Settings (`moonsettings`), the todo board (`moonkan`), the code dashboard
// (`moonlab`) and the system monitor (`moonmonitor`) are all built from
// these, so they cannot drift apart; a new app is built from them too. Everything is drawn in
// the host's style and glyphs, like every other control in this package.

import 'package:flutter/widgets.dart';

import 'controls.dart';
import 'glyph.dart';
import 'hover_region.dart';
import 'style.dart';

/// The sidebar's width, open.
const double kMoonswingSidebarWidth = 180;

/// The sidebar's width, folded to its icons.
const double kMoonswingSidebarCollapsedWidth = 52;

/// The height of one of the sidebar's rows.
const double kMoonswingSidebarRowHeight = 38;

/// The widest a page's content column is drawn.
const double kMoonswingPageMaxWidth = 760;

/// A page's padding around its content column, below its header.
const EdgeInsets kMoonswingPagePadding = EdgeInsets.fromLTRB(32, 8, 32, 48);

/// The padding around a page's header.
const EdgeInsets kMoonswingPageHeaderPadding = EdgeInsets.fromLTRB(
  32,
  28,
  32,
  20,
);

/// The padding around an app window's header.
const EdgeInsets kMoonswingAppHeaderPadding = EdgeInsets.fromLTRB(
  18,
  12,
  18,
  12,
);

/// How much of the foreground an app window's header is washed with, over the
/// window's own fill — twice a section card's, so the header is the heaviest
/// surface in the window on a dark palette and a light one alike.
const double kMoonswingAppHeaderWash = 0.07;

/// The thickness of the rule under an app window's header.
const double kMoonswingAppHeaderRule = 1;

/// An app's window: [header] across the top (none where the embedding has
/// one of its own), and under it [sidebar] beside [body], with a hairline
/// between.
///
/// The header sets itself apart from what is under it ([MoonswingAppHeader]:
/// a band of its own fill, closed by a rule), so nothing here draws a line
/// between them.
///
/// Given [minBodyWidth], a [MoonswingSidebar] in [sidebar] is held folded,
/// its fold button inert, while opening it would leave the page narrower than
/// that — for pages that cannot shrink past a point (a table of fixed
/// columns). It costs a layout builder over the whole window, which relays out
/// and repaints the page whenever anything in it rebuilds, so a page that
/// does not need it passes none.
class MoonswingAppScaffold extends StatelessWidget {
  const MoonswingAppScaffold({
    super.key,
    this.header,
    required this.sidebar,
    required this.body,
    this.minBodyWidth,
  });

  final Widget? header;
  final Widget sidebar;
  final Widget body;
  final double? minBodyWidth;

  @override
  Widget build(BuildContext context) {
    final theme = MoonswingStyle.of(context);
    final header = this.header;
    final minBodyWidth = this.minBodyWidth;
    final row = Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        sidebar,
        Container(width: 1, color: theme.divider),
        Expanded(child: body),
      ],
    );
    // The row is built once, outside the builder, so a change of width
    // rebuilds only what reads the room: the sidebar.
    final main = minBodyWidth == null
        ? row
        : LayoutBuilder(
            builder: (context, constraints) => _SidebarRoom(
              open:
                  constraints.maxWidth - kMoonswingSidebarWidth - 1 >=
                  minBodyWidth,
              child: row,
            ),
          );
    if (header == null) return main;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        header,
        Expanded(child: main),
      ],
    );
  }
}

/// An app window's header: its [title], and [trailing] at the far end — the
/// app's search, where it has one.
///
/// It is a band of its own: washed with the foreground
/// ([kMoonswingAppHeaderWash]) and closed by a rule in the theme's divider,
/// so the window's chrome never reads as the first row of the page under it.
/// A wash rather than a palette key, because no theme key is a second surface
/// on every palette — `control_surface` is a white field on one and a dark
/// tint on another. The rule is part of the header's own height.
class MoonswingAppHeader extends StatelessWidget {
  const MoonswingAppHeader({super.key, required this.title, this.trailing});

  final String title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final theme = MoonswingStyle.of(context);
    final trailing = this.trailing;
    // A `Container`, which insets its child by the border: the rule is under
    // the padding, never painted across it.
    return Container(
      decoration: BoxDecoration(
        color: theme.popupForeground.withValues(alpha: kMoonswingAppHeaderWash),
        border: Border(
          bottom: BorderSide(
            color: theme.divider,
            width: kMoonswingAppHeaderRule,
          ),
        ),
      ),
      padding: kMoonswingAppHeaderPadding,
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: MoonswingFontSizes.title,
                fontFamily: theme.fontFamily,
                fontWeight: FontWeight.w600,
                color: theme.popupForeground,
              ),
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}

/// Whether a [MoonswingSidebar] has room to open; see
/// [MoonswingAppScaffold.minBodyWidth].
class _SidebarRoom extends InheritedWidget {
  const _SidebarRoom({required this.open, required super.child});

  final bool open;

  static bool canOpen(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_SidebarRoom>()?.open ?? true;

  @override
  bool updateShouldNotify(_SidebarRoom oldWidget) => open != oldWidget.open;
}

/// One of a [MoonswingSidebar]'s pages.
@immutable
class MoonswingSidebarItem<T> {
  const MoonswingSidebarItem({
    required this.id,
    required this.label,
    required this.glyph,
    this.disabledReason,
  });

  /// What [MoonswingSidebar.onSelected] reports.
  final T id;
  final String label;
  final MoonswingGlyph glyph;

  /// Non-null greys the row out, makes it inert, and is shown when the
  /// pointer rests on it.
  final String? disabledReason;
}

/// The pages of an app down its left side, [selected] marked, a click on
/// another reported through [onSelected].
///
/// Given [collapsed], a button at its foot folds it to its icons, each then
/// named on hover; the embedder owns the notifier, so it decides how long the
/// choice lasts. Without it, the sidebar cannot fold. Where its
/// [MoonswingAppScaffold] says there is no room to open it, it is folded
/// whatever the notifier holds, and the notifier is left alone, so it opens
/// again as the room comes back.
class MoonswingSidebar<T> extends StatelessWidget {
  const MoonswingSidebar({
    super.key,
    required this.items,
    required this.selected,
    required this.onSelected,
    this.collapsed,
  });

  final List<MoonswingSidebarItem<T>> items;
  final T selected;
  final ValueChanged<T> onSelected;
  final ValueNotifier<bool>? collapsed;

  @override
  Widget build(BuildContext context) {
    final collapsed = this.collapsed;
    final room = _SidebarRoom.canOpen(context);
    if (collapsed == null) return _build(folded: !room, room: room);
    return ValueListenableBuilder<bool>(
      valueListenable: collapsed,
      builder: (context, folded, _) =>
          _build(folded: folded || !room, room: room),
    );
  }

  Widget _build({required bool folded, required bool room}) {
    final collapsed = this.collapsed;
    return SizedBox(
      width: folded ? kMoonswingSidebarCollapsedWidth : kMoonswingSidebarWidth,
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              // More pages than the window is tall scroll rather than
              // overflow.
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final item in items)
                      _SidebarRow(
                        glyph: item.glyph,
                        label: item.label,
                        tooltip: item.disabledReason,
                        folded: folded,
                        selected: item.id == selected,
                        enabled: item.disabledReason == null,
                        onTap: () => onSelected(item.id),
                      ),
                  ],
                ),
              ),
            ),
            if (collapsed != null)
              _SidebarRow(
                glyph: folded
                    ? MoonswingGlyph.chevronRight
                    : MoonswingGlyph.chevronLeft,
                label: folded ? 'Expand' : 'Collapse',
                tooltip: room ? null : 'No room to expand',
                folded: folded,
                selected: false,
                enabled: room,
                quiet: true,
                onTap: () => collapsed.value = !folded,
              ),
          ],
        ),
      ),
    );
  }
}

class _SidebarRow extends StatelessWidget {
  const _SidebarRow({
    required this.glyph,
    required this.label,
    required this.folded,
    required this.selected,
    required this.onTap,
    this.tooltip,
    this.enabled = true,
    this.quiet = false,
  });

  final MoonswingGlyph glyph;
  final String label;
  final bool folded;
  final bool selected;
  final bool enabled;
  final VoidCallback onTap;

  /// Shown on hover in place of the label a folded row has no room for.
  final String? tooltip;

  /// Drawn quieter than a page: the fold button.
  final bool quiet;

  @override
  Widget build(BuildContext context) {
    final message = tooltip ?? (folded ? label : null);
    return MoonswingTooltip(
      message: message,
      child: MoonswingHoverRegion(
        enabled: enabled,
        onTap: enabled ? onTap : null,
        builder: (context, hovered) =>
            _buildRow(context, hovered: enabled && hovered),
      ),
    );
  }

  Widget _buildRow(BuildContext context, {required bool hovered}) {
    final theme = MoonswingStyle.of(context);
    final alpha = !enabled
        ? 0.35
        : quiet && !hovered
        ? 0.5
        : 0.8;
    final foreground = selected
        ? theme.accentText
        : theme.popupForeground.withValues(alpha: alpha);
    final icon = MoonswingIcon(
      glyph,
      size: MoonswingFontSizes.body,
      color: foreground,
    );
    return Container(
      height: kMoonswingSidebarRowHeight,
      padding: EdgeInsets.symmetric(horizontal: folded ? 0 : 12),
      alignment: folded ? Alignment.center : Alignment.centerLeft,
      decoration: BoxDecoration(
        color: selected
            ? theme.accent.withValues(alpha: 0.25)
            : hovered
            ? theme.surfaceHover
            : const Color(0x00000000),
        borderRadius: BorderRadius.circular(MoonswingRadii.control),
      ),
      child: folded
          ? icon
          : Row(
              children: [
                SizedBox(
                  width: MoonswingFontSizes.body + 4,
                  child: Center(child: icon),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: MoonswingFontSizes.body,
                      fontFamily: theme.fontFamily,
                      color: foreground,
                      fontWeight: selected
                          ? FontWeight.w600
                          : FontWeight.normal,
                    ),
                  ),
                ),
              ],
            ),
    );
  }
}

/// [child] in a page's content column: centred in the page, [maxWidth] wide
/// at most, inset by [padding].
///
/// The child is held to the column's width (or the page's, if that is less),
/// so a child sized by its content still starts on the column's left edge
/// rather than being centred on its own.
class MoonswingPageColumn extends StatelessWidget {
  const MoonswingPageColumn({
    super.key,
    this.padding = const EdgeInsets.symmetric(horizontal: 32),
    this.maxWidth = kMoonswingPageMaxWidth,
    required this.child,
  });

  final EdgeInsets padding;
  final double maxWidth;
  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
    padding: padding,
    child: Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(minWidth: maxWidth, maxWidth: maxWidth),
        child: child,
      ),
    ),
  );
}

/// The header a page opens with, in the page's content column: its [title], a
/// [subtitle] saying what it is for, [leading] before them (a back button)
/// and [trailing] at the far end (the page's own buttons).
class MoonswingPageHeader extends StatelessWidget {
  const MoonswingPageHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.subtitleMaxLines,
    this.leading,
    this.trailing,
  });

  final String title;
  final String? subtitle;

  /// Null wraps freely; a path passes 1 so it ellipsises.
  final int? subtitleMaxLines;
  final Widget? leading;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final theme = MoonswingStyle.of(context);
    final subtitle = this.subtitle;
    final leading = this.leading;
    final trailing = this.trailing;
    return MoonswingPageColumn(
      padding: kMoonswingPageHeaderPadding,
      child: Row(
        children: [
          if (leading != null) ...[leading, const SizedBox(width: 10)],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: MoonswingFontSizes.heading,
                    fontFamily: theme.fontFamily,
                    color: theme.popupForeground,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                if (subtitle != null && subtitle.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    subtitle,
                    maxLines: subtitleMaxLines,
                    overflow: subtitleMaxLines == null
                        ? null
                        : TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: MoonswingFontSizes.body,
                      fontFamily: theme.fontFamily,
                      color: theme.popupForeground.withValues(alpha: 0.55),
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (trailing != null) ...[const SizedBox(width: 12), trailing],
        ],
      ),
    );
  }
}
