// ignore_for_file: library_private_types_in_public_api

import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart' show GestureBinding;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderSliverEdgeInsetsPadding;
import 'package:flutter/services.dart';
import 'package:moonswing_core/config.dart' show ThemeConfig;
import 'package:moonswing_core/config_store.dart';
import 'package:moonswing_core/editable_text_mouse.dart';
import 'package:moonswing_core/emoji/emoji_clipboard.dart';
import 'package:moonswing_core/icons/shell_glyph.dart';
import 'package:moonswing_core/icons/shell_icon.dart';
import 'package:moonswing_core/root_modal.dart';
import 'package:moonsettings/settings/settings_highlight.dart';
import 'package:moonsettings/settings/settings_list.dart';
import 'package:moonsettings/settings/settings_search.dart';
import 'package:moonswing_core/hover_region.dart';
import 'package:moonswing_core/loading_indicator.dart';
import 'package:moonswing_core/popup_surface.dart';
import 'package:moonswing_core/popup_transition.dart';
import 'package:moonswing_core/search_list.dart';
import 'package:moonswing_core/shared_scopes.dart';
import 'package:moonswing_core/theme/font_face_warmer.dart';
import 'package:moonswing_core/theme/tokens.dart';
import 'package:moonswing_core/window_popup.dart';
import 'package:moonswing_host/moonswing_host.dart'
    show
        MoonswingPageColumn,
        MoonswingPageHeader,
        kMoonswingPageMaxWidth,
        kMoonswingPagePadding;

export 'package:moonsettings/settings/settings_list.dart';

/// Themed form controls shared by the panels inside the settings overlay.
///
/// Extracted from `shell.dart` when the calendar tab needed the same headers,
/// rows, fields and icon buttons: two copies of this styling would drift apart
/// the first time the theme changed.

// ---------------------------------------------------------------------------
// Subscription seams
// ---------------------------------------------------------------------------

/// Rebuilds [builder] only when [selector]'s value changes between notifies of
/// [listenable].
///
/// The stores behind the settings UI notify far more often than the values a
/// given widget renders actually move: [ConfigStore] notifies once per keystroke
/// in any field anywhere in the pane, and `ThemeStore` on every frame of a
/// colour-picker drag. A plain [ListenableBuilder] around a page therefore
/// rebuilds every row of it for one digit typed into one of them.
///
/// This holds the last selected value, re-reads it on each notify, and
/// `setState`s only when `==` says it moved.
class StoreSelector<T> extends StatefulWidget {
  const StoreSelector({
    super.key,
    required this.listenable,
    required this.selector,
    required this.builder,
  });

  final Listenable listenable;
  final T Function() selector;
  final Widget Function(BuildContext context, T value) builder;

  @override
  State<StoreSelector<T>> createState() => _StoreSelectorState<T>();
}

class _StoreSelectorState<T> extends State<StoreSelector<T>> {
  late T _value;

  @override
  void initState() {
    super.initState();
    _value = widget.selector();
    widget.listenable.addListener(_onNotify);
  }

  @override
  void didUpdateWidget(covariant StoreSelector<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.listenable, widget.listenable)) {
      oldWidget.listenable.removeListener(_onNotify);
      widget.listenable.addListener(_onNotify);
    }
    // A parent rebuild hands in a fresh selector closure; re-read so a value
    // that changed while this widget was not listening to it is not stale.
    _value = widget.selector();
  }

  @override
  void dispose() {
    widget.listenable.removeListener(_onNotify);
    super.dispose();
  }

  void _onNotify() {
    final next = widget.selector();
    if (next == _value) return;
    setState(() => _value = next);
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _value);
}

/// One [ConfigStore] key, and only the widgets that render it.
///
/// [StoreSelector] specialized to the shape every settings section wants. The
/// page-level `ListenableBuilder` this replaces rebuilt all forty-five rows of
/// the Theme page for one digit typed into one field.
///
/// Wrap the row's *control*, and anything else whose text depends on the same
/// key. A control that owns its own `TextEditingController` and reads `initial`
/// once still belongs in one — the selector's `==` check means a notify that did
/// not move this key does not even `setState`.
class ConfigValue<T> extends StatelessWidget {
  const ConfigValue({
    super.key,
    required this.store,
    required this.path,
    required this.builder,
    this.fallback,
  });

  final ConfigStore store;

  /// The `config.toml` path, as [ConfigStore.get] takes it.
  final List<String> path;

  /// Answered in place of a missing or wrongly-typed value, so the builder's
  /// argument is the value the row should render rather than a null it has to
  /// re-default itself.
  final T? fallback;

  final Widget Function(BuildContext context, T? value) builder;

  @override
  Widget build(BuildContext context) => StoreSelector<T?>(
    listenable: store,
    selector: () => store.get<T>(path) ?? fallback,
    builder: builder,
  );
}

// ---------------------------------------------------------------------------
// Layout helpers
// ---------------------------------------------------------------------------

/// The widest a settings page's content grows.
///
/// A settings pane is as wide as whatever is left of the window beside the
/// sidebar, which on a wide output is most of the screen. Rows sized to their
/// content left-aligned in that put every control on the left third of the pane
/// and a field of empty fill to the right of it, so a page read as crammed into
/// a corner. Content is a column of at most this width, centred in the pane,
/// and the header over it is centred to the same column — so a page's title,
/// its sections and their cards all start on one edge.
///
/// The page column every Moonswing app shares ([kMoonswingPageMaxWidth]).
const double kSettingsContentMaxWidth = kMoonswingPageMaxWidth;

/// The pane's own inset around that column: the gutter it keeps from the
/// sidebar and the panel's edge however narrow the pane is, and the air under
/// the last section.
const EdgeInsets kSettingsPagePadding = kMoonswingPagePadding;

/// The space between one section and the next on a page.
///
/// Sections are told apart by their cards and the room around them, not by a
/// rule: a gap this wide is what lets the eye find a page's groups at a
/// glance, and a rule between them is a second way of saying it.
const double kSettingsSectionGap = 36;

/// [kSettingsSectionGap] as a sliver, for the space between two sections in a
/// page's [SliverMainAxisGroup].
class SliverSettingsSectionGap extends StatelessWidget {
  const SliverSettingsSectionGap({super.key});

  @override
  Widget build(BuildContext context) =>
      const SliverToBoxAdapter(child: SizedBox(height: kSettingsSectionGap));
}

/// A settings page's body sliver, centred in the pane at no more than
/// [kSettingsContentMaxWidth] and inset by [kSettingsPagePadding].
///
/// A render object of its own rather than a `SliverLayoutBuilder` working out a
/// [SliverPadding]: a layout builder rebuilds a dirty descendant *during its own
/// layout*, so a hover anywhere on the page would relayout the page — the trap
/// [SettingsRow]'s layout documents. This is [SliverPadding] with its
/// horizontal insets worked out from the viewport's width at layout, so it
/// paints, hit-tests and reveals (`ensureVisible`, the search's jump) exactly as
/// a padded sliver does.
class SliverSettingsPage extends SingleChildRenderObjectWidget {
  const SliverSettingsPage({
    super.key,
    this.padding = kSettingsPagePadding,
    this.maxWidth = kSettingsContentMaxWidth,
    required Widget sliver,
  }) : super(child: sliver);

  /// The least inset on every side. The horizontal halves grow to centre the
  /// column once the pane is wider than [maxWidth] plus them.
  final EdgeInsets padding;

  final double maxWidth;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderSliverSettingsPage(padding: padding, maxWidth: maxWidth);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderSliverSettingsPage renderObject,
  ) {
    renderObject
      ..padding = padding
      ..maxWidth = maxWidth;
  }
}

class _RenderSliverSettingsPage extends RenderSliverEdgeInsetsPadding {
  _RenderSliverSettingsPage({
    required EdgeInsets padding,
    required double maxWidth,
  }) : _padding = padding,
       _maxWidth = maxWidth;

  EdgeInsets get padding => _padding;
  EdgeInsets _padding;
  set padding(EdgeInsets value) {
    if (value == _padding) return;
    _padding = value;
    markNeedsLayout();
  }

  double get maxWidth => _maxWidth;
  double _maxWidth;
  set maxWidth(double value) {
    if (value == _maxWidth) return;
    _maxWidth = value;
    markNeedsLayout();
  }

  EdgeInsets? _resolved;

  @override
  EdgeInsets? get resolvedPadding => _resolved;

  @override
  void performLayout() {
    // Only ever inside a vertical scroller, whose cross axis is the width; a
    // horizontal one gets the padding as given.
    if (constraints.axis == Axis.vertical) {
      final extra = settingsCentringInset(
        constraints.crossAxisExtent,
        padding: padding,
        maxWidth: maxWidth,
      );
      _resolved = padding.copyWith(
        left: padding.left + extra,
        right: padding.right + extra,
      );
    } else {
      _resolved = padding;
    }
    super.performLayout();
  }
}

/// How much further than [padding] each side is pushed in to centre a column of
/// at most [maxWidth] in [width]. Never negative.
@visibleForTesting
double settingsCentringInset(
  double width, {
  EdgeInsets padding = kSettingsPagePadding,
  double maxWidth = kSettingsContentMaxWidth,
}) => math.max(0, (width - padding.horizontal - maxWidth) / 2);

/// The box counterpart of [SliverSettingsPage]: [child] at the content column's
/// width, centred, for a page — or a header — that is not a sliver.
///
/// [padding] defaults to the page's horizontal gutter alone; a page body passes
/// [kSettingsPagePadding] for the vertical air too.
class SettingsPageColumn extends StatelessWidget {
  const SettingsPageColumn({
    super.key,
    this.padding = const EdgeInsets.symmetric(horizontal: 32),
    this.maxWidth = kSettingsContentMaxWidth,
    required this.child,
  });

  final EdgeInsets padding;
  final double maxWidth;
  final Widget child;

  /// The column every Moonswing app's pages share.
  @override
  Widget build(BuildContext context) =>
      MoonswingPageColumn(padding: padding, maxWidth: maxWidth, child: child);
}

/// A page body that is one scrolling list of box children, in the content
/// column — what a `ListView` with padding was on the pages written before the
/// column existed.
class SettingsPageList extends StatelessWidget {
  const SettingsPageList({super.key, required List<Widget> this.children})
    : itemCount = 0,
      itemBuilder = null,
      separatorBuilder = null;

  /// `ListView.separated`'s shape.
  const SettingsPageList.separated({
    super.key,
    required this.itemCount,
    required IndexedWidgetBuilder this.itemBuilder,
    required IndexedWidgetBuilder this.separatorBuilder,
  }) : children = null;

  final List<Widget>? children;
  final int itemCount;
  final IndexedWidgetBuilder? itemBuilder;
  final IndexedWidgetBuilder? separatorBuilder;

  @override
  Widget build(BuildContext context) {
    final children = this.children;
    return CustomScrollView(
      slivers: [
        SliverSettingsPage(
          padding: kSettingsPagePadding.copyWith(top: 24),
          sliver: children != null
              ? SliverList.list(children: children)
              : SliverList.separated(
                  itemCount: itemCount,
                  itemBuilder: itemBuilder!,
                  separatorBuilder: separatorBuilder!,
                ),
        ),
      ],
    );
  }
}

/// A settings page's title, centred over its content column.
///
/// Every page used to hand-roll this: a bold 16px label tight against the
/// pane's top-left corner over a hairline the full width of the pane. It is a
/// quieter, larger title with room above it and no rule, because what follows
/// it is already set apart by the cards its sections sit on.
///
/// [onBack] puts a back arrow before the title, for a page pushed onto a nested
/// navigator; [subtitle] is a muted line under it — a file path, a sentence on
/// what the page is for; [trailing] sits at the column's right edge, for a
/// page-wide switch or action.
class SettingsPageHeader extends StatelessWidget {
  const SettingsPageHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.onBack,
    this.trailing,
    this.subtitleMaxLines,
  });

  final String title;
  final String? subtitle;
  final VoidCallback? onBack;
  final Widget? trailing;

  /// Null wraps freely; a path passes 1 so it ellipsises.
  final int? subtitleMaxLines;

  /// The page header every Moonswing app's pages share, with the settings'
  /// own back button.
  @override
  Widget build(BuildContext context) {
    final onBack = this.onBack;
    return MoonswingPageHeader(
      title: title,
      subtitle: subtitle,
      subtitleMaxLines: subtitleMaxLines,
      trailing: trailing,
      leading: onBack == null
          ? null
          : SettingsIconButton(
              icon: ShellGlyph.arrowLeft,
              size: 14,
              tooltip: 'Back',
              onTap: onBack,
            ),
    );
  }
}

/// A hairline the width of the content it separates — never the pane's.
///
/// For the few places a rule still earns its keep (a run of items inside one
/// card, a footer under a scroller); between sections, [kSettingsSectionGap] is
/// the separator.
class SettingsRule extends StatelessWidget {
  const SettingsRule({super.key, this.indent = 0});

  /// Inset at either end, for a rule inside a card's padding.
  final double indent;

  @override
  Widget build(BuildContext context) {
    final theme = ThemeScope.of(context);
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: indent),
      child: Container(
        height: 1,
        color: theme.divider.withValues(alpha: theme.divider.a * 0.7),
      ),
    );
  }
}

class SettingsSection extends StatelessWidget {
  const SettingsSection({
    super.key,
    required this.label,
    required this.children,
    this.trailing,
    this.info,
  });

  final String label;
  final List<Widget> children;

  /// Right-aligned action on the section's heading row — the slot
  /// [SettingsSubLabel.trailing] gives a list inside a section, for a section
  /// whose whole body *is* the collection.
  final Widget? trailing;

  /// What the section is for, behind a [SettingsInfoTip] beside its label.
  final String? info;

  @override
  Widget build(BuildContext context) {
    final theme = ThemeScope.of(context);
    final roomy = SettingsPaneStyle.of(context).roomy;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SettingsSectionHeading(label: label, trailing: trailing, info: info),
        const SizedBox(height: kSettingsHeadingGap),
        if (children.isNotEmpty)
          Container(
            width: double.infinity,
            padding: settingsCardPadding(roomy: roomy),
            decoration: settingsCardDecoration(theme),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: children,
            ),
          ),
      ],
    );
  }
}

/// The card a section's rows sit on.
///
/// The rows used to run straight down the pane's background with nothing to
/// say where one group ended and the next began, so a page read as one long
/// column of labels. A faint wash — the foreground at a few percent rather than
/// [ThemeConfig.controlSurface], which is what the fields and list rows *inside*
/// the card are filled with and would make them vanish into it — plus the
/// theme's hairline, groups a section without competing with its controls.
BoxDecoration settingsCardDecoration(ThemeConfig theme) => BoxDecoration(
  color: theme.popupForeground.withValues(alpha: 0.035),
  borderRadius: BorderRadius.circular(ShellRadii.card),
  border: Border.all(color: theme.divider),
);

/// The inset inside [settingsCardDecoration].
///
/// Wide enough that a row's label does not sit against the card's rim, and
/// tall enough that the first and last rows are not pressed to its top and
/// bottom — the card is the section, so it needs room to read as one.
EdgeInsets settingsCardPadding({required bool roomy}) => roomy
    ? const EdgeInsets.fromLTRB(24, 12, 24, 12)
    : const EdgeInsets.fromLTRB(20, 10, 20, 10);

/// The space between a section's heading and its card.
const double kSettingsHeadingGap = 12;

/// The heading row [SettingsSection] and [SliverSettingsSection] share.
///
/// Extracted so a section's label cannot render one way in the box form and
/// another in the sliver form.
class SettingsSectionHeading extends StatelessWidget {
  const SettingsSectionHeading({
    super.key,
    required this.label,
    this.trailing,
    this.info,
  });

  final String label;
  final Widget? trailing;
  final String? info;

  @override
  Widget build(BuildContext context) {
    final info = this.info;
    final Widget heading = info == null
        ? SettingsSectionLabel(label)
        : Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(child: SettingsSectionLabel(label)),
              const SizedBox(width: 6),
              SettingsInfoTip(info),
            ],
          );
    final trailing = this.trailing;
    if (trailing == null) return heading;
    return Row(
      children: [
        Expanded(
          child: Align(alignment: Alignment.centerLeft, child: heading),
        ),
        const SizedBox(width: 12),
        trailing,
      ],
    );
  }
}

/// [SettingsSection] for a section that *is* the page, in a page whose scroller
/// is a [CustomScrollView].
///
/// Same label, trailing slot and children, emitted as slivers so the list is
/// lazy and each child gets its repaint boundary from the sliver. The box
/// [SettingsSection] is still what a section nested inside another scroller
/// wants, and is unchanged.
///
/// Laziness is the point: a child off the bottom of the viewport is never
/// *mounted*. `background.dart` puts up to a hundred and twenty `Image.file`
/// tiles on one page, and `Image` resolves its provider on mount rather than on
/// first paint, so every one decoded whether or not it was scrolled to.
class SliverSettingsSection extends StatelessWidget {
  const SliverSettingsSection({
    super.key,
    required this.label,
    required this.children,
    this.trailing,
    this.info,
    this.fillLast = false,
  });

  final String label;

  /// Box widgets, as [SettingsSection.children] takes them. A child that is
  /// already a sliver belongs in [slivers] instead.
  final List<Widget> children;

