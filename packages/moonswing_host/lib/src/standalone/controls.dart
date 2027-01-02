// The controls the standalone host draws a client's specs with.
//
// Inside the shell a client is built from the shell's settings controls; out
// here there is no shell, so these are the app's own — drawn from the widgets
// library alone, in the same palette, at the same sizes, to the same rules:
// every press target is an opaque box at least `MoonswingSizes.minTapTarget`
// tall, and what floats (a dropdown's list, the date picker, a tooltip, the
// confirm card) floats in the nearest `Overlay` — a client needs one above its
// controls — and is registered with [StandaloneFloats], so a client's Escape
// (through `MoonswingHost.dismissFloats`) closes it first.

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'package:moonswing_host/moonswing_host.dart';

/// White, for text on the accent.
const Color _kOnAccent = Color(0xFFFFFFFF);
const Color _kClear = Color(0x00000000);

/// What floats over a client, newest last, so Escape can close the top one.
abstract final class StandaloneFloats {
  static final List<VoidCallback> _open = [];

  static void add(VoidCallback close) => _open.add(close);

  static void remove(VoidCallback close) => _open.remove(close);

  /// Closes the newest float, and answers whether there was one.
  static bool dismissTop() {
    if (_open.isEmpty) return false;
    _open.last();
    return true;
  }
}

/// A float over [anchor]'s owner: an [OverlayPortal] whose card follows the
/// anchor, over a clear barrier that closes it on any press off the card.
class _Float extends StatefulWidget {
  const _Float({
    required this.controller,
    required this.anchor,
    required this.card,
    required this.child,
    this.onClosed,
    this.above = false,
  });

  final OverlayPortalController controller;
  final LayerLink anchor;

  /// Whether the card sits over its trigger rather than under it.
  final bool above;
  final WidgetBuilder card;
  final Widget child;
  final VoidCallback? onClosed;

  @override
  State<_Float> createState() => _FloatState();
}

class _FloatState extends State<_Float> {
  @override
  Widget build(BuildContext context) => OverlayPortal(
    controller: widget.controller,
    overlayChildBuilder: (context) => Stack(
      children: [
        Positioned.fill(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: _close,
            onSecondaryTapDown: (_) => _close(),
          ),
        ),
        CompositedTransformFollower(
          link: widget.anchor,
          showWhenUnlinked: false,
          targetAnchor: widget.above ? Alignment.topLeft : Alignment.bottomLeft,
          followerAnchor: widget.above
              ? Alignment.bottomLeft
              : Alignment.topLeft,
          offset: Offset(0, widget.above ? -_kFloatGap : _kFloatGap),
          child: Align(
            alignment: widget.above ? Alignment.bottomLeft : Alignment.topLeft,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () {},
              child: widget.card(context),
            ),
          ),
        ),
      ],
    ),
    child: CompositedTransformTarget(link: widget.anchor, child: widget.child),
  );

  void _close() {
    if (widget.controller.isShowing) widget.controller.hide();
    widget.onClosed?.call();
  }
}

/// The card a float, a menu or a confirm is drawn on.
class StandaloneCard extends StatelessWidget {
  const StandaloneCard({
    super.key,
    required this.child,
    this.padding = EdgeInsets.zero,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final theme = MoonswingStyle.of(context);
    return Container(
      decoration: BoxDecoration(
        color: theme.opaqueFill,
        borderRadius: BorderRadius.circular(MoonswingRadii.card),
        border: Border.all(color: theme.divider),
        boxShadow: [BoxShadow(color: theme.popupShadowColor, blurRadius: 16)],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(MoonswingRadii.card - 1),
        child: Padding(padding: padding, child: child),
      ),
    );
  }
}

class StandaloneActionButton extends StatelessWidget {
  const StandaloneActionButton(this.spec, {super.key});

  final MoonswingActionButton spec;

  /// [text] behind the spec's icon, when it has one.
  Widget _labelled(Widget text, Color color) {
    final icon = spec.icon;
    if (icon == null) return text;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        MoonswingIcon(icon, size: MoonswingFontSizes.secondary, color: color),
        const SizedBox(width: 6),
        Flexible(child: text),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = MoonswingStyle.of(context);
    final live = spec.enabled && !spec.loading;
    final foreground = spec.primary
        ? _kOnAccent
        : spec.destructive
        ? kMoonswingErrorColor
        : theme.popupForeground;
    return Opacity(
      opacity: spec.enabled ? 1 : 0.45,
      child: MoonswingHoverRegion(
        enabled: live,
        onTap: spec.onTap,
        builder: (context, hovered) => Container(
          height: spec.compact ? 26 : 32,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: spec.primary
                ? (hovered && live
                      ? Color.alphaBlend(const Color(0x22FFFFFF), theme.accent)
                      : theme.accent)
                : spec.destructive
                ? kMoonswingErrorColor.withValues(
                    alpha: hovered && live ? 0.26 : 0.14,
                  )
                : (hovered && live ? theme.surfaceHover : theme.controlSurface),
            borderRadius: BorderRadius.circular(MoonswingRadii.control),
            border: Border.all(
              color: spec.primary
                  ? theme.accent
                  : spec.destructive
                  ? kMoonswingErrorColor.withValues(alpha: 0.6)
                  : theme.divider,
            ),
          ),
          child: spec.loading
              ? StandaloneSpinner(size: 14, color: foreground)
              : _labelled(
                  Text(
                    spec.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: spec.compact
                          ? MoonswingFontSizes.secondary
                          : MoonswingFontSizes.body,
                      fontWeight: spec.primary ? FontWeight.w600 : null,
                      color: foreground,
                    ),
                  ),
                  foreground,
                ),
        ),
      ),
    );
  }
}

