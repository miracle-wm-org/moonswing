// Settings › My Computer: a read-only summary of the machine — its hardware,
// its input devices, its software and the desktop environment — with every
// value copied by clicking it.
//
// Nothing here is a setting, which is why it is the last page and why none of
// it is in the search catalogue: it answers "what is this machine?", the
// question a bug report or a support chat starts with, and the answer is one
// value at a time (the kernel, the graphics card), so each is its own copy.

import 'package:flutter/widgets.dart';

import 'package:moonsettings/settings/controls.dart';
import 'package:moonsettings/settings/my_computer/system_info.dart';
import 'package:moonswing_core/emoji/emoji_clipboard.dart';
import 'package:moonswing_core/loading_indicator.dart';
import 'package:moonswing_core/shared_scopes.dart';
import 'package:moonswing_core/theme/tokens.dart';

/// The **My Computer** page.
///
/// The data is static for a session, so it is read once as the page opens —
/// no store, no poll, no lease — and again on the next visit, which is what
/// keeps the uptime honest. Until the read resolves, the page shows a loader.
class MyComputerSettingsPage extends StatefulWidget {
  const MyComputerSettingsPage({
    super.key,
    this.read = _readMachine,
    this.copy = copyTextToClipboard,
  });

  /// Reads the machine; a test hands in a fixed [SystemInfo] instead.
  final Future<SystemInfo> Function() read;

  /// How a value is copied; a test records instead of forking `wl-copy`.
  final Future<ClipboardResult> Function(String text) copy;

  static Future<SystemInfo> _readMachine() => SystemInfoReader().read();

  @override
  State<MyComputerSettingsPage> createState() => _MyComputerSettingsPageState();
}

class _MyComputerSettingsPageState extends State<MyComputerSettingsPage> {
  SystemInfo? _info;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final info = await widget.read();
    if (mounted) setState(() => _info = info);
  }

  @override
  Widget build(BuildContext context) {
    final info = _info;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SettingsPageHeader(title: 'My Computer'),
        Expanded(
          child: info == null
              ? const Center(child: LoadingIndicator(size: 22))
              : _body(context, info),
        ),
      ],
    );
  }

  Widget _body(BuildContext context, SystemInfo info) {
    final sections = systemInfoSections(info);
    return SingleChildScrollView(
      child: SettingsPageColumn(
        padding: kSettingsPagePadding,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (index, section) in sections.indexed) ...[
              if (index > 0) const SizedBox(height: kSettingsSectionGap),
              SettingsSection(
                label: section.title,
                children: [
                  for (final row in section.rows)
                    SettingsRow(
                      label: row.label,
                      control: _value(context, row.value),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// One value, copied by clicking it — or the em dash for a field this
  /// machine did not report, which has nothing to copy.
  Widget _value(BuildContext context, String? value) {
    if (value == null) {
      final theme = ThemeScope.of(context);
      return SizedBox(
        height: ShellSizes.minTapTarget,
        child: Center(
          widthFactor: 1,
          child: Text(
            '—',
            style: TextStyle(
              fontSize: ShellFontSizes.body,
              fontFamily: theme.fontFamily,
              color: theme.popupForeground.withValues(alpha: 0.5),
            ),
          ),
        ),
      );
    }
    return SettingsCopyableText(value, copy: widget.copy);
  }
}