  /// Whether the last child is given the rest of the page's height, for a
  /// section that ends the page with a [SettingsList] — which then reaches the
  /// foot of the pane rather than stopping short of it. See
  /// [SliverSettingsFill]. Only meaningful on the last section of a page.
  final bool fillLast;

  final Widget? trailing;

  /// See [SettingsSection.info].
  final String? info;

  @override
  Widget build(BuildContext context) {
    final roomy = SettingsPaneStyle.of(context).roomy;
    final group = _group(context, roomy);
    // A roomy pane stacks its sections straight on top of one another, so the
    // gap between them is the section's own: trailing, so the first heading
    // stays level with the page's top padding. Everywhere else a page puts a
    // [SliverSettingsSectionGap] between its sections.
    if (!roomy) return group;
    return SliverPadding(
      padding: const EdgeInsets.only(bottom: kSettingsSectionGap),
      sliver: group,
    );
  }

  Widget _group(BuildContext context, bool roomy) => SliverMainAxisGroup(
    slivers: [
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.only(bottom: kSettingsHeadingGap),
          child: SettingsSectionHeading(
            label: label,
            trailing: trailing,
            info: info,
          ),
        ),
      ),
      // The box section's card, as a sliver decoration so the list inside it
      // stays lazy: a `Container` here would need the children as one box.
      // `DecoratedSliver` paints from the sliver's geometry, so the card's
      // rounded ends scroll with it rather than pinning to the viewport.
      if (children.isNotEmpty)
        DecoratedSliver(
          decoration: settingsCardDecoration(ThemeScope.of(context)),
          sliver: SliverPadding(
            padding: settingsCardPadding(roomy: roomy),
            // `SliverList.list`, not `.builder`: these children are declarative
            // tables whose construction is trivial. What is expensive is element
            // inflation and layout, and `SliverChildListDelegate` is already
            // lazy in exactly that.
            //
            // `addRepaintBoundaries` stays on, so a [SettingsRow] child ends up
            // inside two boundaries. That is the right trade: [SettingsRow]
            // cannot drop its own, because it is also used nested inside the
            // *box* sections on the audio and display pages, where nothing else
            // would supply one.
            sliver: fillLast
                ? SliverMainAxisGroup(
                    slivers: [
                      SliverList.list(
                        children: children.sublist(0, children.length - 1),
                      ),
                      // Inside the card, so the card grows with it. Its own
                      // boundary, which the `SliverList` would otherwise have
                      // given it.
                      SliverSettingsFill(
                        child: RepaintBoundary(child: children.last),
                      ),
                    ],
                  )
                : SliverList.list(children: children),
          ),
        ),
    ],
  );
}

/// A section's heading.
///
/// Written as it is spelt, at the size of a row's label and a medium weight —
/// not a small, tracked, bold capital eyebrow. Capitals in a column of them
/// shout, and at caption size they were harder to read than the rows they
/// named. Set slightly lighter than the rows, it tells the eye where a group
/// begins without competing with what is in it; the card under it and the gap
/// above it do the rest.
class SettingsSectionLabel extends StatelessWidget {
  const SettingsSectionLabel(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = ThemeScope.of(context);
    return Text(
      text,
      style: TextStyle(
        fontSize: ShellFontSizes.label,
        fontFamily: theme.fontFamily,
        color: theme.popupForeground.withValues(alpha: 0.78),
        fontWeight: FontWeight.w500,
      ),
    );
  }
}

/// The heading over one list inside a section — "Pinned items", "Shown",
/// "Left modules".
///
/// [trailing] is an action right-aligned on the heading row, for a collection
/// that is not a [SettingsList] — a [SettingsList] closes with its own add row.
class SettingsSubLabel extends StatelessWidget {
  const SettingsSubLabel(this.text, {super.key, this.trailing, this.info});

  final String text;

  /// Right-aligned action for the list this heading names, or null for a
  /// heading with nothing to add to.
  final Widget? trailing;

  /// What the list is, behind a [SettingsInfoTip] beside the heading.
  final String? info;

  @override
  Widget build(BuildContext context) {
    final theme = ThemeScope.of(context);
    final text = Text(
      this.text,
      style: TextStyle(
        fontSize: ShellFontSizes.body,
        fontFamily: theme.fontFamily,
        color: theme.popupForeground.withValues(alpha: 0.6),
        fontWeight: FontWeight.w500,
      ),
    );
    final info = this.info;
    final Widget label = info == null
        ? text
        : Row(
            children: [
              Flexible(child: text),
              const SizedBox(width: 4),
              SettingsInfoTip(info),
            ],
          );
    final trailing = this.trailing;
    return Padding(
      padding: const EdgeInsets.only(top: 16, bottom: 4),
      child: trailing == null
          ? label
          : Row(
              children: [
                Expanded(child: label),
                const SizedBox(width: 12),
                trailing,
              ],
            ),
    );
  }
}

class SettingsHint extends StatelessWidget {
  const SettingsHint(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = ThemeScope.of(context);
    return Text(
      text,
      style: TextStyle(
        fontSize: 12,
        fontFamily: theme.fontFamily,
        color: theme.popupForeground.withValues(alpha: 0.5),
      ),
    );
  }
}

/// How a settings pane spaces its rows, and whether a catalogued row explains
/// itself.
///
/// The default is the dense layout every Shell page is built for. A pane made
/// of long runs of near-identical rows — Window Manager, where a category is a
/// dozen numbers in a column — asks for [roomy] instead, so the rows sit
/// further apart.
///
/// Every catalogued row explains itself by default ([fieldInfo]): its
/// description goes behind a [SettingsInfoTip] beside the label, which is the
/// one place prose about a setting lives. Paragraphs of [SettingsHint] under
/// the rows were the older way, and they pushed each label further from the
/// row below it than from its own control.
///
/// Read by [SettingsRow], [SettingsListRow] and [SliverSettingsSection], so a
/// pane sets it once at the top rather than threading a flag through every
/// call site.
class SettingsPaneStyle extends InheritedWidget {
  const SettingsPaneStyle({
    super.key,
    this.roomy = false,
    this.fieldInfo = true,
    required super.child,
  });

  /// Wider row padding, a wider gap between list cards and between sections.
  final bool roomy;

  /// Whether [SettingsRow.field] shows its [SettingsField.description] behind a
  /// [SettingsInfoTip]. The description is written for the search results
  /// anyway, so a row that shows it is documented exactly once.
  final bool fieldInfo;

  static const SettingsPaneStyle _dense = SettingsPaneStyle(
    child: SizedBox.shrink(),
  );

  static SettingsPaneStyle of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<SettingsPaneStyle>() ?? _dense;

  @override
  bool updateShouldNotify(SettingsPaneStyle oldWidget) =>
      roomy != oldWidget.roomy || fieldInfo != oldWidget.fieldInfo;
}

/// The widest a [SettingsInfoTip] card grows before its text wraps.
const double kSettingsInfoTipMaxWidth = 300;

/// A small "i" that explains the thing beside it while the pointer is over it.
///
/// For the prose a form does not need in order to be *used*, only understood —
/// units, ranges, what miracle does with a value on load. Kept out of the row
/// so a page is its settings rather than its footnotes.
///
/// The card floats in the **root** overlay, like [AnchoredSearchDropdown]'s, so
/// the nested category [Navigator] cannot clip it, and it is wrapped in
/// [IgnorePointer]: a card that took the pointer would fire this icon's exit the
/// moment it appeared, and flicker. A tap toggles it too, for a pointer that
/// never hovers.
///
/// It is its own [RepaintBoundary], so it is safe in a section heading as well
/// as inside a [SettingsRow].
class SettingsInfoTip extends StatefulWidget {
  const SettingsInfoTip(this.message, {super.key});

  final String message;

  @override
  State<SettingsInfoTip> createState() => _SettingsInfoTipState();
}

class _SettingsInfoTipState extends State<SettingsInfoTip> {
  OverlayEntry? _entry;

