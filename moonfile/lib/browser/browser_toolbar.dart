// The strip over the folder: where it is, how to get elsewhere, and how it
// is shown.

import 'package:flutter/widgets.dart';
import 'package:moonswing_host/moonswing_host.dart';

import 'package:moonfile/browser/browser_controller.dart';
import 'package:moonfile/files/paths.dart';
import 'package:moonfile/files/prefs.dart';

class BrowserToolbar extends StatelessWidget {
  const BrowserToolbar({
    super.key,
    required this.controller,
    required this.editingPath,
    required this.onNewFolder,
    required this.onToggleBookmark,
    required this.onViewMenu,
    required this.onEmptyTrash,
    required this.onPathDone,
  });

  final FileBrowserController controller;

  /// Whether the path bar is a field being typed into; Ctrl+L sets it.
  final ValueNotifier<bool> editingPath;
  final VoidCallback onNewFolder;
  final VoidCallback onToggleBookmark;

  /// Opens the sorting menu under its button, given the button's bottom
  /// left corner as a global position.
  final ValueChanged<Offset> onViewMenu;
  final VoidCallback onEmptyTrash;

  /// The path bar is done with the keyboard.
  final VoidCallback onPathDone;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (context, _) {
      final trash = controller.inTrash || controller.inTrashedFolder;
      final search = controller.inSearch;
      final grid = controller.viewMode == FileViewMode.grid;
      return Padding(
        padding: const EdgeInsets.fromLTRB(10, 2, 10, 8),
        child: Row(
          children: [
            MoonswingIconButton(
              icon: MoonswingGlyph.arrowLeft,
              tooltip: 'Back',
              enabled: controller.canGoBack,
              onTap: controller.back,
            ),
            MoonswingIconButton(
              icon: MoonswingGlyph.arrowRight,
              tooltip: 'Forward',
              enabled: controller.canGoForward,
              onTap: controller.forward,
            ),
            MoonswingIconButton(
              icon: MoonswingGlyph.arrowUp,
              tooltip: 'Up to the enclosing folder',
              enabled: controller.canGoUp,
              onTap: controller.up,
            ),
            const SizedBox(width: 6),
            Expanded(
              child: BrowserPathBar(
                controller: controller,
                editing: editingPath,
                onDone: onPathDone,
              ),
            ),
            const SizedBox(width: 6),
            if (controller.inTrash)
              MoonswingActionButton(
                label: 'Empty trash',
                compact: true,
                destructive: true,
                enabled: controller.total > 0,
                onTap: onEmptyTrash,
              )
            else if (!trash && !search) ...[
              MoonswingIconButton(
                icon: MoonswingGlyph.pin,
                tooltip: controller.isBookmarked
                    ? 'Unpin from the sidebar'
                    : 'Pin to the sidebar',
                active: controller.isBookmarked,
                enabled: controller.canBookmark,
                onTap: onToggleBookmark,
              ),
              MoonswingIconButton(
                icon: MoonswingGlyph.add,
                tooltip: 'New folder',
                onTap: onNewFolder,
              ),
            ],
            Builder(
              builder: (context) => MoonswingIconButton(
                icon: MoonswingGlyph.sliders,
                tooltip: 'Sort and show',
                onTap: () {
                  final box = context.findRenderObject();
                  if (box is! RenderBox) return;
                  onViewMenu(box.localToGlobal(Offset(0, box.size.height + 2)));
                },
              ),
            ),
            // What a search found is a list whichever this says, so it is
            // not asked.
            if (!search) ...[
              MoonswingIconButton(
                icon: MoonswingGlyph.gridLarge,
                tooltip: 'Show as tiles',
                active: grid,
                onTap: () => controller.viewMode = FileViewMode.grid,
              ),
              MoonswingIconButton(
                icon: MoonswingGlyph.listUl,
                tooltip: 'Show as a list',
                active: !grid,
                onTap: () => controller.viewMode = FileViewMode.list,
              ),
            ],
          ],
        ),
      );
    },
  );
}

/// Where the browser is, as crumbs to click — and, on Ctrl+L or a click on
/// the bar's own background, as a path to type.
class BrowserPathBar extends StatefulWidget {
  const BrowserPathBar({
    super.key,
    required this.controller,
    required this.editing,
    required this.onDone,
  });

  final FileBrowserController controller;
  final ValueNotifier<bool> editing;
  final VoidCallback onDone;

