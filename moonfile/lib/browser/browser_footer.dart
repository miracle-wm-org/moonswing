// A chooser's last line: which kinds of file it shows, the name a save
// writes, and the two buttons that end it.

import 'package:flutter/widgets.dart';
import 'package:moonswing_host/moonswing_host.dart';

import 'package:moonfile/browser/browser_controller.dart';
import 'package:moonfile/picker/file_picker_request.dart';

class BrowserPickerFooter extends StatefulWidget {
  const BrowserPickerFooter({
    super.key,
    required this.request,
    required this.controller,
    required this.saveName,
    required this.saveFocus,
    required this.acceptState,
    required this.onAccept,
    required this.onCancel,
    required this.onFilterMenu,
  });

  final FilePickerRequest request;
  final FileBrowserController controller;
  final TextEditingController saveName;
  final FocusNode saveFocus;

  /// What the answering button says, and whether it can be pressed.
  final (String, bool) Function() acceptState;
  final VoidCallback onAccept;
  final VoidCallback onCancel;

  /// Opens the list of filters over its button, given the button's top left
  /// corner as a global position.
  final ValueChanged<Offset> onFilterMenu;

  @override
  State<BrowserPickerFooter> createState() => _BrowserPickerFooterState();
}

class _BrowserPickerFooterState extends State<BrowserPickerFooter> {
  late Listenable _listenable = _merge();

  Listenable _merge() => Listenable.merge([
    widget.controller,
    widget.controller.selection,
    widget.saveName,
  ]);

  @override
  void didUpdateWidget(BrowserPickerFooter oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller ||
        oldWidget.saveName != widget.saveName) {
      _listenable = _merge();
    }
  }

  @override
  Widget build(BuildContext context) {
    final style = MoonswingStyle.of(context);
    final request = widget.request;
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: style.divider)),
      ),
      child: ListenableBuilder(
        listenable: _listenable,
        builder: (context, _) {
          final (label, enabled) = widget.acceptState();
          final filter = widget.controller.filter;
          return Row(
            children: [
              if (request.save)
                Expanded(
                  child: MoonswingTextField(
                    controller: widget.saveName,
                    focusNode: widget.saveFocus,
                    hint: 'Name',
                    onChanged: (_) {},
                    onSubmitted: (_) => widget.onAccept(),
                  ),
                )
              else
                const Spacer(),
              if (request.filters.length > 1 && filter != null) ...[
                const SizedBox(width: 8),
                // A button that floats a menu, not the host's dropdown: its
                // list opens downwards, and this is the foot of the window.
                Builder(
                  builder: (context) => _FooterButton(
                    child: MoonswingActionButton(
                      label: filter.label,
                      icon: MoonswingGlyph.chevronUp,
                      onTap: () {
                        final box = context.findRenderObject();
                        if (box is! RenderBox) return;
                        widget.onFilterMenu(
                          box.localToGlobal(
                            Offset(0, -6 - 30.0 * request.filters.length),
                          ),
                        );
                      },
                    ),
                  ),
                ),
              ],
              const SizedBox(width: 8),
              _FooterButton(
                child: MoonswingActionButton(
                  label: 'Cancel',
                  onTap: widget.onCancel,
                ),
              ),
              const SizedBox(width: 8),
              _FooterButton(
                child: MoonswingActionButton(
                  label: label,
                  primary: true,
                  enabled: enabled,
                  onTap: widget.onAccept,
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// The least a footer button is: a host's button is sized by its label, and a
/// short one ("Select", "Cancel") beside a window's worth of browser reads as
/// cramped — more so in a host whose button pads only above and below.
class _FooterButton extends StatelessWidget {
  const _FooterButton({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: const BoxConstraints(
      minWidth: kFooterButtonMinWidth,
      minHeight: kFooterButtonMinHeight,
    ),
    child: child,
  );
}

/// The footer buttons' least width and height.
const double kFooterButtonMinWidth = 88;
const double kFooterButtonMinHeight = 34;