  @override
  void didUpdateWidget(SettingsInfoTip oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.message != oldWidget.message) _entry?.markNeedsBuild();
  }

  @override
  void dispose() {
    _entry?.remove();
    _entry = null;
    super.dispose();
  }

  void _toggle() => _entry == null ? _show() : _hide();

  void _show() {
    if (_entry != null || !mounted) return;
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    final icon = context.findRenderObject();
    final overlayBox = overlay?.context.findRenderObject();
    if (overlay == null ||
        icon is! RenderBox ||
        !icon.hasSize ||
        !icon.attached ||
        overlayBox is! RenderBox) {
      return;
    }
    final anchor =
        icon.localToGlobal(Offset.zero, ancestor: overlayBox) & icon.size;
    // Resolved against the icon's context, not the overlay's: the root overlay
    // sits above the theme and the font-size scaler, and the tip should read
    // like the page it explains.
    final theme = ThemeScope.of(context);
    final scaler = MediaQuery.textScalerOf(context);
    final direction = Directionality.of(context);
    final entry = OverlayEntry(
      builder: (_) => Stack(
        children: [
          Positioned.fill(
            child: IgnorePointer(
              child: CustomSingleChildLayout(
                delegate: _InfoTipLayout(anchor),
                child: Directionality(
                  textDirection: direction,
                  child: _InfoTipCard(
                    message: widget.message,
                    theme: theme,
                    scaler: scaler,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
    _entry = entry;
    overlay.insert(entry);
  }

  void _hide() {
    _entry?.remove();
    _entry = null;
  }

  @override
  Widget build(BuildContext context) {
    final theme = ThemeScope.of(context);
    return RepaintBoundary(
      child: HoverRegion(
        cursor: SystemMouseCursors.help,
        onEnter: _show,
        onExit: _hide,
        onTap: _toggle,
        builder: (context, hovered) => SizedBox.square(
          dimension: ShellSizes.iconButtonDense,
          child: Center(
            child: ShellIcon(
              ShellGlyph.info,
              size: ShellFontSizes.caption,
              color: hovered
                  ? theme.accentText
                  : theme.popupForeground.withValues(alpha: 0.35),
            ),
          ),
        ),
      ),
    );
  }
}

class _InfoTipCard extends StatelessWidget {
  const _InfoTipCard({
    required this.message,
    required this.theme,
    required this.scaler,
  });

  final String message;
  final ThemeConfig theme;
  final TextScaler scaler;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
    decoration: BoxDecoration(
      // Opaque whatever the theme's alpha: this is prose, read over a form.
      color: theme.popupBackground.withValues(alpha: 1),
      borderRadius: BorderRadius.circular(ShellRadii.control),
      border: Border.all(color: theme.divider),
      boxShadow: const [
        BoxShadow(
          color: Color(0x40000000),
          blurRadius: 12,
          offset: Offset(0, 4),
        ),
      ],
    ),
    child: Text(
      message,
      textScaler: scaler,
      style: TextStyle(
        fontSize: ShellFontSizes.secondary,
        fontFamily: theme.fontFamily,
        height: 1.4,
        color: theme.popupForeground.withValues(alpha: 0.9),
      ),
    ),
  );
}

/// Hangs the card under the icon, starting just left of it (or centred under
/// it, with [centered]), and keeps it on screen: slid left off the right edge,
/// flipped above when there is no room below.
class _InfoTipLayout extends SingleChildLayoutDelegate {
  const _InfoTipLayout(this.anchor, {this.centered = false});

  final Rect anchor;
  final bool centered;

  static const double _gap = 4;
  static const double _margin = 8;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      BoxConstraints(
        maxWidth: math.max(
          0,
          math.min(
            kSettingsInfoTipMaxWidth,
            constraints.maxWidth - 2 * _margin,
          ),
        ),
        maxHeight: math.max(0, constraints.maxHeight - 2 * _margin),
      );

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final maxX = math.max(_margin, size.width - childSize.width - _margin);
    final x =
        (centered ? anchor.center.dx - childSize.width / 2 : anchor.left - 6)
            .clamp(_margin, maxX);
    final below = anchor.bottom + _gap;
    final above = anchor.top - _gap - childSize.height;
    final fitsBelow = below + childSize.height <= size.height - _margin;
    final y = fitsBelow || above < _margin ? below : above;
    return Offset(x, y);
  }

  @override
  bool shouldRelayout(_InfoTipLayout oldDelegate) =>
      anchor != oldDelegate.anchor || centered != oldDelegate.centered;
}

/// How long the pointer rests on a [SettingsTooltip]'s child before it speaks.
const Duration kSettingsTooltipDelay = Duration(milliseconds: 500);

/// Names what [child] does once the pointer has rested on it for
/// [kSettingsTooltipDelay] — for an icon-only button whose glyph alone does not
/// say it.
///
/// The card is [SettingsInfoTip]'s, floated the same way (root overlay,
/// [IgnorePointer]) but centred under the child. It listens without taking
/// part: a [MouseRegion] that is not opaque and a [Listener] that only hears
/// the pointer go down, so the child's own hover and tap are untouched. A press
/// hides it and it stays hidden until the pointer leaves, because a label over
/// what the click just opened is in the way. [message] null wraps nothing.
///
/// [delay] is for a child that is itself the thing being read — a todo card,
/// whose tip is its own title in full — where a tip on every pass of the
/// pointer would be in the way of the board.
class SettingsTooltip extends StatefulWidget {
  const SettingsTooltip({
    super.key,
    required this.message,
    required this.child,
    this.delay = kSettingsTooltipDelay,
  });

  final String? message;
  final Widget child;
  final Duration delay;

  @override
  State<SettingsTooltip> createState() => _SettingsTooltipState();
}

class _SettingsTooltipState extends State<SettingsTooltip> {
  OverlayEntry? _entry;
  Timer? _delay;

  @override
  void didUpdateWidget(SettingsTooltip oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.message == null) {
      _hide();
    } else if (widget.message != oldWidget.message) {
      _entry?.markNeedsBuild();
    }
  }

  @override
  void dispose() {
    _hide();
    super.dispose();
  }

  void _arm() {
    _delay?.cancel();
    _delay = Timer(widget.delay, _show);
  }

  void _show() {
    _delay = null;
    final message = widget.message;
    if (_entry != null || !mounted || message == null) return;
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    final box = context.findRenderObject();
    final overlayBox = overlay?.context.findRenderObject();
    if (overlay == null ||
        box is! RenderBox ||
        !box.hasSize ||
        !box.attached ||
        overlayBox is! RenderBox) {
      return;
    }
    final anchor =
        box.localToGlobal(Offset.zero, ancestor: overlayBox) & box.size;
    final theme = ThemeScope.of(context);
    final scaler = MediaQuery.textScalerOf(context);
    final direction = Directionality.of(context);
    final entry = OverlayEntry(
      builder: (_) => Stack(
        children: [
          Positioned.fill(
            child: IgnorePointer(
              child: CustomSingleChildLayout(
                delegate: _InfoTipLayout(anchor, centered: true),
                child: Directionality(
                  textDirection: direction,
                  child: _InfoTipCard(
                    message: widget.message ?? message,
                    theme: theme,
                    scaler: scaler,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
    _entry = entry;
    overlay.insert(entry);
  }

  void _hide() {
    _delay?.cancel();
    _delay = null;
    _entry?.remove();
    _entry = null;
  }

  @override
  Widget build(BuildContext context) {
    if (widget.message == null) return widget.child;
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) => _hide(),
      child: MouseRegion(
        opaque: false,
        onEnter: (_) => _arm(),
        onExit: (_) => _hide(),
        child: widget.child,
      ),
    );
  }
}

/// The width of a [SettingsRow]'s label column.
///
/// A form reads label-then-value, so the value goes directly after the label
/// rather than at the far edge of the pane: with the label stretched across the
/// row, a wide pane put the two half a screen apart and the eye had to track
/// across the gap to pair them. A fixed column also lines every control on a
/// page up under the one above it, so a page is two columns to scan rather
/// than a ragged edge. Gives way on a row too narrow for it and its control.
const double kSettingsLabelWidth = 220;

/// The gap between a [SettingsRow]'s label column and its control.
const double kSettingsLabelGap = 16;

/// A labelled form row: the label in a fixed column on the left, the [control]
/// directly beside it — see [kSettingsLabelWidth].
///
/// It carries a [RepaintBoundary], and that is load-bearing. A settings page
/// scrolls in a `SingleChildScrollView`, whose viewport is a repaint boundary
/// but whose child is painted inline — so without a boundary below it, a mark
/// anywhere on the page re-records the whole page's display list and the page is
/// never eligible for the raster cache. Every control here is a [HoverRegion],
/// which `setState`s on enter and exit, and `MouseTracker` re-runs its hit test
/// after any frame that changed the layer tree — so a stationary pointer over a
/// scrolling list marks one row after another.
///
/// The boundary goes *here*, and this is the granularity to keep: [SettingsRow]
/// is the intersection of "repeats thirty to forty-five times a page" and
/// "repaints on its own".
///
/// The rule that leaves behind: **anything that hovers has a [RepaintBoundary]
/// above its [HoverRegion], unless it is inside a [SettingsRow].**
///
/// A boundary contains a repaint and nothing else, so the companion discipline
/// is `calendar/clock_column.dart`'s: keep whatever a `HoverRegion.builder`
/// returns hover-*dependent* and hoist the rest into the enclosing `build`.
class SettingsRow extends StatelessWidget {
  const SettingsRow({
    super.key,
    required this.label,
    required this.control,
    this.alignTop = false,
    this.stacked = false,
    this.searchId,
    this.info,
  }) : description = null;

  /// The row for a catalogued [SettingsField].
  ///
  /// The label comes *from* the field rather than being written again beside it,
  /// which stops the search index drifting: renaming a setting renames the row
  /// and the result that finds it in one edit. It also carries the field's id,
  /// the address the search bar's "jump to" scrolls to — see
  /// [SettingsHighlightController].
  SettingsRow.field(
    SettingsField field, {
    super.key,
    required this.control,
    this.alignTop = false,
    this.stacked = false,
    this.info,
  }) : label = field.label,
       searchId = field.id,
       description = field.description;

  final String label;
  final Widget control;
  final bool alignTop;

  /// The label on a line of its own and [control] the pane's full width under
  /// it — for a [SettingsList], which needs the width to be read and, as the
  /// last row on a page, takes whatever height is left (see
  /// [SliverSettingsSection.fillLast]).
  final bool stacked;

  /// Behind a [SettingsInfoTip] beside the label. Wins over [description].
  final String? info;

  /// The catalogued field's description, shown as [info] would be where the
  /// pane asks for it — see [SettingsPaneStyle.fieldInfo].
  final String? description;

  /// [SettingsField.id], for a row the settings search can jump to. Null for a
  /// row that is not in the catalogue — a device in a list, a per-item control.
  final String? searchId;

  @override
  Widget build(BuildContext context) {
    final theme = ThemeScope.of(context);
    final style = SettingsPaneStyle.of(context);
    final searchId = this.searchId;
    final description = this.description;
    final info =
        this.info ??
        (style.fieldInfo && description != null && description.isNotEmpty
            ? description
            : null);
    final text = Text(
      label,
      style: TextStyle(
        fontSize: ShellFontSizes.body,
        fontFamily: theme.fontFamily,
        color: theme.popupForeground.withValues(alpha: 0.9),
      ),
    );
    // The tip hugs the label's last word rather than sitting at the column's
    // far edge, for the reason the column exists at all: it explains *this*
    // label, and an icon out in the gap reads as belonging to the control.
    final labelCell = Padding(
      padding: EdgeInsets.only(top: alignTop ? 10 : 0),
      child: info == null
          ? text
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(child: text),
                const SizedBox(width: 4),
                SettingsInfoTip(info),
              ],
            ),
    );
    return RepaintBoundary(
      child: _SettingsRowHighlight(
        // Null at every row the catalogue does not name, where the widget is a
        // pass-through that builds no state and starts no ticker —
        // `UrgencyFlash`'s rule, for a flash that fires once per search jump.
        searchId: searchId,
        child: Padding(
          padding: EdgeInsets.symmetric(vertical: style.roomy ? 12 : 9),
          child: stacked
              ? SettingsFillColumn(
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: labelCell,
                    ),
                    control,
                  ],
                )
              : _SettingsRowLayout(
                  alignTop: alignTop,
                  label: labelCell,
                  control: control,
                ),
        ),
      ),
    );
  }
}

/// [SettingsRow]'s two columns: the label at [kSettingsLabelWidth], the
/// control after it at its own width, left-aligned.
///
/// The control is laid out first, at its own width — every control in the
/// library is sized by its content — and the label column is what gives way
/// when a narrow pane cannot hold both, so a wide control squeezes its own
/// row's label rather than the page's column.
///
/// Deliberately not a `LayoutBuilder` sizing the column off the row's width.
/// A `LayoutBuilder` rebuilds a dirty descendant *during its own layout*, so a
/// hover anywhere in the control marks the row needing layout, and a relayout
/// steps straight over the [RepaintBoundary] the row exists to provide — the
/// whole section re-records for one tinted icon.
class _SettingsRowLayout extends StatelessWidget {
  const _SettingsRowLayout({
    required this.alignTop,
    required this.label,
    required this.control,
  });

  final bool alignTop;
  final Widget label;
  final Widget control;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: alignTop
        ? CrossAxisAlignment.start
        : CrossAxisAlignment.center,
    children: [
      Flexible(
        child: SizedBox(width: kSettingsLabelWidth, child: label),
      ),
      const SizedBox(width: kSettingsLabelGap),
      control,
    ],
  );
}

/// Pulses a [SettingsRow] the settings search has just jumped to, and scrolls it
/// into view on the way.
///
/// **Nothing about it exists at rest.** With no [searchId] it is a pass-through,
/// and even with one it holds no ticker until a jump claims it — `UrgencyFlash`'s
/// rule, applied to a widget that repeats forty times a page.
///
/// **It reads the controller without depending on it.** The scope is an
/// `InheritedNotifier`, so a row depending on it would rebuild every row on the
/// page twice per jump. It listens to the controller directly and `setState`s
/// only when its own flash moves — `_SelectedIcon`'s arrangement in
/// `desktop/desktop_grid.dart`.
///
/// **The claim is exclusive and the scroll comes after it.** Several rows can
/// carry one id (every panel renders the same "Height"), so
/// [SettingsHighlightController.claim] hands the jump to the first to mount. The
/// scroll is a post-frame `ensureVisible` because the row claims from inside its
/// own first build.
class _SettingsRowHighlight extends StatefulWidget {
  const _SettingsRowHighlight({required this.searchId, required this.child});

  final String? searchId;
  final Widget child;

  @override
  State<_SettingsRowHighlight> createState() => _SettingsRowHighlightState();
}

class _SettingsRowHighlightState extends State<_SettingsRowHighlight>
    with SingleTickerProviderStateMixin {
  SettingsHighlightController? _highlight;
  AnimationController? _flash;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (widget.searchId == null || _highlight != null) return;
    // `readOf`, not `maybeOf`: see the class doc. Null outside a settings
    // overlay, which is what a page pumped alone in a widget test is.
    final highlight = SettingsHighlightScope.readOf(context);
    if (highlight == null) return;
    _highlight = highlight;
    highlight.addListener(_onHighlightChanged);
    // A row mounting *because* of a jump has one waiting for it already — the
    // category view pushes its route and holds the page mounted before this
    // builds — so the pending target is tried here as well as on the notify.
    _onHighlightChanged();
  }

  void _onHighlightChanged() {
    final id = widget.searchId;
    final highlight = _highlight;
    if (id == null || highlight == null) return;
    if (!highlight.claim(id)) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      // Guarded: the row is inside a `CustomScrollView` in every catalogued
      // page, but nothing about [SettingsRow] requires one.
      if (Scrollable.maybeOf(context) != null) {
        Scrollable.ensureVisible(
          context,
          // Just above the middle: the rows a setting is explained by — the
          // `SettingsHint` under it — are below it far more often than above.
          alignment: 0.35,
          duration: Duration.zero,
        );
      }
      // The jump is over the moment the row is on screen. Clearing here is
      // what lets the category view drop back to its ordinary cache extent.
      highlight.clear();
      _startFlash();
    });
  }

  void _startFlash() {
    var flash = _flash;
    if (flash == null) {
      flash = AnimationController(
        vsync: this,
        duration: kSettingsHighlightFlash,
      );
      // Ends itself: the controller is disposed as soon as the pulse finishes,
      // so the widget goes back to being a pass-through rather than leaving a
      // settled ticker and an `AnimatedBuilder` on every row ever searched for.
      flash.addStatusListener((status) {
        if (status != AnimationStatus.completed) return;
        WidgetsBinding.instance.addPostFrameCallback((_) => _endFlash());
      });
      // The controller's existence is what `build` switches on, so creating
      // one is a state change.
      setState(() => _flash = flash);
    }
    flash.forward(from: 0);
  }

  void _endFlash() {
    final flash = _flash;
    if (flash == null) return;
    if (!mounted) {
      flash.dispose();
      _flash = null;
      return;
    }
    setState(() {
      flash.dispose();
      _flash = null;
    });
  }

  @override
  void dispose() {
    _highlight?.removeListener(_onHighlightChanged);
    _flash?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final flash = _flash;
    if (flash == null) return widget.child;
    final theme = ThemeScope.of(context);
    return AnimatedBuilder(
      animation: flash,
      // The row is hover-invariant under the flash, so it is captured rather
      // than rebuilt — `HoverRegion`'s companion discipline, and what keeps this
      // an animated decoration rather than an animated form row.
      child: widget.child,
      builder: (context, child) {
        // A raised cosine resting at exactly 0 in both directions: the row has
        // to pass through the very colour its neighbours are, or the pulse reads
        // as this row being permanently different rather than as the one being
        // pointed at. `UrgencyFlash`'s breath, once.
        final wash = (1 - math.cos(2 * math.pi * flash.value)) / 2;
        if (wash <= 0) return child!;
        return DecoratedBox(
          decoration: BoxDecoration(
            color: theme.accent.withValues(alpha: 0.18 * wash),
            borderRadius: BorderRadius.circular(ShellRadii.control),
            border: Border.all(
              color: theme.accent.withValues(alpha: 0.55 * wash),
            ),
          ),
          child: child,
        );
      },
    );
  }
}

// ---------------------------------------------------------------------------
// Controls
// ---------------------------------------------------------------------------

class SettingsToggle extends StatelessWidget {
  const SettingsToggle({
    super.key,
    required this.value,
    required this.onChanged,
  });

  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = ThemeScope.of(context);
    final color = value ? theme.accent : theme.divider;
    return HoverRegion(
      onTap: () => onChanged(!value),
      builder: (context, hovered) {
        return AnimatedContainer(
          duration: ShellDurations.base,
          width: 44,
          height: 24,
          decoration: BoxDecoration(
            color: hovered ? color.withValues(alpha: 0.8) : color,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Stack(
            children: [
              AnimatedPositioned(
                duration: ShellDurations.base,
                curve: Curves.easeInOut,
                left: value ? 22 : 2,
                top: 2,
                child: Container(
                  width: 20,
                  height: 20,
                  decoration: const BoxDecoration(
                    color: Color(0xFFFFFFFF),
                    shape: BoxShape.circle,
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// One value out of a fixed few, as a [SettingsDropdown]: the settings form's
/// single choice.
///
/// A settings row used to draw its choices as a row of [SettingsSegmented]
/// pills, which read badly as soon as there were more than two — four words
/// side by side in the secondary size, the lit one told apart only by its fill,
/// and a wrap onto a second line on a narrow pane. A trigger showing the one
/// value in use reads as a value, and its list names the rest only when asked.
///
/// [labelOf] defaults to the option's own spelling with its first letter
/// capitalised, which is what [SettingsSegmented] did, so a list of config
/// words (`'top'`, `'fill'`) needs nothing more. [descriptionOf] gives each row
/// a sentence under its label — see [SettingsDropdownItem.description].
class SettingsChoice<T> extends StatelessWidget {
  const SettingsChoice({
    super.key,
    required this.options,
    required this.value,
    required this.onChanged,
    this.labelOf,
    this.descriptionOf,
  });

  final List<T> options;
  final T? value;
  final ValueChanged<T> onChanged;
  final String Function(T option)? labelOf;
  final String? Function(T option)? descriptionOf;

  static String _capitalised(Object? option) {
    final text = '$option';
    if (text.isEmpty) return text;
    return '${text[0].toUpperCase()}${text.substring(1)}';
  }

  @override
  Widget build(BuildContext context) {
    final label = labelOf ?? _capitalised;
    return SettingsDropdown<T>(
      items: [
        for (final option in options)
          SettingsDropdownItem(
            value: option,
            label: label(option),
            description: descriptionOf?.call(option),
          ),
      ],
      selected: value,
      onSelected: onChanged,
    );
  }
}

/// A row of pills, one lit: the *toolbar* form of a single choice — the file
/// picker's type filter, the calendar's Month/Week/Day — where every option is
/// one click away and the strip sits in a header rather than a form. A settings
/// row uses [SettingsChoice].
class SettingsSegmented extends StatelessWidget {
  const SettingsSegmented({
    super.key,
    required this.options,
    required this.value,
    required this.onChanged,
    this.equalWidths = false,
  });

  final List<String> options;
  final String value;
  final ValueChanged<String> onChanged;

  /// Every pill as wide as the widest, on one line that never wraps. For a
  /// switch whose choice reshapes what is around it (the calendar's view), so
  /// the pills read as one fixed control rather than a run of words.
  final bool equalWidths;

  String _label(String o) => '${o[0].toUpperCase()}${o.substring(1)}';

  @override
  Widget build(BuildContext context) {
    if (equalWidths) {
      // A flex child is given the widest one's intrinsic width under an
      // IntrinsicWidth, so equal `Expanded`s come out exactly as wide as the
      // largest label needs.
      return IntrinsicWidth(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final (i, o) in options.indexed) ...[
              if (i > 0) const SizedBox(width: 6),
              Expanded(
                child: SettingsOptionButton(
                  label: _label(o),
                  selected: o == value,
                  onTap: () => onChanged(o),
                ),
              ),
            ],
          ],
        ),
      );
    }
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      alignment: WrapAlignment.end,
      children: [
        for (final o in options)
          SettingsOptionButton(
            label: _label(o),
            selected: o == value,
            onTap: () => onChanged(o),
          ),
      ],
    );
  }
}

/// The multiple-choice form of [SettingsSegmented]: the same pills, any number
/// of them lit at once.
///
/// Added to the library rather than spelled inline where it was first needed
/// (the modifiers of a miracle key binding, which are a `Set<Modifier>`), under
/// this file's own rule — a control the library lacks gets added to the library.
///
/// Generic over the value, because the only set-valued settings in the shell are
/// sets of *enums*, and a `List<String>` form would have every caller mapping
/// names back to members. [labelOf] keeps the display name out of the enum,
/// where `wireName` is the wrong string to show a person.
class SettingsChipToggles<T> extends StatelessWidget {
  const SettingsChipToggles({
    super.key,
    required this.options,
    required this.selected,
    required this.labelOf,
    required this.onChanged,
    this.alignment = WrapAlignment.end,
  });

  final List<T> options;
  final Set<T> selected;
  final String Function(T value) labelOf;

  /// Handed the whole new set, not the value that moved: a caller writing a set
  /// straight through to a configuration wants the set.
  final ValueChanged<Set<T>> onChanged;

  /// Right-aligned by default, like [SettingsSegmented], because that is where a
  /// [SettingsRow]'s control sits. A full-width editor passes `start`.
  final WrapAlignment alignment;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      alignment: alignment,
      children: [
        for (final option in options)
          SettingsOptionButton(
            label: labelOf(option),
            selected: selected.contains(option),
            onTap: () => onChanged(
              selected.contains(option)
                  ? ({...selected}..remove(option))
                  : {...selected, option},
            ),
          ),
      ],
    );
  }
}

class SettingsOptionButton extends StatelessWidget {
  const SettingsOptionButton({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = ThemeScope.of(context);
    return HoverRegion(
      onTap: onTap,
      builder: (context, hovered) {
        final Color bg;
        if (selected) {
          bg = theme.accent;
        } else if (hovered) {
          bg = theme.surfaceHover;
        } else {
          bg = theme.controlSurface;
        }
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(ShellRadii.pill),
            border: Border.all(color: selected ? theme.accent : theme.divider),
          ),
          child: Text(
            label,
            // Centred for a pill stretched past its label by an equal-width
            // [SettingsSegmented]; a shrink-wrapped one looks no different.
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: ShellFontSizes.secondary,
              fontFamily: theme.fontFamily,
              color: selected ? const Color(0xFFFFFFFF) : theme.popupForeground,
            ),
          ),
        );
      },
    );
  }
}

/// A stretch-to-fit action button: accent-filled when [primary], quiet
/// otherwise. Shows a [LoadingIndicator] and refuses taps while [loading] or not
/// [enabled].
class SettingsActionButton extends StatelessWidget {
  const SettingsActionButton({
    super.key,
    required this.label,
    required this.onTap,
    this.primary = false,
    this.destructive = false,
    this.loading = false,
    this.enabled = true,
    this.compact = false,
    this.icon,
  });

  final String label;
  final VoidCallback onTap;
  final bool primary;

  /// Tinted in [kErrorColor], for an act that cannot be undone — a delete
  /// beside the buttons that are not. Not combined with [primary].
  final bool destructive;
  final bool loading;
  final bool enabled;

  /// A glyph before the label, for a row of actions that each go somewhere
  /// different (join a call, open a document) and read faster by shape.
  final ShellGlyph? icon;

  /// The dense inline form used beside a list row (the bluetooth pane's
  /// Connect/Disconnect): tighter padding, the secondary font size, and sized to
  /// its label rather than stretched under a form.
  final bool compact;

  /// [text] behind [icon], when there is one.
  Widget _labelled(Widget text, Color color) {
    final icon = this.icon;
    if (icon == null) return text;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        ShellIcon(icon, size: ShellFontSizes.secondary, color: color),
        const SizedBox(width: 6),
        Flexible(child: text),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = ThemeScope.of(context);
    final canTap = enabled && !loading;
    return HoverRegion(
      enabled: canTap,
      onTap: onTap,
      builder: (context, hovered) {
        final Color bg;
        if (primary) {
          bg = hovered && canTap
              ? theme.accent.withValues(alpha: 0.85)
              : canTap
              ? theme.accent
              : theme.accent.withValues(alpha: 0.4);
        } else if (destructive) {
          bg = kErrorColor.withValues(alpha: hovered && canTap ? 0.28 : 0.16);
        } else {
          bg = hovered && canTap ? theme.surfaceHover : theme.divider;
        }
        final fg = primary
            ? kOnAccent
            : destructive
            ? kErrorColor
            : theme.popupForeground;
        return Container(
          padding: compact
              ? const EdgeInsets.symmetric(horizontal: 12, vertical: 6)
              // Horizontal room as well, for a button sized by its label (one
              // in a row): stretched under a form, `Center` hides it.
              : const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(ShellRadii.control),
          ),
          child: Center(
            child: loading
                ? const LoadingIndicator(size: 14)
                : _labelled(
                    Text(
                      label,
                      style: TextStyle(
                        fontSize: compact
                            ? ShellFontSizes.secondary
                            : ShellFontSizes.body,
                        fontFamily: theme.fontFamily,
                        color: fg,
                      ),
                    ),
                    fg,
                  ),
          ),
        );
      },
    );
  }
}

/// A small accent-tinted pill marking a list row's state — "Connected" on the
/// network and bluetooth device lists. The label is a parameter because the
/// state a row wants to announce is not always "Connected".
class SettingsBadge extends StatelessWidget {
  const SettingsBadge(this.label, {super.key});

  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = ThemeScope.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: theme.accent.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: theme.accent, width: 1),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: ShellFontSizes.caption,
          fontFamily: theme.fontFamily,
          color: theme.accentText,
        ),
      ),
    );
  }
}