class StandaloneBanner extends StatelessWidget {
  const StandaloneBanner(this.spec, {super.key});

  final MoonswingBanner spec;

  @override
  Widget build(BuildContext context) {
    final theme = MoonswingStyle.of(context);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: kMoonswingErrorColor.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(MoonswingRadii.control),
        border: Border.all(color: kMoonswingErrorColor.withValues(alpha: 0.5)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  spec.title,
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    color: theme.popupForeground,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  spec.message,
                  style: TextStyle(
                    fontSize: MoonswingFontSizes.secondary,
                    color: theme.popupForeground.withValues(alpha: 0.8),
                  ),
                ),
              ],
            ),
          ),
          if (spec.action case final action?) ...[
            const SizedBox(width: 12),
            action,
          ],
        ],
      ),
    );
  }
}

/// The gap between a float and what opened it.
const double _kFloatGap = 4;

/// The tallest a dropdown's list stands, where the window has the room.
const double _kDropdownMaxHeight = 320;

/// How many choices a dropdown has before it opens with a field to filter
/// them by — the shell's own threshold (`SettingsDropdown.searchFrom`).
const int kStandaloneDropdownSearchFrom = 8;

class StandaloneDropdown<T> extends StatefulWidget {
  const StandaloneDropdown(this.spec, {super.key});

  final MoonswingDropdown<T> spec;

  @override
  State<StandaloneDropdown<T>> createState() => _StandaloneDropdownState<T>();
}

class _StandaloneDropdownState<T> extends State<StandaloneDropdown<T>> {
  final OverlayPortalController _portal = OverlayPortalController();
  final LayerLink _anchor = LayerLink();
  final TextEditingController _filter = TextEditingController();
  final FocusNode _filterFocus = FocusNode();

  /// Where the list goes and how tall it may be, decided as it opens: under
  /// the trigger, or over it where there is too little room below and more
  /// above.
  bool _above = false;
  double _maxHeight = _kDropdownMaxHeight;

  bool get _searches =>
      widget.spec.items.length >= kStandaloneDropdownSearchFrom;

