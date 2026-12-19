// The copy button beside every answer: through the host's clipboard, and
// saying what came of it in its own glyph and tooltip, as Moonsettings' copyable
// text does — there is no toast to say it anywhere else.

import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:moonswing_host/moonswing_host.dart';

/// How long the button shows what came of a copy before it is a copy button
/// again.
const Duration kCopyFeedback = Duration(milliseconds: 1600);

class CopyButton extends StatefulWidget {
  const CopyButton({super.key, required this.text, this.tooltip = 'Copy'});

  /// What is copied, read at the click.
  final String text;
  final String tooltip;

  @override
  State<CopyButton> createState() => _CopyButtonState();
}

class _CopyButtonState extends State<CopyButton> {
  MoonswingCopyResult? _result;
  Timer? _reset;

  @override
  void dispose() {
    _reset?.cancel();
    super.dispose();
  }

  Future<void> _copy() async {
    final host = MoonswingHost.of(context);
    final result = await host.copyText(widget.text);
    if (!mounted) return;
    _reset?.cancel();
    setState(() => _result = result);
    _reset = Timer(kCopyFeedback, () {
      if (mounted) setState(() => _result = null);
    });
  }

  @override
  Widget build(BuildContext context) {
    final host = MoonswingHost.of(context);
    final (glyph, tooltip) = switch (_result) {
      null => (MoonswingGlyph.copy, widget.tooltip),
      MoonswingCopyResult.copied => (MoonswingGlyph.check, 'Copied'),
      MoonswingCopyResult.unavailable => (
        MoonswingGlyph.warning,
        'Could not copy: install ${host.copyToolPackage}',
      ),
      MoonswingCopyResult.failed => (
        MoonswingGlyph.warning,
        'Could not copy: ${host.copyToolCommand} failed',
      ),
    };
    return MoonswingIconButton(
      icon: glyph,
      tooltip: tooltip,
      active: _result == MoonswingCopyResult.copied,
      onTap: _copy,
    );
  }
}