/// A quiet refresh affordance: a rotate-arrows icon beside its [label],
/// transparent at rest with a hover fill. The default label is "Scan"; the error
/// states pass "Retry".
///
/// Not folded into [SettingsIconButton]: this is a labelled pill with a
/// hover-filled background rather than a bare icon, and it carries no spin state
/// — both panes rebuild into a full-body loader while scanning.
class SettingsRescanButton extends StatelessWidget {
  const SettingsRescanButton({
    super.key,
    required this.onTap,
    this.label = 'Scan',
  });

  final VoidCallback onTap;
  final String label;

  @override
  Widget build(BuildContext context) {
    return HoverRegion(
      onTap: onTap,
      builder: (context, hovered) {
        final theme = ThemeScope.of(context);
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: hovered ? theme.surfaceHover : null,
            borderRadius: BorderRadius.circular(ShellRadii.control),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              ShellIcon(
                ShellGlyph.refresh,
                size: ShellFontSizes.caption,
                color: theme.popupForeground.withValues(alpha: 0.7),
              ),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  fontSize: ShellFontSizes.secondary,
                  fontFamily: theme.fontFamily,
                  color: theme.popupForeground.withValues(alpha: 0.7),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// One row of a [SettingsDropdown]: the [value] it stands for, its [label], an
/// optional dim [detail] tag after the label, an optional [preview] at the end
/// of the label's line, and an optional [description] set *under* it.
///
/// The two dim slots are not interchangeable: [detail] is a word or two sharing
/// the label's line at whatever width it asks for, so a sentence put there takes
/// the whole row, ellipsises the label to nothing and is clipped at the card's
/// edge. A [description] wraps, and is what makes the card size itself to the
/// prose rather than to the trigger — see [SettingsDropdown.cardWidth].
class SettingsDropdownItem<T> {
  const SettingsDropdownItem({
    required this.value,
    required this.label,
    this.detail,
    this.description,
    this.preview,
  });

  final T value;
  final String label;
  final String? detail;
  final String? description;

  /// A small picture of the choice, for one that is easier seen than named —
  /// the icon packs' sample glyphs. One line high at most: the row extent is
  /// measured from the label's line and the description, never from this.
  final Widget? preview;
}

/// The card width a described dropdown takes when its caller names none.
///
/// Wider than any settings row's control, which is the point: a row of prose
/// cannot be read in the width of a trigger showing "Slide and fade".
const double _kDescribedCardWidth = 340;

/// How tall a described card may grow before it scrolls. Enough for the seven
/// popup effects; a longer list scrolls as any other does.
const double _kDescribedMaxHeight = 420;

/// A described row's padding above and below its two lines, and the gap
/// between them.
const double _kDescribedRowPadding = 7;
const double _kDescribedRowGap = 3;

/// The space between a row's label and its [SettingsDropdownItem.detail].
const double _kDetailGap = 8;

/// The most of a row a [SettingsDropdownItem.detail] may take once the card
/// has stopped growing at [kDropdownMaxCardWidth]; the label keeps the rest.
const double _kDetailMaxShare = 0.5;

/// The widest row content among [items], in the styles the rows render in:
/// what [AnchoredSearchDropdown.contentWidth] asks for, so a card dropping
/// from a trigger as wide as "Fill" is still wide enough to say "Contain".
///
/// The label, and the gap and the [SettingsDropdownItem.detail] beside it. A
/// [SettingsDropdownItem.preview] is a widget and is not measured; only the
/// described lists carry one, and those take their own width.
///
/// Remembered per list for the styles it was measured in, so a page of key
/// bindings — each a picker over the same seven-hundred-key table — measures
/// the table once, not once per open.
double settingsDropdownContentWidth<T>(
  List<SettingsDropdownItem<T>> items, {
  required TextStyle labelStyle,
  required TextStyle detailStyle,
  required TextScaler textScaler,
}) {
  final key = Object.hash(labelStyle, detailStyle, textScaler, items.length);
  final cached = _contentWidths[items];
  if (cached != null && cached.$1 == key) return cached.$2;

  final painter = TextPainter(
    textDirection: TextDirection.ltr,
    textScaler: textScaler,
    maxLines: 1,
  );
  double measure(String text, TextStyle style) {
    painter
      ..text = TextSpan(text: text, style: style)
      ..layout();
    return painter.width;
  }

  var widest = 0.0;
  for (final item in items) {
    final detail = item.detail;
    final width =
        measure(item.label, labelStyle) +
        (detail == null ? 0 : _kDetailGap + measure(detail, detailStyle));
    if (width > widest) widest = width;
  }
  painter.dispose();
  // Rounded up: a row given its paragraph's fractional width to the last
  // subpixel can still ellipsise its last glyph.
  final answer = widest.ceilToDouble() + 1;
  _contentWidths[items] = (key, answer);
  return answer;
}

final Expando<(int, double)> _contentWidths = Expando('dropdownContentWidth');

/// How many lines of a [SettingsDropdownItem.description] are drawn. Beyond
/// this the sentence ellipsises — a dropdown row is not a paragraph.
const int _kDescriptionMaxLines = 3;

/// The row extent a described dropdown needs, measured rather than guessed.
///
/// The rows are a *fixed* extent — the generic's keyboard reveal is arithmetic
/// over it — so the number has to be the tallest row's, and it moves with the
/// theme: the same sentence is two lines under one font and three under another.
/// Measuring with the very styles the row renders in is the rule `TrackMarquee`
/// and `fitFortuneText` already state.
double describedDropdownRowHeight({
  required Iterable<String> descriptions,
  required double contentWidth,
  required TextStyle labelStyle,
  required TextStyle descriptionStyle,
  required TextScaler textScaler,
}) {
  double measure(String text, TextStyle style, int maxLines) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
      textScaler: textScaler,
      maxLines: maxLines,
      ellipsis: '\u2026',
    )..layout(maxWidth: contentWidth);
    final height = painter.height;
    painter.dispose();
    return height;
  }

  var tallest = 0.0;
  for (final description in descriptions) {
    final height = measure(
      description,
      descriptionStyle,
      _kDescriptionMaxLines,
    );
    if (height > tallest) tallest = height;
  }
  // 'Ag' rather than the labels themselves: the label is one line by
  // construction, so what is wanted is the line height of the style.
  final label = measure('Ag', labelStyle, 1);
  return label + _kDescribedRowGap + tallest + 2 * _kDescribedRowPadding;
}

/// A bordered trigger showing the selected item's label, dropping a list of the
/// items *over* the pane rather than pushing it into the layout, through
/// [AnchoredSearchDropdown]. A [selected] value no item carries shows an em dash.
///
/// It used to expand inline, which pushed everything under it down the moment it
/// opened — on the audio and display pages, the rest of the form. The list floats
/// in the **root** overlay for the reason [SettingsColorField] documents (the
/// content pane is a nested `Navigator` whose `Overlay` would clip it), so every
/// host needs a root `Overlay` above it; `SettingsOverlay` supplies one.
///
/// The filter field appears only past [searchFrom]: a search box over the two
/// outputs a machine has is chrome asking to be typed into, while a monitor's
/// thirty modes genuinely want one.
///
/// [cardWidth] is the opt-out for a list whose rows carry prose — see
/// [SettingsDropdownItem.description].
class SettingsDropdown<T> extends StatelessWidget {
  const SettingsDropdown({
    super.key,
    required this.items,
    required this.selected,
    required this.onSelected,
    this.searchFrom = 8,
    this.cardWidth,
  });

  final List<SettingsDropdownItem<T>> items;
  final T? selected;
  final ValueChanged<T> onSelected;

  /// The item count from which the card carries a filter field.
  final int searchFrom;

  /// Float the card at this width instead of sizing it to the trigger.
  ///
  /// The trigger is only as wide as the value it shows, so a card matched to it
  /// is only as wide as the word "Fade" — right for a list of names and hopeless
  /// for one whose rows explain themselves. A card with its own width therefore
  /// anchors its *right* edge to the trigger's, growing leftwards over the pane:
  /// [AnchoredSearchDropdown.alignRight]'s reasoning from the other direction.
  ///
  /// Defaulted for a list whose items carry a [SettingsDropdownItem.description];
  /// pass one explicitly to ask for a different width.
  final double? cardWidth;

  String get _selectedLabel {
    for (final item in items) {
      if (item.value == selected) return item.label;
    }
    return '—';
  }

  bool get _described => items.any((item) => item.description != null);

  @override
  Widget build(BuildContext context) {
    final theme = ThemeScope.of(context);
    final described = _described;
    final width = cardWidth ?? (described ? _kDescribedCardWidth : null);
    final rowHeight = described && width != null
        ? describedDropdownRowHeight(
            descriptions: [
              for (final item in items)
                if (item.description != null) item.description!,
            ],
            contentWidth: dropdownContentWidth(width),
            // Merged over the ambient default the way `Text` merges it: the card
            // is built under the same `DefaultTextStyle` as this trigger, and a
            // measurement skipping it would be taken in a style with a different
            // line height from the one drawn.
            labelStyle: DefaultTextStyle.of(
              context,
            ).style.merge(_dropdownLabelStyle(theme, selected: false)),
            descriptionStyle: DefaultTextStyle.of(
              context,
            ).style.merge(_dropdownDescriptionStyle(theme)),
            textScaler:
                MediaQuery.maybeTextScalerOf(context) ?? TextScaler.noScaling,
          )
        : 34.0;
    return AnchoredSearchDropdown<SettingsDropdownItem<T>>(
      // The card drops out of the trigger, so it is the trigger's width — a
      // fixed one would read as a different control on a row that stretches.
      // Unless the caller named one, in which case it is anchored to the
      // trigger's right edge; see [cardWidth].
      matchTriggerWidth: width == null,
      // ...and never narrower than its rows. A settings row lays its control
      // out at its content's width, so the trigger is as wide as the
      // *selected* label, and a card matched to it cut every longer option
      // short — "Fill" left "Contain" reading "Conta…".
      contentWidth: width == null
          ? (context) => settingsDropdownContentWidth(
              items,
              labelStyle: DefaultTextStyle.of(
                context,
              ).style.merge(_dropdownLabelStyle(theme, selected: false)),
              detailStyle: DefaultTextStyle.of(
                context,
              ).style.merge(_dropdownDetailStyle(theme)),
              textScaler:
                  MediaQuery.maybeTextScalerOf(context) ?? TextScaler.noScaling,
            )
          : null,
      width: width ?? 240,
      alignRight: width != null,
      showSearch: items.length >= searchFrom,
      rowHeight: rowHeight,
      // Tall enough for the whole list where the list is short, so a card given
      // room to explain itself is not also made to scroll; a longer one still
      // stops at [_kDescribedMaxHeight].
      maxHeight: width == null
          ? 260
          : math.min(
              _kDescribedMaxHeight,
              items.length * rowHeight + kDropdownCardPadding,
            ),
      // Closes the open list when what it is listing moves underneath it: the
      // card is an OverlayEntry and does not rebuild on the host's setState, so
      // its rows would go on marking whichever device *was* the default one, and
      // go on offering devices that have since been unplugged. The inline list
      // this replaced rebuilt with the pane and needed neither.
      closeKey: Object.hash(selected, items.length),
      // Matched against the [SettingsDropdownItem.detail] as well as the
      // label, because the detail is often the *unambiguous* spelling of the
      // row: a monitor's mode is marked "preferred" there, and a key binding's
      // key carries its `bracketleft` beside a label reading "Left bracket
      // ([)". Somebody who knows the exact name types that one.
      filter: (query) {
        final q = query.trim().toLowerCase();
        if (q.isEmpty) return items;
        return items
            .where(
              (item) =>
                  item.label.toLowerCase().contains(q) ||
                  (item.detail?.toLowerCase().contains(q) ?? false),
            )
            .toList(growable: false);
      },
      // Opens highlighted on the current item rather than at the top of a
      // monitor's mode list. -1 (a selection no item carries) starts at the top.
      initialHighlight: (list) =>
          list.indexWhere((item) => item.value == selected),
      onSelected: (item) => onSelected(item.value),
      itemBuilder: (context, item, _) =>
          _DropdownRow<T>(item: item, selected: item.value == selected),
      triggerBuilder: (context, open, toggle) =>
          _DropdownTrigger(label: _selectedLabel, open: open, onTap: toggle),
    );
  }
}

class _DropdownTrigger extends StatelessWidget {
  const _DropdownTrigger({
    required this.label,
    required this.open,
    required this.onTap,
  });

  final String label;
  final bool open;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return HoverRegion(
      onTap: onTap,
      builder: (context, hovered) {
        final theme = ThemeScope.of(context);
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: hovered ? theme.surfaceHover : theme.controlSurface,
            borderRadius: BorderRadius.circular(ShellRadii.control),
            border: Border.all(
              color: open || hovered ? theme.accent : theme.divider,
            ),
          ),
          // The trigger stretches to whatever width it is given and shrinks to
          // its label when given none. Both halves are needed: a dropdown is
          // nearly always handed a bounded width and has to fill it, or the card
          // `matchTriggerWidth` sizes reads as a different control from the row.
          // But a `SettingsRow` lays its `control` out as an *inflexible* child
          // of a `Row`, which per `RenderFlex` means unbounded width — and an
          // `Expanded` under an unbounded main axis throws from inside
          // `performLayout`, which `RenderObject.layout` reports rather than
          // rethrows. The subtree is then left un-laid-out but still mounted, so
          // what the user sees is the cascade behind it: a semantics compile
          // asserting on a child still needing layout, and a "Cannot hit test a
          // render box with no size" per pointer event thereafter.
          child: LayoutBuilder(
            builder: (context, constraints) {
              final bounded = constraints.hasBoundedWidth;
              final text = Text(
                label,
                style: TextStyle(
                  fontSize: ShellFontSizes.body,
                  fontFamily: theme.fontFamily,
                  color: theme.popupForeground,
                ),
                overflow: TextOverflow.ellipsis,
              );
              return Row(
                mainAxisSize: bounded ? MainAxisSize.max : MainAxisSize.min,
                children: [
                  // Tight under a bounded width, so the label absorbs the slack
                  // and the chevron is pinned to the far edge; loose under an
                  // unbounded one, where there is no slack and `Flexible` is the
                  // fit `RenderFlex` allows.
                  if (bounded) Expanded(child: text) else Flexible(child: text),
                  const SizedBox(width: 8),
                  ShellIcon(
                    open ? ShellGlyph.chevronUp : ShellGlyph.chevronDown,
                    size: 10,
                    color: theme.popupForeground.withValues(alpha: 0.5),
                  ),
                ],
              );
            },
          ),
        );
      },
    );
  }
}

/// The label's style, and the description's. Shared with
/// [describedDropdownRowHeight], which lays the text out in the very styles the
/// row renders in or it is measuring a different paragraph.
TextStyle _dropdownLabelStyle(ThemeConfig theme, {required bool selected}) =>
    TextStyle(
      fontSize: ShellFontSizes.body,
      fontFamily: theme.fontFamily,
      color: selected ? theme.accentText : theme.popupForeground,
    );

TextStyle _dropdownDetailStyle(ThemeConfig theme) => TextStyle(
  fontSize: ShellFontSizes.caption,
  fontFamily: theme.fontFamily,
  color: theme.popupForeground.withValues(alpha: 0.4),
);

TextStyle _dropdownDescriptionStyle(ThemeConfig theme) => TextStyle(
  fontSize: ShellFontSizes.caption,
  fontFamily: theme.fontFamily,
  color: theme.popupForeground.withValues(alpha: 0.55),
  height: 1.35,
);

/// One row's *content*; the hover fill, the highlight fill and the tap target
/// are the dropdown's own chrome.
class _DropdownRow<T> extends StatelessWidget {
  const _DropdownRow({required this.item, required this.selected});