  @override
  State<BrowserPathBar> createState() => _BrowserPathBarState();
}

class _BrowserPathBarState extends State<BrowserPathBar> {
  final TextEditingController _text = TextEditingController();
  final FocusNode _focus = FocusNode(debugLabel: 'moonfile path');
  final ScrollController _scroll = ScrollController();
  String _shown = '';

  @override
  void initState() {
    super.initState();
    widget.editing.addListener(_onEditing);
    _focus.addListener(_onFocus);
  }

  @override
  void dispose() {
    widget.editing.removeListener(_onEditing);
    _focus.dispose();
    _text.dispose();
    _scroll.dispose();
    super.dispose();
  }

  /// A path longer than the bar shows its end — where the browser is — and
  /// scrolls back to where it came from. Asked for once per place, after
  /// the crumbs have been laid out.
  void _showEnd() {
    final location = widget.controller.location;
    if (location == _shown) return;
    _shown = location;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      _scroll.jumpTo(_scroll.position.maxScrollExtent);
    });
  }

  void _onEditing() {
    if (!widget.editing.value) _shown = '';
    if (widget.editing.value) {
      final controller = widget.controller;
      final path = controller.inFolder
          ? tildePath(controller.location, home: controller.home)
          : '';
      _text.value = TextEditingValue(
        text: path,
        selection: TextSelection(baseOffset: 0, extentOffset: path.length),
      );
      _focus.requestFocus();
    }
    setState(() {});
  }

  /// Clicking anywhere else puts the crumbs back: a half-typed path is not
  /// somewhere to be.
  void _onFocus() {
    if (!_focus.hasFocus && widget.editing.value) widget.editing.value = false;
  }

  void _submit(String typed) {
    final controller = widget.controller;
    widget.editing.value = false;
    widget.onDone();
    if (typed.trim().isEmpty) return;
    controller.open(
      expandTypedPath(
        typed,
        relativeTo: controller.inFolder ? controller.location : controller.home,
        home: controller.home,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.editing.value) {
      return MoonswingTextField(
        controller: _text,
        focusNode: _focus,
        hint: 'A folder’s path',
        onChanged: (_) {},
        onSubmitted: _submit,
      );
    }
    final style = MoonswingStyle.of(context);
    final crumbs = widget.controller.crumbs;
    _showEnd();
    return MoonswingHoverRegion(
      onTap: () => widget.editing.value = true,
      builder: (context, hovered) => Container(
        height: 32,
        padding: const EdgeInsets.symmetric(horizontal: 4),
        decoration: BoxDecoration(
          color: style.controlSurface,
          borderRadius: BorderRadius.circular(MoonswingRadii.control),
          border: Border.all(color: style.divider),
        ),
        child: SingleChildScrollView(
          controller: _scroll,
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (var i = 0; i < crumbs.length; i++) ...[
                if (i > 0)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 1),
                    child: MoonswingIcon(
                      MoonswingGlyph.chevronRight,
                      size: 9,
                      color: style.popupForeground.withValues(alpha: 0.4),
                    ),
                  ),
                _Crumb(
                  label: crumbs[i].$1,
                  current: i == crumbs.length - 1,
                  onTap: () => widget.controller.open(crumbs[i].$2),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _Crumb extends StatelessWidget {
  const _Crumb({
    required this.label,
    required this.current,
    required this.onTap,
  });

  final String label;
  final bool current;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final style = MoonswingStyle.of(context);
    return MoonswingHoverRegion(
      onTap: onTap,
      builder: (context, hovered) => Container(
        height: MoonswingSizes.minTapTarget,
        constraints: const BoxConstraints(
          minWidth: MoonswingSizes.minTapTarget,
          maxWidth: 220,
        ),
        padding: const EdgeInsets.symmetric(horizontal: 7),
        decoration: BoxDecoration(
          color: hovered ? style.surfaceHover : null,
          borderRadius: BorderRadius.circular(MoonswingRadii.control - 2),
        ),
        // As wide as its name, and no wider: an alignment on the container
        // itself would stretch every crumb to the most it may be.
        child: Align(
          widthFactor: 1,
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: MoonswingFontSizes.body,
              fontFamily: style.fontFamily,
              fontWeight: current ? FontWeight.w600 : FontWeight.w400,
              color: style.popupForeground.withValues(
                alpha: current ? 1 : 0.75,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