  void _open() {
    if (_portal.isShowing) return;
    final overlay =
        Overlay.of(context).context.findRenderObject()! as RenderBox;
    final trigger = context.findRenderObject()! as RenderBox;
    final top = trigger.localToGlobal(Offset.zero, ancestor: overlay).dy;
    final below =
        overlay.size.height - top - trigger.size.height - 2 * _kFloatGap;
    final over = top - 2 * _kFloatGap;
    _filter.clear();
    setState(() {
      _above = below < _kDropdownMaxHeight && over > below;
      _maxHeight = (_above ? over : below).clamp(0.0, _kDropdownMaxHeight);
    });
    _portal.show();
    StandaloneFloats.add(_close);
    if (_searches) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _portal.isShowing) _filterFocus.requestFocus();
      });
    }
  }

  void _close() {
    StandaloneFloats.remove(_close);
    if (_portal.isShowing) _portal.hide();
  }

  void _choose(T value) {
    _close();
    widget.spec.onSelected(value);
  }

  /// The choices holding every word of what is typed, in their own order.
  List<MoonswingDropdownItem<T>> get _matches {
    final words = _filter.text.toLowerCase().split(RegExp(r'\s+'));
    return [
      for (final item in widget.spec.items)
        if (words.every(item.label.toLowerCase().contains)) item,
    ];
  }

  Widget _row(MoonswingDropdownItem<T> item) => _MenuRow(
    label: item.label,
    selected: item.value == widget.spec.selected,
    onTap: () => _choose(item.value),
  );

  /// A long list: the filter over the choices it leaves, built as they scroll
  /// into view. Enter takes the first.
  Widget _searchList() => ListenableBuilder(
    listenable: _filter,
    builder: (context, _) {
      final matches = _matches;
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(6, 2, 6, 6),
            child: StandaloneTextField(
              MoonswingTextField(
                controller: _filter,
                focusNode: _filterFocus,
                hint: 'Search',
                onChanged: (_) {},
                onSubmitted: (_) {
                  // Read afresh: a key and Enter can come in one frame.
                  final found = _matches;
                  if (found.isNotEmpty) _choose(found.first.value);
                },
              ),
            ),
          ),
          Flexible(
            child: matches.isEmpty
                ? const Padding(
                    padding: EdgeInsets.all(10),
                    child: MoonswingHint('No matches.'),
                  )
                : ListView.builder(
                    shrinkWrap: true,
                    itemCount: matches.length,
                    itemBuilder: (context, index) => _row(matches[index]),
                  ),
          ),
        ],
      );
    },
  );

  @override
  void dispose() {
    StandaloneFloats.remove(_close);
    _filter.dispose();
    _filterFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = MoonswingStyle.of(context);
    final spec = widget.spec;
    final searches = _searches;
    String? label;
    for (final item in spec.items) {
      if (item.value == spec.selected) label = item.label;
    }
    return LayoutBuilder(
      builder: (context, constraints) => _Float(
        controller: _portal,
        anchor: _anchor,
        above: _above,
        onClosed: () => StandaloneFloats.remove(_close),
        card: (context) => ConstrainedBox(
          constraints: BoxConstraints(
            minWidth: constraints.maxWidth.isFinite ? constraints.maxWidth : 0,
            maxWidth: math.max(
              240,
              constraints.maxWidth.isFinite ? constraints.maxWidth : 0,
            ),
            maxHeight: _maxHeight,
          ),
          child: StandaloneCard(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: searches
                ? CallbackShortcuts(
                    bindings: {
                      const SingleActivator(LogicalKeyboardKey.escape): _close,
                    },
                    child: _searchList(),
                  )
                : SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      mainAxisSize: MainAxisSize.min,
                      children: [for (final item in spec.items) _row(item)],
                    ),
                  ),
          ),
        ),
        child: MoonswingHoverRegion(
          onTap: _open,
          builder: (context, hovered) => Container(
            height: 32,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(
              color: hovered ? theme.surfaceHover : theme.controlSurface,
              borderRadius: BorderRadius.circular(MoonswingRadii.control),
              border: Border.all(color: theme.divider),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    label ?? '',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                MoonswingIcon(
                  MoonswingGlyph.chevronDown,
                  size: MoonswingFontSizes.caption,
                  color: theme.popupForeground.withValues(alpha: 0.6),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _MenuRow extends StatelessWidget {
  const _MenuRow({
    required this.label,
    required this.onTap,
    this.icon,
    this.selected = false,
    this.enabled = true,
  });

  final String label;
  final VoidCallback onTap;
  final MoonswingGlyph? icon;
  final bool selected;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final theme = MoonswingStyle.of(context);
    final tint = theme.popupForeground.withValues(alpha: enabled ? 0.9 : 0.35);
    return MoonswingHoverRegion(
      enabled: enabled,
      onTap: onTap,
      builder: (context, hovered) => Container(
        constraints: const BoxConstraints(minHeight: 30),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        color: hovered && enabled
            ? theme.surfaceHover
            : selected
            ? theme.accent.withValues(alpha: 0.15)
            : _kClear,
        child: Row(
          children: [
            if (icon case final icon?) ...[
              MoonswingIcon(
                icon,
                size: MoonswingFontSizes.secondary,
                color: tint,
              ),
              const SizedBox(width: 10),
            ],
            Flexible(
              child: Text(
                label,
                style: TextStyle(
                  color: tint,
                  fontWeight: selected ? FontWeight.w600 : null,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class StandaloneIconButton extends StatelessWidget {
  const StandaloneIconButton(this.spec, {super.key});

  final MoonswingIconButton spec;

  @override
  Widget build(BuildContext context) {
    final theme = MoonswingStyle.of(context);
    final button = Opacity(
      opacity: spec.enabled ? 1 : 0.35,
      child: MoonswingHoverRegion(
        enabled: spec.enabled,
        onTap: spec.onTap,
        builder: (context, hovered) => Container(
          width: MoonswingSizes.iconButton,
          height: MoonswingSizes.iconButton,
          decoration: BoxDecoration(
            color: hovered && spec.enabled ? theme.surfaceHover : _kClear,
            borderRadius: BorderRadius.circular(MoonswingRadii.control),
          ),
          alignment: Alignment.center,
          child: MoonswingIcon(
            spec.icon,
            size: 12,
            color: spec.active
                ? theme.accentText
                : theme.popupForeground.withValues(
                    alpha: hovered && spec.enabled ? 0.95 : 0.7,
                  ),
          ),
        ),
      ),
    );
    return spec.tooltip == null
        ? button
        : MoonswingTooltip(message: spec.tooltip, child: button);
  }
}

class StandaloneOptionButton extends StatelessWidget {
  const StandaloneOptionButton(this.spec, {super.key});

  final MoonswingOptionButton spec;

  @override
  Widget build(BuildContext context) {
    final theme = MoonswingStyle.of(context);
    return MoonswingHoverRegion(
      onTap: spec.onTap,
      builder: (context, hovered) => Container(
        height: 26,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: spec.selected
              ? theme.accent.withValues(alpha: 0.25)
              : hovered
              ? theme.surfaceHover
              : theme.controlSurface,
          borderRadius: BorderRadius.circular(13),
          border: Border.all(
            color: spec.selected ? theme.accent : theme.divider,
          ),
        ),
        child: Text(
          spec.label,
          style: TextStyle(
            fontSize: MoonswingFontSizes.secondary,
            color: spec.selected ? theme.accentText : theme.popupForeground,
          ),
        ),
      ),
    );
  }
}

/// The shell's underline tab: the 2px accent underline on the strip's bottom
/// edge, and the selected → hovered → rest foreground ladder.
class StandaloneTab extends StatelessWidget {
  const StandaloneTab(this.spec, {super.key});

  final MoonswingTab spec;

  @override
  Widget build(BuildContext context) {
    final theme = MoonswingStyle.of(context);
    return MoonswingHoverRegion(
      onTap: spec.onTap,
      builder: (context, hovered) {
        final foreground = spec.selected
            ? theme.accentText
            : theme.popupForeground.withValues(alpha: hovered ? 1 : 0.6);
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(
                color: spec.selected ? theme.accent : _kClear,
                width: 2,
              ),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (spec.icon case final glyph?) ...[
                MoonswingIcon(glyph, size: 13, color: foreground),
                const SizedBox(width: 8),
              ],
              Text(
                spec.label,
                style: TextStyle(
                  fontSize: MoonswingFontSizes.label,
                  color: foreground,
                  fontWeight: spec.selected
                      ? FontWeight.w600
                      : FontWeight.normal,
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// A raw [EditableText] with the mouse half a bare one lacks — click, drag,
/// double and triple click, Shift+click — from the widgets library's own
/// selection gestures.
class StandaloneEditableText extends StatefulWidget {
  const StandaloneEditableText({
    super.key,
    required this.controller,
    this.focusNode,
    this.hint,
    this.onChanged,
    this.onSubmitted,
    this.maxLines = 1,
    this.minLines,
    this.inputFormatters,
    this.autofocus = false,
    this.obscureText = false,
    this.fontSize,
    this.selectAllOnFocus = true,
  });

  final TextEditingController controller;
  final FocusNode? focusNode;
  final String? hint;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final int maxLines;
  final int? minLines;
  final List<TextInputFormatter>? inputFormatters;
  final bool autofocus;
  final bool obscureText;

  /// Null is the ambient text style's.
  final double? fontSize;
  final bool selectAllOnFocus;

  @override
  State<StandaloneEditableText> createState() => _StandaloneEditableTextState();
}

class _StandaloneEditableTextState extends State<StandaloneEditableText>
    implements TextSelectionGestureDetectorBuilderDelegate {
  FocusNode? _ownFocus;
  FocusNode get _focus => widget.focusNode ?? (_ownFocus ??= FocusNode());

  @override
  final GlobalKey<EditableTextState> editableTextKey = GlobalKey();

  @override
  bool get forcePressEnabled => false;

  @override
  bool get selectionEnabled => true;

  late final TextSelectionGestureDetectorBuilder _gestures =
      TextSelectionGestureDetectorBuilder(delegate: this);

  @override
  void dispose() {
    _ownFocus?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = MoonswingStyle.of(context);
    final style = DefaultTextStyle.of(context).style
        .copyWith(color: theme.popupForeground, fontSize: widget.fontSize);
    final multiline = widget.maxLines > 1 && !widget.obscureText;
    final field = EditableText(
      key: editableTextKey,
      controller: widget.controller,
      focusNode: _focus,
      autofocus: widget.autofocus,
      // Null is the platform's own answer.
      selectAllOnFocus: widget.selectAllOnFocus ? null : false,
      style: style,
      cursorColor: theme.accentText,
      backgroundCursorColor: theme.divider,
      selectionColor: theme.accent.withValues(alpha: 0.4),
      maxLines: widget.obscureText ? 1 : widget.maxLines,
      minLines: widget.obscureText ? null : widget.minLines,
      obscureText: widget.obscureText,
      keyboardType: multiline ? TextInputType.multiline : TextInputType.text,
      textInputAction: multiline
          ? TextInputAction.newline
          : TextInputAction.done,
      inputFormatters: widget.inputFormatters,
      onChanged: widget.onChanged,
      onSubmitted: widget.onSubmitted,
      rendererIgnoresPointer: true,
      selectionControls: emptyTextSelectionControls,
      mouseCursor: SystemMouseCursors.text,
    );
    return _gestures.buildGestureDetector(
      behavior: HitTestBehavior.translucent,
      child: Stack(
        children: [
          if (widget.hint case final hint?)
            Positioned.fill(
              child: IgnorePointer(
                child: ListenableBuilder(
                  listenable: widget.controller,
                  builder: (context, _) => widget.controller.text.isEmpty
                      ? Text(
                          hint,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: style.copyWith(
                            color: theme.popupForeground.withValues(alpha: 0.4),
                          ),
                        )
                      : const SizedBox.shrink(),
                ),
              ),
            ),
          field,
        ],
      ),
    );
  }
}

class StandaloneTextField extends StatefulWidget {
  const StandaloneTextField(this.spec, {super.key});

  final MoonswingTextField spec;

  @override
  State<StandaloneTextField> createState() => _StandaloneTextFieldState();
}

class _StandaloneTextFieldState extends State<StandaloneTextField> {
  FocusNode? _ownFocus;
  FocusNode get _focus => widget.spec.focusNode ?? (_ownFocus ??= FocusNode());

  @override
  void dispose() {
    _ownFocus?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = MoonswingStyle.of(context);
    final spec = widget.spec;
    return ListenableBuilder(
      listenable: _focus,
      builder: (context, child) => Container(
        constraints: const BoxConstraints(minHeight: 32),
        padding: EdgeInsets.symmetric(
          horizontal: 10,
          vertical: spec.verticalPadding(7),
        ),
        decoration: BoxDecoration(
          color: theme.controlSurface,
          borderRadius: BorderRadius.circular(MoonswingRadii.control),
          border: Border.all(
            color: _focus.hasFocus ? theme.accent : theme.divider,
          ),
        ),
        child: child,
      ),
      child: StandaloneEditableText(
        controller: spec.controller,
        focusNode: _focus,
        hint: spec.hint,
        onChanged: spec.onChanged,
        onSubmitted: spec.onSubmitted,
        maxLines: spec.maxLines,
        minLines: spec.minLines,
        inputFormatters: spec.inputFormatters,
        obscureText: spec.obscureText,
        fontSize: spec.fontSize,
        selectAllOnFocus: spec.selectAllOnFocus,
      ),
    );
  }
}

class StandaloneToggle extends StatelessWidget {
  const StandaloneToggle(this.spec, {super.key});

  final MoonswingToggle spec;

  @override
  Widget build(BuildContext context) {
    final theme = MoonswingStyle.of(context);
    return MoonswingHoverRegion(
      onTap: () => spec.onChanged(!spec.value),
      builder: (context, hovered) => SizedBox(
        width: 40,
        height: MoonswingSizes.minTapTarget,
        child: Center(
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 110),
            width: 36,
            height: 20,
            padding: const EdgeInsets.all(2),
            alignment: spec.value
                ? Alignment.centerRight
                : Alignment.centerLeft,
            decoration: BoxDecoration(
              color: spec.value ? theme.accent : theme.controlSurface,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: spec.value ? theme.accent : theme.divider,
              ),
            ),
            child: Container(
              width: 14,
              height: 14,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: spec.value
                    ? _kOnAccent
                    : theme.popupForeground.withValues(
                        alpha: hovered ? 0.9 : 0.6,
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class StandaloneTooltip extends StatefulWidget {
  const StandaloneTooltip(this.spec, {super.key});

  final MoonswingTooltip spec;

  @override
  State<StandaloneTooltip> createState() => _StandaloneTooltipState();
}

class _StandaloneTooltipState extends State<StandaloneTooltip> {
  final OverlayPortalController _portal = OverlayPortalController();
  final LayerLink _anchor = LayerLink();
  Timer? _wait;

  void _enter() {
    if (widget.spec.message == null) return;
    _wait?.cancel();
    _wait = Timer(widget.spec.delay, () {
      if (mounted) _portal.show();
    });
  }

  void _leave() {
    _wait?.cancel();
    _wait = null;
    if (_portal.isShowing) _portal.hide();
  }

  @override
  void dispose() {
    _wait?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final message = widget.spec.message;
    if (message == null) return widget.spec.child;
    final theme = MoonswingStyle.of(context);
    return OverlayPortal(
      controller: _portal,
      // The follower loosely constrained, so it is the tooltip's own size:
      // under the overlay's tight constraints it filled the window, and its
      // top centre — the point placed under the target — was the window's,
      // so every tooltip landed half a window to the left of its target.
      overlayChildBuilder: (context) => Align(
        alignment: Alignment.topLeft,
        child: CompositedTransformFollower(
          link: _anchor,
          showWhenUnlinked: false,
          targetAnchor: Alignment.bottomCenter,
          followerAnchor: Alignment.topCenter,
          offset: const Offset(0, 6),
          child: IgnorePointer(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 320),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                decoration: BoxDecoration(
                  color: theme.opaqueFill,
                  borderRadius: BorderRadius.circular(MoonswingRadii.control),
                  border: Border.all(color: theme.divider),
                  boxShadow: [
                    BoxShadow(color: theme.popupShadowColor, blurRadius: 8),
                  ],
                ),
                child: Text(
                  message,
                  style: TextStyle(
                    fontSize: MoonswingFontSizes.secondary,
                    color: theme.popupForeground,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
      child: CompositedTransformTarget(
        link: _anchor,
        child: Listener(
          behavior: HitTestBehavior.translucent,
          // A press hides it, so it never rides along with a dragged card.
          onPointerDown: (_) => _leave(),
          child: MouseRegion(
            opaque: false,
            onEnter: (_) => _enter(),
            onExit: (_) => _leave(),
            child: widget.spec.child,
          ),
        ),
      ),
    );
  }
}

const List<String> _kMonthNames = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];

const List<String> _kDayLetters = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];

class StandaloneDatePickerButton extends StatefulWidget {
  const StandaloneDatePickerButton(
    this.spec, {
    super.key,
    required this.weekStart,
  });

  final MoonswingDatePickerButton spec;
  final int weekStart;

  @override
  State<StandaloneDatePickerButton> createState() =>
      _StandaloneDatePickerButtonState();
}

class _StandaloneDatePickerButtonState
    extends State<StandaloneDatePickerButton> {
  final OverlayPortalController _portal = OverlayPortalController();
  final LayerLink _anchor = LayerLink();
  late DateTime _month;

  void _open() {
    final from = widget.spec.selected ?? widget.spec.today;
    setState(() => _month = DateTime(from.year, from.month));
    _portal.show();
    StandaloneFloats.add(_close);
  }

  void _close() {
    StandaloneFloats.remove(_close);
    if (_portal.isShowing) _portal.hide();
  }

  @override
  void dispose() {
    StandaloneFloats.remove(_close);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _Float(
    controller: _portal,
    anchor: _anchor,
    onClosed: () => StandaloneFloats.remove(_close),
    card: (context) => StatefulBuilder(
      builder: (context, setCard) => _MonthCard(
        month: _month,
        selected: widget.spec.selected,
        today: widget.spec.today,
        weekStart: widget.weekStart,
        onMonth: (month) => setCard(() => _month = month),
        onPicked: (day) {
          _close();
          widget.spec.onPicked(day);
        },
      ),
    ),
    child: StandaloneIconButton(
      MoonswingIconButton(
        icon: MoonswingGlyph.calendarDay,
        tooltip: widget.spec.tooltip,
        onTap: _open,
      ),
    ),
  );
}

class _MonthCard extends StatelessWidget {
  const _MonthCard({
    required this.month,
    required this.selected,
    required this.today,
    required this.weekStart,
    required this.onMonth,
    required this.onPicked,
  });

  final DateTime month;
  final DateTime? selected;
  final DateTime today;
  final int weekStart;
  final ValueChanged<DateTime> onMonth;
  final ValueChanged<DateTime> onPicked;

  @override
  Widget build(BuildContext context) {
    final theme = MoonswingStyle.of(context);
    final lead = (DateTime(month.year, month.month).weekday - weekStart) % 7;
    final days = DateTime(month.year, month.month + 1, 0).day;
    final letters = [
      for (var i = 0; i < 7; i++) _kDayLetters[(weekStart - 1 + i) % 7],
    ];
    DateTime dayOnly(DateTime d) => DateTime(d.year, d.month, d.day);
    final todayDay = dayOnly(today);
    final picked = selected == null ? null : dayOnly(selected!);
    return SizedBox(
      // Seven days, the padding either side, and the card's 1px rim.
      width: 7 * 32 + 2 * 12 + 2,
      child: StandaloneCard(
        padding: const EdgeInsets.all(12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                StandaloneIconButton(
                  MoonswingIconButton(
                    icon: MoonswingGlyph.chevronLeft,
                    onTap: () => onMonth(DateTime(month.year, month.month - 1)),
                  ),
                ),
                Expanded(
                  child: Text(
                    '${_kMonthNames[month.month - 1]} ${month.year}',
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
                StandaloneIconButton(
                  MoonswingIconButton(
                    icon: MoonswingGlyph.chevronRight,
                    onTap: () => onMonth(DateTime(month.year, month.month + 1)),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                for (final letter in letters)
                  SizedBox(
                    width: 32,
                    child: Text(
                      letter,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: MoonswingFontSizes.caption,
                        color: theme.popupForeground.withValues(alpha: 0.5),
                      ),
                    ),
                  ),
              ],
            ),
            Wrap(
              children: [
                for (var i = 0; i < lead; i++)
                  const SizedBox(width: 32, height: 30),
                for (var d = 1; d <= days; d++)
                  _DayCell(
                    day: DateTime(month.year, month.month, d),
                    isToday: DateTime(month.year, month.month, d) == todayDay,
                    isSelected: DateTime(month.year, month.month, d) == picked,
                    onTap: onPicked,
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _DayCell extends StatelessWidget {
  const _DayCell({
    required this.day,
    required this.isToday,
    required this.isSelected,
    required this.onTap,
  });

  final DateTime day;
  final bool isToday;
  final bool isSelected;
  final ValueChanged<DateTime> onTap;

  @override
  Widget build(BuildContext context) {
    final theme = MoonswingStyle.of(context);
    return MoonswingHoverRegion(
      onTap: () => onTap(day),
      builder: (context, hovered) => Container(
        width: 32,
        height: 30,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: isSelected
              ? theme.accent
              : hovered
              ? theme.surfaceHover
              : _kClear,
          borderRadius: BorderRadius.circular(MoonswingRadii.control),
          border: isToday && !isSelected
              ? Border.all(color: theme.accentText)
              : null,
        ),
        child: Text(
          '${day.day}',
          style: TextStyle(
            fontSize: MoonswingFontSizes.secondary,
            color: isSelected ? _kOnAccent : theme.popupForeground,
          ),
        ),
      ),
    );
  }
}

class StandaloneList extends StatelessWidget {
  const StandaloneList(this.spec, {super.key});

  final MoonswingList spec;

  @override
  Widget build(BuildContext context) {
    final theme = MoonswingStyle.of(context);
    final dim = theme.popupForeground.withValues(alpha: 0.5);
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(MoonswingRadii.control),
        border: Border.all(color: theme.divider),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          ReorderableList(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: spec.itemCount,
            // Already counted with the row taken out: where it ends up, the
            // spec's contract.
            onReorderItem: spec.onReorder,
            itemBuilder: (context, i) {
              final row = Padding(
                padding: const EdgeInsets.fromLTRB(4, 4, 4, 4),
                child: Row(
                  children: [
                    ReorderableDragStartListener(
                      index: i,
                      child: MouseRegion(
                        cursor: SystemMouseCursors.grab,
                        child: SizedBox(
                          width: 20,
                          height: MoonswingSizes.minTapTarget,
                          child: Center(
                            child: Text(
                              '⋮⋮',
                              style: TextStyle(color: dim, fontSize: 10),
                            ),
                          ),
                        ),
                      ),
                    ),
                    if (spec.numbered) ...[
                      SizedBox(
                        width: 20,
                        child: Text(
                          '${i + 1}',
                          style: TextStyle(
                            color: dim,
                            fontSize: MoonswingFontSizes.secondary,
                          ),
                        ),
                      ),
                    ],
                    Expanded(child: spec.itemBuilder(context, i)),
                    StandaloneIconButton(
                      MoonswingIconButton(
                        icon: MoonswingGlyph.close,
                        tooltip: spec.removeTooltip,
                        onTap: () => spec.onRemove(i),
                      ),
                    ),
                  ],
                ),
              );
              return KeyedSubtree(
                key: spec.itemKey(i),
                child: spec.handleOnly
                    ? row
                    : ReorderableDragStartListener(index: i, child: row),
              );
            },
            proxyDecorator: (child, index, animation) =>
                ColoredBox(color: theme.opaqueFill, child: child),
          ),
          if (spec.itemCount > 0) Container(height: 1, color: theme.divider),
          Padding(padding: const EdgeInsets.all(4), child: spec.adder),
        ],
      ),
    );
  }
}

class StandaloneListAddField extends StatefulWidget {
  const StandaloneListAddField(this.spec, {super.key});

  final MoonswingListAddField spec;

  @override
  State<StandaloneListAddField> createState() => _StandaloneListAddFieldState();
}

class _StandaloneListAddFieldState extends State<StandaloneListAddField> {
  final TextEditingController _text = TextEditingController();
  final FocusNode _focus = FocusNode();

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _submit(String value) {
    final text = value.trim();
    if (text.isEmpty) return;
    widget.spec.onSubmitted(text);
    _text.clear();
    // Keeps the keyboard, so a list is typed one line after another.
    _focus.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final theme = MoonswingStyle.of(context);
    return Row(
      children: [
        SizedBox(
          width: 20 + 4,
          child: MoonswingIcon(
            MoonswingGlyph.add,
            size: MoonswingFontSizes.caption,
            color: theme.popupForeground.withValues(alpha: 0.5),
          ),
        ),
        Expanded(
          child: StandaloneEditableText(
            controller: _text,
            focusNode: _focus,
            hint: widget.spec.hint ?? widget.spec.label,
            onSubmitted: _submit,
          ),
        ),
      ],
    );
  }
}

class StandaloneMenuCard extends StatelessWidget {
  const StandaloneMenuCard(this.spec, {super.key});

  final MoonswingMenuCard spec;

  @override
  Widget build(BuildContext context) => IntrinsicWidth(
    child: ConstrainedBox(
      constraints: const BoxConstraints(minWidth: 200),
      child: StandaloneCard(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final entry in spec.entries)
              _MenuRow(
                label: entry.label,
                icon: entry.icon,
                enabled: entry.enabled,
                onTap: entry.onTap,
              ),
          ],
        ),
      ),
    ),
  );
}

class StandaloneSearchField extends StatelessWidget {
  const StandaloneSearchField(this.spec, {super.key});

  final MoonswingSearchField spec;

  @override
  Widget build(BuildContext context) {
    final theme = MoonswingStyle.of(context);
    final dim = theme.popupForeground.withValues(alpha: 0.5);
    return ListenableBuilder(
      listenable: spec.focusNode,
      builder: (context, child) => Container(
        height: 34,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(
          color: theme.controlSurface,
          borderRadius: BorderRadius.circular(MoonswingRadii.control),
          border: Border.all(
            color: spec.focusNode.hasFocus ? theme.accent : theme.divider,
          ),
        ),
        child: child,
      ),
      child: Row(
        children: [
          MoonswingIcon(
            MoonswingGlyph.search,
            size: MoonswingFontSizes.secondary,
            color: dim,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: StandaloneEditableText(
              controller: spec.controller,
              focusNode: spec.focusNode,
              hint: spec.hint,
              onChanged: spec.onChanged,
            ),
          ),
          ListenableBuilder(
            listenable: spec.controller,
            builder: (context, _) => spec.controller.text.isEmpty
                ? const SizedBox.shrink()
                : StandaloneIconButton(
                    MoonswingIconButton(
                      icon: MoonswingGlyph.close,
                      tooltip: 'Clear',
                      onTap: () {
                        spec.controller.clear();
                        spec.onChanged('');
                      },
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

/// A ring with a gap, turning: the one sign that something is in flight. Its
/// ticker lives only as long as it is shown.
class StandaloneSpinner extends StatefulWidget {
  const StandaloneSpinner({super.key, this.size = 16, this.color});

  final double size;
  final Color? color;

  @override
  State<StandaloneSpinner> createState() => _StandaloneSpinnerState();
}

class _StandaloneSpinnerState extends State<StandaloneSpinner>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker = createTicker((elapsed) {
    _turn.value = (elapsed.inMilliseconds % 900) / 900;
  });
  final ValueNotifier<double> _turn = ValueNotifier(0);

  @override
  void initState() {
    super.initState();
    unawaited(_ticker.start());
  }

  @override
  void dispose() {
    _ticker.dispose();
    _turn.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = widget.color ?? MoonswingStyle.of(context).accentText;
    return RepaintBoundary(
      child: SizedBox.square(
        dimension: widget.size,
        child: CustomPaint(painter: _RingPainter(_turn, color)),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter(this.turn, this.color) : super(repaint: turn);

  final ValueNotifier<double> turn;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = math.max(1.5, size.shortestSide / 8);
    final rect = (Offset.zero & size).deflate(stroke / 2);
    canvas.drawArc(
      rect,
      turn.value * 2 * math.pi,
      1.5 * math.pi,
      false,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.color != color || old.turn != turn;
}

/// The confirm card, over a scrim covering the nearest `Overlay`, until
/// answered.
Future<bool> showStandaloneConfirm(
  BuildContext context, {
  required String title,
  required String message,
  required String confirmLabel,
  String? warning,
}) {
  final overlay = Overlay.of(context);
  final done = Completer<bool>();
  late final OverlayEntry entry;
  late final VoidCallback cancel;
  void answer(bool value) {
    if (done.isCompleted) return;
    StandaloneFloats.remove(cancel);
    entry.remove();
    entry.dispose();
    done.complete(value);
  }

  cancel = () => answer(false);
  entry = OverlayEntry(
    builder: (context) {
      final theme = MoonswingStyle.of(context);
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {},
        child: ColoredBox(
          color: theme.scrim,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Focus(
                autofocus: true,
                onKeyEvent: (node, event) {
                  if (event is KeyDownEvent &&
                      (event.logicalKey == LogicalKeyboardKey.enter ||
                          event.logicalKey == LogicalKeyboardKey.numpadEnter)) {
                    answer(true);
                    return KeyEventResult.handled;
                  }
                  return KeyEventResult.ignored;
                },
                child: StandaloneCard(
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        title,
                        style: TextStyle(
                          fontSize: MoonswingFontSizes.title,
                          fontWeight: FontWeight.w600,
                          color: theme.popupForeground,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        message,
                        style: TextStyle(
                          color: theme.popupForeground.withValues(alpha: 0.85),
                        ),
                      ),
                      if (warning != null) ...[
                        const SizedBox(height: 10),
                        Text(
                          warning,
                          style: const TextStyle(
                            fontSize: MoonswingFontSizes.secondary,
                            color: kMoonswingErrorColor,
                          ),
                        ),
                      ],
                      const SizedBox(height: 18),
                      Row(
                        children: [
                          const Spacer(),
                          SizedBox(
                            width: 90,
                            child: StandaloneActionButton(
                              MoonswingActionButton(
                                label: 'Cancel',
                                onTap: () => answer(false),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          SizedBox(
                            width: 90,
                            child: StandaloneActionButton(
                              MoonswingActionButton(
                                label: confirmLabel,
                                primary: true,
                                onTap: () => answer(true),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    },
  );
  overlay.insert(entry);
  StandaloneFloats.add(cancel);
  return done.future;
}