  final SettingsDropdownItem<T> item;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final theme = ThemeScope.of(context);
    final detail = item.detail;
    final description = item.description;
    final preview = item.preview;
    final label = LayoutBuilder(
      builder: (context, constraints) => Row(
        children: [
          Expanded(
            child: Text(
              item.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: _dropdownLabelStyle(theme, selected: selected),
            ),
          ),
          if (detail != null) ...[
            const SizedBox(width: _kDetailGap),
            // Capped, and ellipsised past the cap: an inflexible detail wider
            // than the card's room — a long xkb name in a card that stopped
            // growing at its maximum — overflowed the row instead.
            ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: constraints.hasBoundedWidth
                    ? constraints.maxWidth * _kDetailMaxShare
                    : double.infinity,
              ),
              child: Text(
                detail,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: _dropdownDetailStyle(theme),
              ),
            ),
          ],
          if (preview != null) ...[const SizedBox(width: 8), preview],
        ],
      ),
    );
    if (description == null) return label;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        label,
        const SizedBox(height: _kDescribedRowGap),
        Text(
          description,
          // The same cap the row extent was measured against: a sentence longer
          // than the card was sized for ellipsises rather than overflowing a
          // fixed-extent row.
          maxLines: _kDescriptionMaxLines,
          overflow: TextOverflow.ellipsis,
          style: _dropdownDescriptionStyle(theme),
        ),
      ],
    );
  }
}

/// Bordered single-line text input backed by [EditableText] (the codebase does
/// not use Material). Seeds its controller once from [initial]; later parent
/// rebuilds do not clobber in-progress edits.
///
/// [leading] and [trailing] are what make this a *search* field as well as a
/// value field — a magnifier before the text, a clear x after it — which is what
/// the file picker's in-folder filter is built from.
///
/// [controller] and [focusNode] are for the caller that has to *drive* the field
/// from outside (the file picker's Ctrl+F focuses and selects; Escape clears). A
/// field handed neither owns its own pair and disposes them; one handed either
/// never disposes what it did not create. Swapping them across a rebuild is not
/// supported, so both are resolved once.
class SettingsTextField extends StatefulWidget {
  const SettingsTextField({
    super.key,
    this.initial = '',
    required this.onChanged,
    this.width,
    this.inputFormatters,
    this.hint,
    this.onSubmitted,
    this.controller,
    this.focusNode,
    this.autofocus = false,
    this.leading,
    this.trailing,
    this.maxLines = 1,
    this.minLines,
    this.obscureText = false,
    this.fontSize = ShellFontSizes.body,
    this.verticalPadding = 8,
    this.selectAllOnFocus = true,
  });

  /// The text the field starts with. Ignored when [controller] is supplied —
  /// a controller carries its own.
  final String initial;

  final ValueChanged<String> onChanged;
  final double? width;
  final List<TextInputFormatter>? inputFormatters;

  /// Placeholder shown while the field is empty.
  ///
  /// [EditableText] has no hint of its own, so it is painted behind the text and
  /// driven by the controller — which is why it costs a
  /// [ValueListenableBuilder] rather than a `setState` per keystroke.
  final String? hint;

  /// Enter, for a field whose value is committed rather than merely edited — the
  /// timers composer, where typing a duration and pressing return is the whole
  /// interaction.
  final ValueChanged<String>? onSubmitted;

  /// A controller the caller owns, for a field it also has to clear or select
  /// from outside. Null means the field mints and disposes its own.
  final TextEditingController? controller;

  /// A focus node the caller owns, for a field something else focuses — a
  /// keyboard shortcut, say. Null means the field mints and disposes its own.
  final FocusNode? focusNode;

  final bool autofocus;

  /// Drawn inside the border, before the text.
  final Widget? leading;

  /// Drawn inside the border, after the text.
  final Widget? trailing;

  /// How tall the field may grow, in lines; null grows without limit. Anything
  /// but 1 is a multi-line field, where Enter is a newline rather than
  /// [onSubmitted] — the todo editor's body.
  final int? maxLines;

  /// How tall a multi-line field is before anything is typed into it.
  final int? minLines;

  /// Draws the text as dots — a password. Single-line only.
  final bool obscureText;

  final double fontSize;
  final double verticalPadding;

  /// Whether taking the keyboard selects a one-line field's text. False
  /// leaves the caret where it was.
  final bool selectAllOnFocus;

  @override
  _SettingsTextFieldState createState() => _SettingsTextFieldState();
}

class _SettingsTextFieldState extends State<SettingsTextField>
    with AutomaticKeepAliveClientMixin {
  late final TextEditingController _controller =
      widget.controller ?? TextEditingController(text: widget.initial);
  late final bool _ownsController = widget.controller == null;
  late final FocusNode _focusNode = widget.focusNode ?? FocusNode();
  late final bool _ownsFocusNode = widget.focusNode == null;
  final GlobalKey<EditableTextState> _editableKey = GlobalKey();
  bool _focused = false;

  @override
  void initState() {
    super.initState();
    _focusNode.addListener(_onFocusChanged);
  }

  // Named rather than a closure so a *borrowed* focus node can be let go of
  // again: a listener left on a node the caller outlives is a setState on a dead
  // element.
  void _onFocusChanged() {
    if (!mounted) return;
    final focused = _focusNode.hasFocus;
    if (!focused) _collapseSelection();
    setState(() => _focused = focused);
  }

  /// Drops the selection a field is left holding.
  ///
  /// A desktop single-line [EditableText] selects all of itself when focus
  /// arrives and does nothing to the selection when it leaves, while
  /// [EditableText.selectionColor] is painted focused or not — so tabbing
  /// through a page left every field it passed fully highlighted. Collapsed to
  /// the extent, so coming back by click or arrow key starts where the user was.
  void _collapseSelection() {
    final selection = _controller.selection;
    if (!selection.isValid || selection.isCollapsed) return;
    _controller.selection = TextSelection.collapsed(
      offset: selection.extentOffset,
    );
  }

  @override
  void dispose() {
    _focusNode.removeListener(_onFocusChanged);
    if (_ownsController) _controller.dispose();
    if (_ownsFocusNode) _focusNode.dispose();
    super.dispose();
  }

  /// Kept alive only while focused.
  ///
  /// The settings categories scroll in a lazy `SliverList`, which unmounts a
  /// child far enough past the viewport edge — and this field's
  /// [TextEditingController] reads [SettingsTextField.initial] once, so a
  /// remount would drop the caret and the selection out from under somebody
  /// mid-word. Only while *focused*, because an unfocused field has nothing to
  /// lose that its `initial` does not restore, and a page that kept every field
  /// it had ever shown would be the eager list this replaced.
  ///
  /// The mixin is inert without an `AutomaticKeepAlive` ancestor (which
  /// `SliverList` supplies by default), so a field pumped standalone in a test
  /// behaves exactly as it did.
  @override
  bool get wantKeepAlive => _focused;

  @override
  Widget build(BuildContext context) {
    // Required by AutomaticKeepAliveClientMixin. Omitting it throws in debug.
    super.build(context);
    final theme = ThemeScope.of(context);
    final leading = widget.leading;
    final trailing = widget.trailing;

    // Selectable with the mouse: a bare EditableText only places the caret.
    final field = EditableTextMouseSelection(
      editableKey: _editableKey,
      child: Stack(
        children: [
          if (widget.hint != null)
            // Behind the text rather than swapped for it: an IgnorePointer keeps
            // the tap that should focus the field off the placeholder, and painting
            // both means the field never changes height as the first character
            // arrives.
            Positioned.fill(
              child: IgnorePointer(
                child: ValueListenableBuilder<TextEditingValue>(
                  valueListenable: _controller,
                  builder: (context, value, _) => value.text.isNotEmpty
                      ? const SizedBox.shrink()
                      : Align(
                          alignment: widget.maxLines == 1
                              ? Alignment.centerLeft
                              : Alignment.topLeft,
                          child: Text(
                            widget.hint!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: widget.fontSize,
                              color: theme.popupForeground.withValues(
                                alpha: 0.35,
                              ),
                              fontFamily: theme.fontFamily,
                            ),
                          ),
                        ),
                ),
              ),
            ),
          EditableText(
            key: _editableKey,
            controller: _controller,
            focusNode: _focusNode,
            autofocus: widget.autofocus,
            // Null is the platform's own answer.
            selectAllOnFocus: widget.selectAllOnFocus ? null : false,
            // Pointer handling is the EditableTextMouseSelection's above.
            rendererIgnoresPointer: true,
            style: TextStyle(
              fontSize: widget.fontSize,
              color: theme.popupForeground,
              fontFamily: theme.fontFamily,
            ),
            cursorColor: theme.accentText,
            backgroundCursorColor: theme.divider,
            selectionColor: theme.accent.withValues(alpha: 0.4),
            inputFormatters: widget.inputFormatters,
            maxLines: widget.obscureText ? 1 : widget.maxLines,
            minLines: widget.minLines,
            obscureText: widget.obscureText,
            keyboardType: widget.maxLines == 1
                ? TextInputType.text
                : TextInputType.multiline,
            textInputAction: widget.maxLines == 1
                ? null
                : TextInputAction.newline,
            onChanged: (v) => widget.onChanged(v),
            onSubmitted: widget.onSubmitted,
          ),
        ],
      ),
    );

    return Container(
      width: widget.width,
      padding: EdgeInsets.symmetric(
        horizontal: 10,
        vertical: widget.verticalPadding,
      ),
      decoration: BoxDecoration(
        color: theme.popupBackground,
        borderRadius: BorderRadius.circular(ShellRadii.control),
        border: Border.all(
          color: _focused ? theme.accent : theme.divider,
          width: 1,
        ),
      ),
      child: leading == null && trailing == null
          ? field
          : Row(
              children: [
                if (leading != null) ...[leading, const SizedBox(width: 9)],
                Expanded(child: field),
                if (trailing != null) ...[const SizedBox(width: 6), trailing],
              ],
            ),
    );
  }
}

/// A [SettingsTextField] whose value is *committed*, not streamed: nothing is
/// reported while the user types, only when they press Enter, tab away, click
/// outside the field, or the field is unmounted mid-edit.
///
/// The settings pages write through to live state — the shell re-reads its own
/// config as it changes — so a field that reported every keystroke applied
/// every half-typed value on the way to the one meant: typing `24` into a panel
/// height laid the bar out at `2` first, and backspacing through a terminal
/// name wrote each shorter prefix. This is the one place that holds an edit
/// back; a page never wires Enter and blur itself.
///
/// A commit is reported only when the text differs from the last one reported
/// (or from [initial]), so Enter followed by the blur it causes is one call.
/// [accepts] rejects a commit outright — the text reverts to [initial] rather
/// than leaving something on screen the setting does not hold.
///
/// While unfocused the field follows [initial], so a value changed from
/// elsewhere (a reset, a theme switch, a store clamping what was committed)
/// shows up without the caller having to re-key the field. While focused it is
/// the user's, and nothing from outside overwrites it.
class SettingsCommitField extends StatefulWidget {
  const SettingsCommitField({
    super.key,
    required this.initial,
    required this.onCommitted,
    this.accepts,
    this.width,
    this.inputFormatters,
    this.hint,
  });

  /// The value the setting currently holds, as text.
  final String initial;

  /// The text the user settled on.
  final ValueChanged<String> onCommitted;

  /// Whether [onCommitted] may be given this text. Null accepts anything.
  final bool Function(String text)? accepts;

  final double? width;
  final List<TextInputFormatter>? inputFormatters;
  final String? hint;

  @override
  State<SettingsCommitField> createState() => _SettingsCommitFieldState();
}

class _SettingsCommitFieldState extends State<SettingsCommitField> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initial,
  );
  final FocusNode _focusNode = FocusNode();

  /// What the setting was last known to hold: [SettingsCommitField.initial],
  /// or the text last reported, whichever is newer.
  late String _committed = widget.initial;

  @override
  void initState() {
    super.initState();
    _focusNode.addListener(_onFocusChanged);
  }

  @override
  void didUpdateWidget(SettingsCommitField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initial == oldWidget.initial) return;
    _committed = widget.initial;
    if (!_focusNode.hasFocus && _controller.text != widget.initial) {
      _controller.text = widget.initial;
    }
  }

  void _onFocusChanged() {
    if (_focusNode.hasFocus) {
      _watchPointers();
    } else {
      _unwatchPointers();
      _commit();
    }
  }

  bool _watching = false;

  /// A click anywhere but the field ends the edit.
  ///
  /// [EditableText.onTapOutside] cannot do it: it needs a `TapRegionSurface`,
  /// which only a `WidgetsApp` provides and no shell window has — and even with
  /// one, a desktop field keeps focus through a click elsewhere, which would
  /// leave the edit uncommitted until some other field took focus. A global
  /// route sees every pointer down in the process, hit or not, and is held only
  /// while focused.
  void _watchPointers() {
    if (_watching) return;
    _watching = true;
    GestureBinding.instance.pointerRouter.addGlobalRoute(_onPointer);
  }

  void _unwatchPointers() {
    if (!_watching) return;
    _watching = false;
    GestureBinding.instance.pointerRouter.removeGlobalRoute(_onPointer);
  }

  void _onPointer(PointerEvent event) {
    if (event is! PointerDownEvent || !mounted) return;
    final box = context.findRenderObject();
    // Another FlutterView — a popup, another monitor's panel — is outside by
    // definition; its coordinates mean nothing in this one.
    if (box is RenderBox &&
        box.attached &&
        event.viewId == View.maybeOf(context)?.viewId &&
        (Offset.zero & box.size).contains(box.globalToLocal(event.position))) {
      return;
    }
    _focusNode.unfocus();
  }

  void _commit() {
    final text = _controller.text;
    if (text == _committed) return;
    final accepts = widget.accepts;
    if (accepts != null && !accepts(text)) {
      _controller.text = _committed = widget.initial;
      return;
    }
    _committed = text;
    widget.onCommitted(text);
  }

  @override
  void dispose() {
    _unwatchPointers();
    _focusNode.removeListener(_onFocusChanged);
    // An edit still in the field when it goes away — the overlay closed, the
    // row scrolled out with focus elsewhere — is still what the user typed.
    // Reported a microtask later, because the callback writes to a store whose
    // listeners rebuild, and the tree is locked while this runs.
    final text = _controller.text;
    final accepts = widget.accepts;
    final onCommitted = widget.onCommitted;
    if (text != _committed && (accepts == null || accepts(text))) {
      scheduleMicrotask(() => onCommitted(text));
    }
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SettingsTextField(
      controller: _controller,
      focusNode: _focusNode,
      width: widget.width,
      inputFormatters: widget.inputFormatters,
      hint: widget.hint,
      onChanged: _ignore,
      onSubmitted: (_) => _commit(),
    );
  }

  static void _ignore(String _) {}
}

class SettingsNumberField extends StatelessWidget {
  const SettingsNumberField({
    super.key,
    required this.value,
    required this.onChanged,
    required this.isInt,
    this.allowNegative = false,
    this.width = 90,
  });

  final num value;
  final bool isInt;

  /// The field's width. Wide enough for any setting by default; a row of
  /// several, like [SettingsSidesField]'s, narrows them.
  final double width;

  /// Whether a minus sign may be typed.
  ///
  /// Off by default because most settings here are a length or a count that
  /// cannot be negative, and the filter is the only thing stopping one. The
  /// shadow offsets and spread are the exception: CSS casts a shadow up and to
  /// the left with negative values, and shrinks one before blurring. A lone
  /// `-` parses to null, which [SettingsCommitField.accepts] turns back into
  /// the value the setting holds.
  final bool allowNegative;

  /// The number the user committed — see [SettingsCommitField]; never a
  /// half-typed one.
  final ValueChanged<num> onChanged;

  /// The four filters, compiled once.
  ///
  /// A `RegExp` compiles its pattern on construction and a
  /// [FilteringTextInputFormatter] is immutable, so building either in `build`
  /// is work charged per rebuild for a value that has four possible answers.
  /// The Modules pane alone carries twenty of these fields.
  static final List<TextInputFormatter> _intOnly = [
    FilteringTextInputFormatter.allow(RegExp(r'[0-9]')),
  ];
  static final List<TextInputFormatter> _intSigned = [
    FilteringTextInputFormatter.allow(RegExp(r'[-0-9]')),
  ];
  static final List<TextInputFormatter> _decimalOnly = [
    FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
  ];
  static final List<TextInputFormatter> _decimalSigned = [
    FilteringTextInputFormatter.allow(RegExp(r'[-0-9.]')),
  ];

  num? _parse(String text) =>
      isInt ? int.tryParse(text.trim()) : double.tryParse(text.trim());

  @override
  Widget build(BuildContext context) {
    return SettingsCommitField(
      width: width,
      initial: isInt ? '${value.toInt()}' : _trimDouble(value.toDouble()),
      inputFormatters: isInt
          ? (allowNegative ? _intSigned : _intOnly)
          : (allowNegative ? _decimalSigned : _decimalOnly),
      accepts: (text) => _parse(text) != null,
      onCommitted: (text) => onChanged(_parse(text)!),
    );
  }

  static String _trimDouble(double v) {
    if (v == v.roundToDouble()) return v.toStringAsFixed(1);
    return '$v';
  }
}

/// One whole number per side of something — the bars' margin off each of their
/// sides — as four small [SettingsNumberField]s, each under the name of its
/// side.
///
/// Each side commits on its own, by the [SettingsCommitField] rule, so typing a
/// margin into one side never applies a half-typed value to another; [onChanged]
/// is handed the side that moved (`top`, `right`, `bottom` or `left`) and its
/// new value, clamped into [min]..[max].
///
/// [fieldKey] seeds each field's key, so a caller whose fields have to be
/// rebuilt from scratch — a theme switch — passes a key that moves with it.
class SettingsSidesField extends StatelessWidget {
  const SettingsSidesField({
    super.key,
    required this.top,
    required this.right,
    required this.bottom,
    required this.left,
    required this.onChanged,
    this.min = 0,
    this.max = 256,
    this.fieldKey = '',
  });

  final int top;
  final int right;
  final int bottom;
  final int left;
  final void Function(String side, int value) onChanged;
  final int min;
  final int max;
  final String fieldKey;

  @override
  Widget build(BuildContext context) => _SettingsFourNumbers(
    fieldKey: fieldKey,
    isInt: true,
    entries: [
      ('top', 'Top', top),
      ('right', 'Right', right),
      ('bottom', 'Bottom', bottom),
      ('left', 'Left', left),
    ],
    onChanged: (side, v) => onChanged(side, v.toInt().clamp(min, max)),
  );
}

/// One number per corner of something — the bars' rounding at each corner — as
/// four small [SettingsNumberField]s, each under the name of its corner, in
/// the order [SettingsSidesField] lists the sides: clockwise from the top-left.
///
/// [onChanged] is handed the corner that moved, spelled as a theme file spells
/// it (`top_left`, `top_right`, `bottom_right` or `bottom_left`), and its new
/// value clamped into [min]..[max]; each corner commits on its own, as each side
/// does there.
class SettingsCornersField extends StatelessWidget {
  const SettingsCornersField({
    super.key,
    required this.topLeft,
    required this.topRight,
    required this.bottomRight,
    required this.bottomLeft,
    required this.onChanged,
    this.min = 0,
    this.max = 64,
    this.fieldKey = '',
  });

  final double topLeft;
  final double topRight;
  final double bottomRight;
  final double bottomLeft;
  final void Function(String corner, double value) onChanged;
  final double min;
  final double max;
  final String fieldKey;

  @override
  Widget build(BuildContext context) => _SettingsFourNumbers(
    fieldKey: fieldKey,
    isInt: false,
    entries: [
      ('top_left', 'Top left', topLeft),
      ('top_right', 'Top right', topRight),
      ('bottom_right', 'Bottom right', bottomRight),
      ('bottom_left', 'Bottom left', bottomLeft),
    ],
    onChanged: (corner, v) => onChanged(corner, v.toDouble().clamp(min, max)),
  );
}

/// [SettingsSidesField] and [SettingsCornersField]'s one layout: four small
/// number fields, each keyed `<fieldKey>-<slug>` under a caption.
class _SettingsFourNumbers extends StatelessWidget {
  const _SettingsFourNumbers({
    required this.fieldKey,
    required this.isInt,
    required this.entries,
    required this.onChanged,
  });

  final String fieldKey;
  final bool isInt;

  /// Each field's slug, caption and value, in the order they are laid out.
  final List<(String, String, num)> entries;
  final void Function(String slug, num value) onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = ThemeScope.of(context);
    final caption = TextStyle(
      fontSize: ShellFontSizes.caption,
      fontFamily: theme.fontFamily,
      color: theme.popupForeground.withValues(alpha: 0.6),
    );
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final (slug, label, value) in entries)
          Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: caption),
              const SizedBox(height: 4),
              SettingsNumberField(
                key: ValueKey('$fieldKey-$slug'),
                width: 64,
                value: value,
                isInt: isInt,
                onChanged: (v) => onChanged(slug, v),
              ),
            ],
          ),
      ],
    );
  }
}

/// Parses a `#RRGGBB` / `#AARRGGBB` hex string (`#` optional) into a color.
Color? parseHexColor(String hex) {
  final s = hex.startsWith('#') ? hex.substring(1) : hex;
  if (s.length != 6 && s.length != 8) return null;
  final value = int.tryParse(s.length == 6 ? 'FF$s' : s, radix: 16);
  return value != null ? Color(value) : null;
}

/// What a hex colour field accepts as it is typed: the hex digits and one
/// `#`, capped at the longest form [parseHexColor] reads.
///
/// One list for both fields that take a hex — the row's and the picker's —
/// because a character the row swallows and the picker does not is the two
/// controls disagreeing about what a colour is spelled with.
///
/// The cap is `#AARRGGBB`, so a field that is already full says so by refusing
/// the keystroke rather than by silently holding a value that cannot parse.
/// Everything shorter still can't parse, which is the state every hex passes
/// through on its way to being typed; see [ColorFieldState._onTyped].
final List<TextInputFormatter> hexColorInputFormatters = [
  FilteringTextInputFormatter.allow(RegExp(r'[#0-9a-fA-F]')),
  LengthLimitingTextInputFormatter(9),
];

/// A glyph with a box around it, and the box is the target.
///
/// The [box] is what accepts the click, not the glyph: a `ShellIcon` is a bare
/// `RichText`, so an icon left to size itself is a target the width of one
/// character. This used to spell its own `MouseRegion` around a
/// `GestureDetector` around a `Container` that painted nothing, which hovered
/// over 26 square and fired over about 11 — see `HoverRegion`, which owns both
/// halves now.
///
/// [color]/[hoverColor] default to the settings pages' dim/accent pair; the
/// clones this replaced (the audio mute toggles, the file picker's hidden-files
/// eye, the notification panel's dismiss x) each carried their own.
class SettingsIconButton extends StatelessWidget {
  const SettingsIconButton({
    super.key,
    required this.icon,
    required this.onTap,
    this.size = 12,
    this.box = ShellSizes.iconButton,
    this.color,
    this.hoverColor,
    this.enabled = true,
    this.tooltip,
  });

  final ShellGlyph icon;
  final VoidCallback onTap;
  final double size;

  /// What the button does, shown on hover — see [SettingsTooltip]. An icon
  /// alone rarely says.
  final String? tooltip;

  /// The tap target. [ShellSizes.iconButtonDense] for a row whose height
  /// cannot spare the full box.
  final double box;

  final Color? color;
  final Color? hoverColor;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final theme = ThemeScope.of(context);
    return SettingsTooltip(
      message: tooltip,
      child: HoverRegion(
        enabled: enabled,
        onTap: onTap,
        builder: (context, hovered) => SizedBox.square(
          dimension: box,
          child: Center(
            child: ShellIcon(
              icon,
              size: size,
              color: hovered
                  ? (hoverColor ?? theme.accentText)
                  : (color ?? theme.popupForeground.withValues(alpha: 0.6)),
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Copyable text
// ---------------------------------------------------------------------------

/// How wide a [SettingsCopyableText] grows before its text wraps: what is left
/// of a page's column beside the label column, so a long value wraps inside its
/// row rather than overflowing it.
const double kSettingsCopyableTextMaxWidth = 400;

/// How long a [SettingsCopyableText] shows its tick after a copy.
const Duration kSettingsCopiedFlash = Duration(milliseconds: 1500);

/// A read-only value that is copied by clicking it: the text, and a copy icon
/// beside it that turns to a tick once the copy has landed.
///
/// A copy that did not land turns the icon to a warning and says why in the
/// tooltip — a missing helper names the *package* — and keeps saying so until
/// the next try, since an empty clipboard tells the user nothing. The whole
/// value is the target, not only the icon: the text is what the user means to
/// copy, so it is what they reach for.
class SettingsCopyableText extends StatefulWidget {
  const SettingsCopyableText(
    this.text, {
    super.key,
    this.copy = copyTextToClipboard,
    this.maxWidth = kSettingsCopyableTextMaxWidth,
  });

  final String text;

  /// How the text is copied; a test records instead of forking `wl-copy`.
  final Future<ClipboardResult> Function(String text) copy;

  final double maxWidth;

  @override
  State<SettingsCopyableText> createState() => _SettingsCopyableTextState();
}

class _SettingsCopyableTextState extends State<SettingsCopyableText> {
  /// What the last copy did. Null before the first, and again once a
  /// successful one's tick has had its moment.
  ClipboardResult? _result;

  /// Puts the copy icon back after a tick. One-shot, and only while a tick is
  /// showing: nothing here runs at rest.
  Timer? _settle;

  @override
  void didUpdateWidget(SettingsCopyableText oldWidget) {
    super.didUpdateWidget(oldWidget);
    // What was copied is no longer what is shown.
    if (oldWidget.text != widget.text) {
      _settle?.cancel();
      _result = null;
    }
  }

  @override
  void dispose() {
    _settle?.cancel();
    super.dispose();
  }

  Future<void> _copy() async {
    final text = widget.text;
    final result = await widget.copy(text);
    if (!mounted || text != widget.text) return;
    _settle?.cancel();
    _settle = result == ClipboardResult.copied
        ? Timer(kSettingsCopiedFlash, () {
            if (mounted) setState(() => _result = null);
          })
        : null;
    setState(() => _result = result);
  }

  @override
  Widget build(BuildContext context) {
    final theme = ThemeScope.of(context);
    final result = _result;
    final (glyph, tooltip) = switch (result) {
      null => (ShellGlyph.copy, 'Copy'),
      ClipboardResult.copied => (ShellGlyph.check, 'Copied'),
      ClipboardResult.unavailable => (
        ShellGlyph.warning,
        'Install $kClipboardPackage to copy it',
      ),
      ClipboardResult.failed => (
        ShellGlyph.warning,
        '$kClipboardCommand could not copy it',
      ),
    };
    final failed = result != null && result != ClipboardResult.copied;
    return SettingsTooltip(
      message: tooltip,
      child: HoverRegion(
        onTap: _copy,
        builder: (context, hovered) => ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: widget.maxWidth,
            minHeight: ShellSizes.minTapTarget,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Text(
                  widget.text,
                  style: TextStyle(
                    fontSize: ShellFontSizes.body,
                    fontFamily: theme.fontFamily,
                    color: hovered
                        ? theme.accentText
                        : theme.popupForeground.withValues(alpha: 0.9),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              ShellIcon(
                glyph,
                size: 12,
                color: failed
                    ? kErrorColor
                    : hovered || result == ClipboardResult.copied
                    ? theme.accentText
                    : theme.popupForeground.withValues(alpha: 0.35),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Font picker
// ---------------------------------------------------------------------------

/// The height of one row in the font list. Fixed, so the popup can scroll
/// straight to the selected family by arithmetic instead of measuring.
const double _kFontRowHeight = 30;

/// A dropdown of installed font families, each row drawn in its own face.
///
/// [fonts] is supplied by the caller (see `theme/font_catalog.dart`) rather than
/// read here, so widget tests pass a list of three and never fork `fc-list`.
///
/// A thin wrapper over [AnchoredSearchDropdown], which owns the root-overlay
/// float, the filter field, and the keyboard navigation; only the trigger,
/// the ranking, and the rendered-in-its-own-face row live here.
class SettingsFontField extends StatelessWidget {
  const SettingsFontField({
    super.key,
    required this.value,
    required this.fonts,
    required this.onChanged,
    this.locked = false,
    this.onLockedTap,
    this.width = 180,
  });

  final String value;
  final List<String> fonts;
  final ValueChanged<String> onChanged;

  /// Dims the control and routes taps to [onLockedTap] instead of opening the
  /// list. The theme editor uses this for the shipped, read-only themes.
  final bool locked;
  final VoidCallback? onLockedTap;

  final double width;

  @override
  Widget build(BuildContext context) {
    return AnchoredSearchDropdown<String>(
      // Switching themes replaces the value under an open list; leaving it up
      // would let the next click write the old theme's pick into the new one.
      closeKey: value,
      rowHeight: _kFontRowHeight,
      emptyText: 'No matching font',
      filter: (query) {
        final q = query.trim().toLowerCase();
        return q.isEmpty
            ? fonts
            : fonts
                  .where((f) => f.toLowerCase().contains(q))
                  .toList(growable: false);
      },
      // Open highlighted-and-scrolled to the current family rather than at
      // the top of a few hundred rows.
      initialHighlight: (items) => items.indexOf(value),
      onSelected: onChanged,
      itemBuilder: (context, family, highlighted) =>
          _FontFamilyLabel(family: family, highlighted: highlighted),
      triggerBuilder: (context, open, toggle) {
        final theme = ThemeScope.of(context);
        return Opacity(
          opacity: locked ? 0.45 : 1.0,
          child: HoverRegion(
            onTap: locked ? (onLockedTap ?? () {}) : toggle,
            builder: (context, hovered) => Container(
              width: width,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: hovered ? theme.surfaceHover : theme.controlSurface,
                borderRadius: BorderRadius.circular(ShellRadii.control),
                border: Border.all(color: open ? theme.accent : theme.divider),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      value,
                      // Drawn in the family it names, so the trigger previews
                      // the choice as well as reporting it.
                      style: TextStyle(
                        fontSize: ShellFontSizes.body,
                        fontFamily: value,
                        color: theme.popupForeground,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  ShellIcon(
                    open ? ShellGlyph.chevronUp : ShellGlyph.chevronDown,
                    size: 10,
                    color: theme.popupForeground.withValues(alpha: 0.5),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// One row of the font list: the family's name, drawn in that family once
/// [FontFaceWarmer] has laid it out, and in the theme's font until then.
///
/// The wait is a frame or two for a face nobody has scrolled past yet, and
/// none for one already seen — which is what keeps a flick through a few
/// hundred families from loading every one it passes inside a single frame.
class _FontFamilyLabel extends StatefulWidget {
  const _FontFamilyLabel({required this.family, required this.highlighted});

  final String family;
  final bool highlighted;

  @override
  State<_FontFamilyLabel> createState() => _FontFamilyLabelState();
}

class _FontFamilyLabelState extends State<_FontFamilyLabel> {
  static final _warmer = FontFaceWarmer.instance;

  late bool _warm = _warmer.isWarm(widget.family);

  /// The family a request is out for, so it can be withdrawn.
  String? _requested;

  /// The style the row is laid out in once warm. The ambient default merged in
  /// here, not left to [Text], so the warm-up lays out exactly the paragraph
  /// the row will.
  TextStyle _faceStyle(BuildContext context) => DefaultTextStyle.of(
    context,
  ).style.merge(TextStyle(fontSize: 13, fontFamily: widget.family));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _ask();
  }

  @override
  void didUpdateWidget(_FontFamilyLabel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.family == oldWidget.family) return;
    _withdraw();
    _warm = _warmer.isWarm(widget.family);
    _ask();
  }

  @override
  void dispose() {
    _withdraw();
    super.dispose();
  }

  void _ask() {
    if (_warm || _requested == widget.family) return;
    _withdraw();
    _requested = widget.family;
    _warmer.request(
      widget.family,
      _faceStyle(context),
      // What [Text] itself reads, so the warm-up is laid out at its scale.
      MediaQuery.maybeTextScalerOf(context) ?? TextScaler.noScaling,
      _onWarm,
    );
  }

  void _withdraw() {
    final family = _requested;
    if (family == null) return;
    _warmer.cancel(family, _onWarm);
    _requested = null;
  }

  void _onWarm() {
    _requested = null;
    if (mounted) setState(() => _warm = true);
  }

  @override
  Widget build(BuildContext context) {
    final theme = ThemeScope.of(context);
    final color = widget.highlighted ? theme.accentText : theme.popupForeground;
    return Text(
      widget.family,
      // The point of the row: what the family actually looks like.
      style: _warm
          ? _faceStyle(context).copyWith(color: color)
          : TextStyle(fontSize: 13, color: color),
      overflow: TextOverflow.ellipsis,
    );
  }
}

// ---------------------------------------------------------------------------
// Colour picker
// ---------------------------------------------------------------------------
//
// Moved here from `shell.dart` when the theme editor stopped being the only
// consumer — same reasoning as the controls above.

/// Formats a color back to the config's hex form: `#RRGGBB` when fully opaque,
/// otherwise `#AARRGGBB`.
String formatHexColor(Color c) {
  final argb = c.toARGB32();
  final rgb = (argb & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase();
  final a = (argb >> 24) & 0xFF;
  if (a == 0xFF) return '#$rgb';
  return '#${a.toRadixString(16).padLeft(2, '0').toUpperCase()}$rgb';
}

/// A color swatch + hex text field. The hex is typed straight into the row;
/// clicking the swatch opens a visual color picker ([SettingsColorPicker]).
///
/// The picker is a popup window of its own ([WindowPopup]) — an xdg_popup the
/// compositor hangs off the swatch — so it is never cut off by the settings
/// window's edge, and a swatch near the bottom of the window opens it above
/// rather than half out of sight. Only a field drawn in a window the windowing
/// API made can have one; anywhere else (a widget test, a host started with
/// `runApp`) the picker floats in the root [Overlay] as it used to.
///
/// The two are peers rather than a control and its escape hatch. Somebody who
/// knows the value wants — `#1E1E2E` out of a palette they are matching, a
/// colour pasted from somewhere else — has a hex, and making them open a
/// popup, find its one text box and type it in there is three clicks charged
/// for a value they arrived holding. The picker is what answers the other
/// question, "which colour", and the field the swatch sits beside was already
/// showing the answer to this one; it just refused to take it back.
class SettingsColorField extends StatefulWidget {
  const SettingsColorField({
    super.key,
    required this.initial,
    required this.onChanged,
    this.locked = false,
    this.onLockedTap,
  });

  final String initial;
  final ValueChanged<String> onChanged;

  /// Dims the field and routes taps to [onLockedTap] instead of opening the
  /// picker. The theme editor uses this for the shipped, read-only themes.
  final bool locked;
  final VoidCallback? onLockedTap;

  @override
  ColorFieldState createState() => ColorFieldState();
}

class ColorFieldState extends State<SettingsColorField> {
  late final TextEditingController _controller;
  final _focusNode = FocusNode();
  final _link = LayerLink();

  /// The swatch, which the native popup is anchored to and which a press on
  /// leaves to [_toggle] rather than dismissing.
  final _swatchKey = GlobalKey();

  /// The picker as a window of its own, while one is open. See [_open].
  WindowPopup? _popup;

  /// The picker in the root overlay, while one is open where no popup window
  /// can be — the root overlay, not a nearby OverlayPortal target, so a nested
  /// Navigator's clipped Overlay can't cut it off. See [_open].
  OverlayEntry? _pickerEntry;

  bool get _pickerOpen => _popup != null || _pickerEntry != null;

  /// The last hex this field reported, or was seeded with.
  ///
  /// The field's own text is whatever is half-typed into it, which for most of
  /// a hex being entered is not a colour at all; this is the colour the config
  /// actually holds, and it is what the swatch draws and what an abandoned
  /// edit reverts to.
  late String _committed;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initial);
    _committed = widget.initial;
    _focusNode.addListener(_onFocusChanged);
  }

  void _onFocusChanged() {
    if (!mounted) return;
    if (_focusNode.hasFocus) {
      // A field being typed into and a picker floating over the same value are
      // two editors for one colour, and the picker snapshots its HSV at open, so
      // it is the one that goes. Reached by tabbing in: a *click* on the field
      // has already closed it, as a press outside the popup window or on the
      // overlay picker's own dismiss barrier.
      _close();
    } else {
      _settle();
    }
  }

  /// Puts the field back to the value the config holds, on the way out.
  ///
  /// Two jobs, and they are one line because they want the same answer. A
  /// half-typed hex was never reported — nothing parsed — so the field must
  /// not be left showing a colour that was never set; and a hex that *was*
  /// reported may have been typed in some other spelling than the one it was
  /// stored under (`ff5733`, no `#`), which should not stay on screen as
  /// though the config were holding it that way.
  ///
  /// It happens here rather than in [_onTyped] because rewriting the text
  /// while it is being typed moves the caret out from under the user.
  void _settle() {
    if (_controller.text != _committed) _controller.text = _committed;
  }

  /// A keystroke. Reports the colour if the text is one yet, and nothing at
  /// all if it is not.
  ///
  /// Every hex passes through several non-colours on its way in (`#`, `#F`,
  /// `#FF57`), so a parse failure here is the ordinary case and never an
  /// error to show: the swatch goes on drawing [_committed] and the value
  /// under the field is untouched until something parses. Only [_settle]
  /// decides that an edit is finished.
  void _onTyped(String text) {
    final color = parseHexColor(text);
    if (color == null) return;
    final hex = formatHexColor(color);
    _committed = hex;
    widget.onChanged(hex);
  }

  @override
  void didUpdateWidget(SettingsColorField oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Unlike the other controls, this one is re-seeded: switching themes
    // replaces every value under it, and a swatch still showing the previous
    // theme's colour would be a lie.
    //
    // "Did this change come from me?" is answered on the parsed colours, not on
    // the strings: what comes back has been through ThemeConfig.formatColor,
    // whose spelling need not match ours byte for byte, and a re-spelling of
    // the colour we just wrote is not somebody else re-seeding the field. When
    // it was a string compare, every drag inside the picker closed the picker.
    final incoming = parseHexColor(widget.initial);
    final mine = parseHexColor(_controller.text);
    final same = incoming != null && mine != null
        ? incoming == mine
        : widget.initial == _controller.text;
    if (widget.initial != oldWidget.initial && !same) {
      _controller.text = widget.initial;
      _committed = widget.initial;
      // A build follows, which drops the popup's view.
      _close(rebuild: false);
    }
  }

  @override
  void dispose() {
    _close(rebuild: false);
    _focusNode.removeListener(_onFocusChanged);
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _toggle() {
    if (_pickerOpen) {
      _close();
    } else {
      _open();
    }
  }

  /// The scroll position the swatch sits in, while the picker is open.
  ///
  /// `AnchoredSearchDropdown` states the reasoning: the card is anchored to a
  /// [CompositedTransformTarget] on this row, and the settings categories now
  /// scroll in a lazy `SliverList` that can unmount the row the card is
  /// following.
  ScrollPosition? _hostScroll;

  void _onHostScroll() {
    if (_pickerOpen) _close();
  }

  /// Room around the picker card in its popup window, for the card's shadow,
  /// which the surface would otherwise clip. Even top and bottom, so a picker
  /// flipped above the swatch sits as far off it as one below.
  static const _popupMargin = EdgeInsets.symmetric(horizontal: 18, vertical: 24);

  /// The swatch's rect in its window's coordinates, or null once it is gone.
  Rect? _swatchRect() {
    final box = _swatchKey.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return null;
    return box.localToGlobal(Offset.zero) & box.size;
  }

  /// A press on the swatch is [_toggle]'s, which closes the picker on its own;
  /// dismissing it on the way down would have the tap open it straight again.
  bool _pressOnSwatch(PointerDownEvent event) {
    if (!mounted || event.viewId != View.of(context).viewId) return false;
    return _swatchRect()?.contains(event.position) ?? false;
  }

  void _open() {
    if (_pickerOpen) return;
    final anchor = _swatchRect();
    final popup = anchor == null
        ? null
        : WindowPopup.open(
            context,
            anchorRect: anchor,
            // 8px off the swatch, as the overlay's card sits.
            positioner: dropdownPositioner(gap: 8),
            margin: _popupMargin,
            onDismissed: _onPopupDismissed,
            keepOpenFor: _pressOnSwatch,
          );
    if (popup != null) {
      setState(() => _popup = popup);
    } else {
      // No window to hang a popup from. Insert into the root overlay so the
      // picker can extend past the settings content pane (whose nested
      // Navigator Overlay would otherwise clip it).
      final entry = OverlayEntry(builder: (context) => _buildPicker());
      _pickerEntry = entry;
      Overlay.of(context, rootOverlay: true).insert(entry);
    }
    _hostScroll = Scrollable.maybeOf(context)?.position
      ?..isScrollingNotifier.addListener(_onHostScroll);
  }

  /// [rebuild] is false where a rebuild is already coming or can no longer
  /// be asked for — `didUpdateWidget` and `dispose`.
  void _close({bool rebuild = true}) {
    _hostScroll?.isScrollingNotifier.removeListener(_onHostScroll);
    _hostScroll = null;
    _pickerEntry?.remove();
    _pickerEntry = null;
    final popup = _popup;
    if (popup == null) return;
    _popup = null;
    popup.close();
    if (rebuild) setState(() {});
  }

  /// The popup went away on its own — a press outside it, focus moving to
  /// another window, the compositor.
  void _onPopupDismissed() {
    _hostScroll?.isScrollingNotifier.removeListener(_onHostScroll);
    _hostScroll = null;
    _popup = null;
    if (mounted && context.mounted) setState(() {});
  }

  void _apply(Color color) {
    final hex = formatHexColor(color);
    _committed = hex;
    _controller.value = TextEditingValue(
      text: hex,
      selection: TextSelection.collapsed(offset: hex.length),
    );
    widget.onChanged(hex);
  }

  @override
  Widget build(BuildContext context) {
    final theme = ThemeScope.of(context);
    final row = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        CompositedTransformTarget(
          key: _swatchKey,
          link: _link,
          // The swatch follows the text through the controller rather than a
          // `setState`, for `SettingsTextField`'s hint's reason: a rebuild per
          // keystroke would re-record the whole row — field and `EditableText`
          // included — to repaint 22 square.
          child: ValueListenableBuilder<TextEditingValue>(
            valueListenable: _controller,
            builder: (context, value, _) {
              // Half-typed text is not a colour, and the swatch must not blink
              // out while somebody types one: what it draws is the value the
              // config holds. The `?` is kept for a hex the *config* carries
              // that will not parse.
              final swatch =
                  parseHexColor(value.text) ?? parseHexColor(_committed);
              return HoverRegion(
                onTap: _toggle,
                builder: (context, hovered) => Container(
                  width: 22,
                  height: 22,
                  decoration: BoxDecoration(
                    color: swatch ?? const Color(0x00000000),
                    borderRadius: BorderRadius.circular(ShellRadii.barButton),
                    border: Border.all(
                      color: hovered ? theme.accent : theme.divider,
                    ),
                  ),
                  child: swatch == null
                      ? ShellIcon(
                          ShellGlyph.question,
                          size: 10,
                          color: theme.popupForeground.withValues(alpha: 0.4),
                        )
                      : null,
                ),
              );
            },
          ),
        ),
        const SizedBox(width: 8),
        // The library's field rather than a second hand-rolled `EditableText`:
        // it was a near-clone of one already (same padding, same radius, same
        // body size), and going through it is what brings the selection
        // highlight and the focused-while-scrolled keep-alive with it — the
        // settings categories scroll in a lazy `SliverList`, and a colour being
        // typed into is exactly the field that must not be unmounted mid-word.
        SettingsTextField(
          width: 110,
          controller: _controller,
          focusNode: _focusNode,
          inputFormatters: hexColorInputFormatters,
          onChanged: _onTyped,
          // Enter is done rather than a keystroke: every parse already reported,
          // so all it does is drop focus, which is what runs [_settle].
          onSubmitted: (_) => _focusNode.unfocus(),
        ),
      ],
    );

    if (!widget.locked) {
      // Always a ViewAnchor, its view null while the picker is shut, so that
      // opening one does not change the depth of the row — and remount the
      // field being typed into.
      return ViewAnchor(
        view: _popup?.view(
          SettingsColorPicker(
            initial: parseHexColor(_controller.text) ?? const Color(0xFF000000),
            onChanged: _apply,
          ),
        ),
        child: row,
      );
    }
    // A shipped theme is read-only, so the row is a *button* offering to
    // duplicate it: the `IgnorePointer` keeps the field from being typed into,
    // and the region around it answers the click the swatch used to.
    return Opacity(
      opacity: 0.45,
      child: HoverRegion(
        onTap: widget.onLockedTap,
        builder: (_, _) => IgnorePointer(child: row),
      ),
    );
  }

  Widget _buildPicker() {
    return Stack(
      children: [
        // Dismiss when tapping outside the popup.
        Positioned.fill(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: _close,
          ),
        ),
        CompositedTransformFollower(
          link: _link,
          targetAnchor: Alignment.bottomLeft,
          followerAnchor: Alignment.topLeft,
          offset: const Offset(0, 8),
          // The card's own chrome — its padding, border, and the gaps between
          // the sliders — is Padding and DecoratedBox, neither of which
          // hit-tests itself, so a click there used to fall through the Stack
          // to the barrier above and dismiss. A Listener rather than a
          // GestureDetector: it takes the card out of the barrier's hit path
          // without joining the gesture arena, leaving the tap/pan recognizers
          // inside _draggable untouched.
          child: Listener(
            behavior: HitTestBehavior.opaque,
            child: SettingsColorPicker(
              initial:
                  parseHexColor(_controller.text) ?? const Color(0xFF000000),
              onChanged: _apply,
            ),
          ),
        ),
      ],
    );
  }
}

/// Visual HSV color picker: a draggable saturation/value square, hue and alpha
/// sliders, and a manual hex entry. Emits every change through [onChanged].
class SettingsColorPicker extends StatefulWidget {
  const SettingsColorPicker({
    super.key,
    required this.initial,
    required this.onChanged,
  });

  final Color initial;
  final ValueChanged<Color> onChanged;

  @override
  State<SettingsColorPicker> createState() => ColorPickerPopupState();
}

class ColorPickerPopupState extends State<SettingsColorPicker> {
  static const double _w = 200;
  static const double _squareH = 150;
  static const double _sliderH = 14;

  late HSVColor _hsv;
  late final TextEditingController _hexController;
  final _hexFocus = FocusNode();

  @override
  void initState() {
    super.initState();
    _hsv = HSVColor.fromColor(widget.initial);
    _hexController = TextEditingController(
      text: formatHexColor(widget.initial),
    );
  }

  @override
  void dispose() {
    _hexController.dispose();
    _hexFocus.dispose();
    super.dispose();
  }

  /// Applies a new HSV value, optionally syncing the hex field text (skipped
  /// while the user is typing into that field).
  void _set(HSVColor hsv, {bool syncHex = true}) {
    _hsv = hsv;
    final color = hsv.toColor();
    if (syncHex) {
      final hex = formatHexColor(color);
      if (_hexController.text != hex) {
        _hexController.value = TextEditingValue(
          text: hex,
          selection: TextSelection.collapsed(offset: hex.length),
        );
      }
    }
    setState(() {});
    widget.onChanged(color);
  }

  void _onHex(String text) {
    final c = parseHexColor(text);
    if (c != null) _set(HSVColor.fromColor(c), syncHex: false);
  }

  /// A fixed-size region that reports the pointer position (down + drag) as
  /// normalized (0..1) coordinates.
  Widget _draggable({
    required double width,
    required double height,
    required ValueChanged<Offset> onChange,
    required Widget child,
  }) {
    void handle(Offset local) {
      onChange(
        Offset(
          (local.dx / width).clamp(0.0, 1.0),
          (local.dy / height).clamp(0.0, 1.0),
        ),
      );
    }

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (d) => handle(d.localPosition),
      onPanDown: (d) => handle(d.localPosition),
      onPanUpdate: (d) => handle(d.localPosition),
      child: SizedBox(width: width, height: height, child: child),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = ThemeScope.of(context);
    final color = _hsv.toColor();
    return PopupTransition(
      child: Container(
        width: _w + 24,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          // Opaque inside the settings page — this card covers the swatch row
          // it is editing. See [OpaquePopupScope].
          color: OpaquePopupScope.fill(context, theme),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: theme.accent, width: 1),
          boxShadow: const [
            BoxShadow(
              color: Color(0x66000000),
              blurRadius: 16,
              offset: Offset(0, 6),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Saturation / value square.
            _draggable(
              width: _w,
              height: _squareH,
              onChange: (n) =>
                  _set(_hsv.withSaturation(n.dx).withValue(1 - n.dy)),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: CustomPaint(
                  painter: _SVPainter(_hsv.hue),
                  foregroundPainter: _SVCursorPainter(
                    saturation: _hsv.saturation,
                    value: _hsv.value,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
            // Hue slider.
            _draggable(
              width: _w,
              height: _sliderH,
              onChange: (n) =>
                  _set(_hsv.withHue((n.dx * 360).clamp(0.0, 360.0))),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(_sliderH / 2),
                child: CustomPaint(
                  painter: _HuePainter(),
                  foregroundPainter: _ThumbPainter(_hsv.hue / 360),
                ),
              ),
            ),
            const SizedBox(height: 10),
            // Alpha slider.
            _draggable(
              width: _w,
              height: _sliderH,
              onChange: (n) => _set(_hsv.withAlpha(n.dx)),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(_sliderH / 2),
                child: CustomPaint(
                  painter: _AlphaPainter(_hsv.withAlpha(1).toColor()),
                  foregroundPainter: _ThumbPainter(_hsv.alpha),
                ),
              ),
            ),
            const SizedBox(height: 12),
            // Manual hex entry.
            Row(
              children: [
                Container(
                  width: 22,
                  height: 22,
                  decoration: BoxDecoration(
                    color: color,
                    borderRadius: BorderRadius.circular(4),
                    border: Border.all(color: theme.divider),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: theme.workspaceBackground,
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(color: theme.divider),
                    ),
                    child: EditableText(
                      controller: _hexController,
                      focusNode: _hexFocus,
                      style: TextStyle(
                        fontSize: 13,
                        color: theme.popupForeground,
                        fontFamily: theme.fontFamily,
                      ),
                      cursorColor: theme.accentText,
                      backgroundCursorColor: theme.divider,
                      inputFormatters: hexColorInputFormatters,
                      onChanged: _onHex,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Paints the saturation (x) / value (y) gradient field for a given [hue].
class _SVPainter extends CustomPainter {
  _SVPainter(this.hue);

  final double hue;

  @override
  void paint(ui.Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final hueColor = HSVColor.fromAHSV(1, hue, 1, 1).toColor();
    canvas.drawRect(
      rect,
      ui.Paint()
        ..shader = LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          colors: [const Color(0xFFFFFFFF), hueColor],
        ).createShader(rect),
    );
    canvas.drawRect(
      rect,
      ui.Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0x00000000), Color(0xFF000000)],
        ).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(_SVPainter old) => old.hue != hue;
}

/// Draws the ring cursor over the saturation/value square.
class _SVCursorPainter extends CustomPainter {
  _SVCursorPainter({required this.saturation, required this.value});

  final double saturation;
  final double value;

  @override
  void paint(ui.Canvas canvas, Size size) {
    final c = Offset(saturation * size.width, (1 - value) * size.height);
    canvas.drawCircle(
      c,
      6,
      ui.Paint()
        ..style = ui.PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = const Color(0xFFFFFFFF),
    );
    canvas.drawCircle(
      c,
      7.5,
      ui.Paint()
        ..style = ui.PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = const Color(0x88000000),
    );
  }

  @override
  bool shouldRepaint(_SVCursorPainter old) =>
      old.saturation != saturation || old.value != value;
}

/// Paints the full hue spectrum bar.
class _HuePainter extends CustomPainter {
  @override
  void paint(ui.Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRect(
      rect,
      ui.Paint()
        ..shader = const LinearGradient(
          colors: [
            Color(0xFFFF0000),
            Color(0xFFFFFF00),
            Color(0xFF00FF00),
            Color(0xFF00FFFF),
            Color(0xFF0000FF),
            Color(0xFFFF00FF),
            Color(0xFFFF0000),
          ],
        ).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(_HuePainter old) => false;
}

/// Paints the alpha slider: a checkerboard behind a transparent→opaque gradient
/// of the current [color].
class _AlphaPainter extends CustomPainter {
  _AlphaPainter(this.color);

  final Color color;

  @override
  void paint(ui.Canvas canvas, Size size) {
    const cell = 5.0;
    final rect = Offset.zero & size;
    canvas.drawRect(rect, ui.Paint()..color = const Color(0xFFCCCCCC));
    final dark = ui.Paint()..color = const Color(0xFF888888);
    for (double y = 0; y < size.height; y += cell) {
      for (double x = 0; x < size.width; x += cell) {
        if (((x ~/ cell) + (y ~/ cell)) % 2 == 0) {
          canvas.drawRect(Rect.fromLTWH(x, y, cell, cell), dark);
        }
      }
    }
    canvas.drawRect(
      rect,
      ui.Paint()
        ..shader = LinearGradient(
          colors: [color.withValues(alpha: 0), color.withValues(alpha: 1)],
        ).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(_AlphaPainter old) => old.color != color;
}

/// Draws the round thumb for the hue/alpha sliders at normalized position [t].
class _ThumbPainter extends CustomPainter {
  _ThumbPainter(this.t);

  final double t;

  @override
  void paint(ui.Canvas canvas, Size size) {
    final r = size.height / 2;
    final x = (t.clamp(0.0, 1.0) * size.width).clamp(r, size.width - r);
    final center = Offset(x, size.height / 2);
    canvas.drawCircle(
      center,
      r - 1,
      ui.Paint()
        ..style = ui.PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = const Color(0xFFFFFFFF),
    );
    canvas.drawCircle(
      center,
      r,
      ui.Paint()
        ..style = ui.PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = const Color(0x66000000),
    );
  }

  @override
  bool shouldRepaint(_ThumbPainter old) => old.t != t;
}

// ---------------------------------------------------------------------------
// Confirmation
// ---------------------------------------------------------------------------

/// A modal "are you sure?" card for a destructive settings action.
///
/// A scrim plus a [PopupCard] rather than a Material dialog, which the shell
/// does not use anywhere. It began as the system monitor's kill confirmation,
/// generalized so the settings panes did not grow a second hand-rolled copy —
/// and the monitor (`moonmonitor`) now asks through it too, as the shell's
/// host's `confirm`. The one thing it does not take from the theme
/// is its rim: the accent border marks a destructive action, so it overrides
/// `popup_border` rather than following it.
///
/// [warning] is a second paragraph for a consequence the user cannot see from
/// the row they clicked — removing the last panel, say. Null when there is
/// none, so the card does not carry an empty line.
class SettingsConfirmCard extends StatelessWidget {
  const SettingsConfirmCard({
    super.key,
    required this.title,
    required this.message,
    required this.confirmLabel,
    required this.onCancel,
    required this.onConfirm,
    this.warning,
  });

  final String title;
  final String message;
  final String? warning;
  final String confirmLabel;
  final VoidCallback onCancel;
  final VoidCallback onConfirm;

  @override
  Widget build(BuildContext context) {
    final theme = ThemeScope.of(context);
    final warning = this.warning;
    return Focus(
      autofocus: true,
      // Escape cancels, as it does in the power menu. The card is modal, so
      // nothing below it is competing for the key.
      onKeyEvent: (node, event) {
        if (event is KeyDownEvent &&
            event.logicalKey == LogicalKeyboardKey.escape) {
          onCancel();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: Stack(
        children: [
          // Tapping the scrim cancels, which is the least surprising thing a
          // click outside a confirmation can do.
          Positioned.fill(
            child: GestureDetector(
              onTap: onCancel,
              child: Container(color: const Color(0x99000000)),
            ),
          ),
          Center(
            child: SizedBox(
              width: 380,
              child: PopupCard(
                border: Border.all(color: theme.accent, width: 1.5),
                padding: const EdgeInsets.all(16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 15,
                        fontFamily: theme.fontFamily,
                        fontWeight: FontWeight.w600,
                        color: theme.popupForeground,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      message,
                      style: TextStyle(
                        fontSize: 12,
                        fontFamily: theme.fontFamily,
                        height: 1.4,
                        color: theme.popupForeground.withValues(alpha: 0.7),
                      ),
                    ),
                    if (warning != null) ...[
                      const SizedBox(height: 10),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: theme.accent.withValues(alpha: 0.18),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          warning,
                          style: TextStyle(
                            fontSize: 11,
                            fontFamily: theme.fontFamily,
                            height: 1.4,
                            color: theme.popupForeground.withValues(alpha: 0.9),
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 16),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        SettingsOptionButton(
                          label: 'Cancel',
                          selected: false,
                          onTap: onCancel,
                        ),
                        const SizedBox(width: 8),
                        SettingsOptionButton(
                          label: confirmLabel,
                          selected: true,
                          onTap: onConfirm,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Shows a [SettingsConfirmCard] in the nearest *root* [Overlay], resolving to
/// true if the user confirmed and false if they cancelled or dismissed it.
///
/// The root overlay for the same reason [SettingsColorField]'s picker uses one:
/// the Shell settings pane is a nested `Navigator`, and a scrim inserted into
/// its overlay — or built into a scrolled section — would cover the pane's
/// content while leaving the sidebar and header live. Cloned from
/// `showAppChooser` in `desktop/app_chooser.dart`.
Future<bool> showSettingsConfirm(
  BuildContext context, {
  required String title,
  required String message,
  required String confirmLabel,
  String? warning,
}) {
  return showRootModal<bool>(
    context,
    (close) => SettingsConfirmCard(
      title: title,
      message: message,
      warning: warning,
      confirmLabel: confirmLabel,
      onCancel: () => close(false),
      onConfirm: () => close(true),
    ),
  );
}

/// An ordered list of strings, as a [SettingsList]: numbered rows that drag
/// into a new order, a remove icon on each, and the adder as the last row.
///
/// With [suggestions] the adder drops a list of them; with [choose] it opens
/// whatever that function opens — the application chooser, for the dock — and
/// adds what it answers; otherwise it becomes a text field for a value nothing
/// can list.
///
/// [labelOf], [detailOf] and [iconOf] dress a stored string for reading — the
/// dock stores `firefox_firefox` and shows Firefox with its icon — and apply to
/// the suggestions too. A string they have nothing for is shown as itself.
///
/// With a [label] the list sits under a [SettingsSubLabel]; without one the
/// editor *is* the list's box, which is what lets it fill the rest of the page
/// as the last thing on it — see [SliverSettingsSection.fillLast].
class SettingsStringListEditor extends StatelessWidget {
  const SettingsStringListEditor({
    super.key,
    required this.items,
    required this.onChanged,
    this.label,
    this.addLabel,
    this.suggestions,
    this.choose,
    this.addHint,
    this.labelOf,
    this.detailOf,
    this.iconOf,
    this.emptyText = 'Nothing here yet.',
  });

  final List<String> items;
  final ValueChanged<List<String>> onChanged;

  /// Heading rendered over the list. Null where the list is already the
  /// control of a labelled row.
  final String? label;

  /// Text on the add row. Defaults to a bare "Add".
  final String? addLabel;

  final List<String>? suggestions;

  /// Opens something that answers the next item, or null for none. Wins over
  /// [suggestions].
  final Future<String?> Function(BuildContext context)? choose;

  /// The free-form adder's placeholder.
  final String? addHint;

  final String? Function(String item)? labelOf;
  final String? Function(String item)? detailOf;
  final Widget? Function(String item)? iconOf;

  final String emptyText;

  void _add(String value) {
    final v = value.trim();
    if (v.isEmpty) return;
    onChanged([...items, v]);
  }

  String _label(String item) => labelOf?.call(item) ?? item;

  /// The detail line under a row: whatever [detailOf] says, or the stored
  /// string itself when [labelOf] has replaced it, so the value actually in
  /// the file is never out of sight.
  String? _detail(String item) {
    final detail = detailOf?.call(item);
    if (detail != null) return detail.isEmpty ? null : detail;
    final label = _label(item);
    return label == item ? null : item;
  }

  @override
  Widget build(BuildContext context) {
    final iconOf = this.iconOf;
    final list = SettingsList(
      itemCount: items.length,
      emptyText: emptyText,
      onReorder: (from, to) => onChanged(reorderedList(items, from, to)),
      onRemove: (i) => onChanged([...items]..removeAt(i)),
      iconBuilder: iconOf == null ? null : (context, i) => iconOf(items[i]),
      itemBuilder: (context, i) =>
          _ItemText(label: _label(items[i]), detail: _detail(items[i])),
      adder: _adder(context),
    );
    final label = this.label;
    if (label == null) return list;
    return SettingsFillColumn(
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: SettingsSubLabel(label),
        ),
        list,
      ],
    );
  }

  Widget _adder(BuildContext context) {
    final text = addLabel ?? 'Add';
    final choose = this.choose;
    if (choose != null) {
      return SettingsListAddRow(
        label: text,
        onTap: () async {
          final picked = await choose(context);
          if (picked != null) _add(picked);
        },
      );
    }
    final suggestions = this.suggestions;
    if (suggestions != null) {
      return SettingsListAddDropdown<String>(
        label: text,
        options: suggestions,
        onSelected: _add,
        labelOf: _label,
        detailOf: (option) => _label(option) == option ? null : option,
        iconOf: iconOf,
        emptyText: 'Nothing matches',
      );
    }
    return SettingsListAddField(label: text, hint: addHint, onSubmitted: _add);
  }
}

/// A list row's text: the item, and a dimmer second line under it.
class _ItemText extends StatelessWidget {
  const _ItemText({required this.label, this.detail});

  final String label;
  final String? detail;

  @override
  Widget build(BuildContext context) {
    final theme = ThemeScope.of(context);
    final detail = this.detail;
    final text = Text(
      label,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        fontSize: ShellFontSizes.secondary,
        fontFamily: theme.fontFamily,
        color: theme.popupForeground,
      ),
    );
    if (detail == null) return text;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        text,
        Text(
          detail,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: ShellFontSizes.caption,
            fontFamily: theme.fontFamily,
            color: theme.popupForeground.withValues(alpha: 0.5),
          ),
        ),
      ],
    );
  }
}

/// A plus-labelled button on a heading, for a collection that is not a
/// [SettingsList] — the theme catalogue's "New theme…", the wallpaper grid's
/// "Add wallpaper", the accounts' "Add account". A list's own adder is its last
/// row ([SettingsListAddRow]), never this.
///
/// Sized to sit on a [SettingsSubLabel]'s or a section's heading row, so its
/// box comes out at [ShellSizes.iconButton]'s height and stays clear of
/// [ShellSizes.minTapTarget].
class SettingsAddButton extends StatelessWidget {
  const SettingsAddButton({
    super.key,
    required this.label,
    required this.onTap,
  });

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = ThemeScope.of(context);
    return HoverRegion(
      onTap: onTap,
      builder: (context, hovered) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: hovered ? theme.surfaceHover : theme.controlSurface,
          borderRadius: BorderRadius.circular(ShellRadii.control),
          border: Border.all(color: theme.divider),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            ShellIcon(
              ShellGlyph.add,
              size: ShellFontSizes.caption,
              color: hovered ? theme.popupForeground : theme.accentText,
            ),
            const SizedBox(width: 8),
            Text(
              label,
              style: TextStyle(
                fontSize: ShellFontSizes.secondary,
                fontFamily: theme.fontFamily,
                color: theme.popupForeground,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A boxed row for a collection that is *shown* rather than edited — the
/// Default Apps page's content types, each a description and a picker.
///
/// A collection the user adds to, removes from or reorders is a
/// [SettingsList] instead, whose rows carry the grip, the number and the
/// remove icon; this is what is left of the row that list replaced.
class SettingsListRow extends StatelessWidget {
  const SettingsListRow({super.key, required this.child, this.trailing});

  final Widget child;

  /// A control after the content — a badge, a compact action button.
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final theme = ThemeScope.of(context);
    final trailing = this.trailing;
    final roomy = SettingsPaneStyle.of(context).roomy;
    return Padding(
      padding: EdgeInsets.only(bottom: roomy ? 10 : 4),
      child: Container(
        padding: roomy
            ? const EdgeInsets.fromLTRB(14, 12, 6, 12)
            : const EdgeInsets.fromLTRB(10, 6, 4, 6),
        decoration: BoxDecoration(
          color: theme.controlSurface,
          borderRadius: BorderRadius.circular(ShellRadii.control),
          border: Border.all(color: theme.divider),
        ),
        child: Row(
          children: [
            Expanded(child: child),
            if (trailing != null) ...[const SizedBox(width: 8), trailing],
          ],
        ),
      ),
    );
  }
}

/// A failure strip for a settings page: what is wrong, why, and what to do.
///
/// The fourth of these in the shell — `NotificationDaemonBanner`, and the audio
/// and display pages' `_buildError` — and the first on a settings *page*, which
/// is where the library rule applies. The notification one stays where it is:
/// it lives inside a layer-shell window, not on a page built from this file.
///
/// [action] is a widget rather than a label and a callback so a caller can pass
/// a [SettingsActionButton] with `loading: true` — which is the state a retry
/// sitting behind a polkit prompt is in.
class SettingsBanner extends StatelessWidget {
  const SettingsBanner({
    super.key,
    required this.title,
    required this.message,
    this.action,
  });

  final String title;
  final String message;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final theme = ThemeScope.of(context);
    final action = this.action;
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: kErrorColor.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(ShellRadii.control),
        border: Border.all(color: kErrorColor.withValues(alpha: 0.35)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.only(top: 2),
            child: ShellIcon(ShellGlyph.warning, size: 14, color: kErrorColor),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: ShellFontSizes.body,
                    fontFamily: theme.fontFamily,
                    fontWeight: FontWeight.w600,
                    color: theme.popupForeground,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  message,
                  style: TextStyle(
                    fontSize: ShellFontSizes.secondary,
                    fontFamily: theme.fontFamily,
                    height: 1.4,
                    color: theme.popupForeground.withValues(alpha: 0.8),
                  ),
                ),
              ],
            ),
          ),
          if (action != null) ...[const SizedBox(width: 10), action],
        ],
      ),
    );
  }
}

/// [SettingsBanner]'s calm sibling: an accent-tinted note about something that
/// went *right* and still needs the user to do something.
///
/// Not a colour parameter on [SettingsBanner], deliberately. That banner is the
/// shell's one error surface — red border, warning triangle — and the two are
/// read differently: a banner is "this is broken", a notice is "this worked,
/// here is the next step". Written for the one case where saving a file is only
/// half the job: miracle-wm does not watch its own configuration, so a save the
/// user is not told to reload is a save that appears to have done nothing.
///
/// [onDismiss] adds a close button. A notice with none stays until whatever
/// raised it stops being true.
class SettingsNotice extends StatelessWidget {
  const SettingsNotice({
    super.key,
    required this.title,
    required this.message,
    this.icon = ShellGlyph.info,
    this.action,
    this.onDismiss,
  });

  final String title;
  final String message;
  final ShellGlyph icon;
  final Widget? action;
  final VoidCallback? onDismiss;

  @override
  Widget build(BuildContext context) {
    final theme = ThemeScope.of(context);
    final action = this.action;
    final onDismiss = this.onDismiss;
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 6, 10),
      decoration: BoxDecoration(
        color: theme.accent.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(ShellRadii.control),
        border: Border.all(color: theme.accent.withValues(alpha: 0.45)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: ShellIcon(icon, size: 14, color: theme.accentText),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: ShellFontSizes.body,
                    fontFamily: theme.fontFamily,
                    fontWeight: FontWeight.w600,
                    color: theme.popupForeground,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  message,
                  style: TextStyle(
                    fontSize: ShellFontSizes.secondary,
                    fontFamily: theme.fontFamily,
                    height: 1.4,
                    color: theme.popupForeground.withValues(alpha: 0.8),
                  ),
                ),
              ],
            ),
          ),
          if (action != null) ...[const SizedBox(width: 10), action],
          if (onDismiss != null) ...[
            const SizedBox(width: 4),
            SettingsIconButton(
              icon: ShellGlyph.close,
              size: 12,
              onTap: onDismiss,
            ),
          ] else
            const SizedBox(width: 6),
        ],
      ),
    );
  }
}
