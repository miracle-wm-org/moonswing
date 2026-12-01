import 'package:flutter/widgets.dart';
import 'package:moonswing_host/moonswing_host.dart';

import 'package:moonmonitor/system/models.dart';
import 'package:moonmonitor/system/process_killer.dart';

/// Whether the user is being asked to terminate a process politely, or to kill
/// one that has already ignored a SIGTERM.
enum KillSeverity { terminate, force }

/// Asks the user whether to signal [process], through the host's confirm —
/// the shell's settings confirmation card when embedded (which began as this
/// file's own card, generalized), the standalone one in Moonmonitor's window.
///
/// The command line goes in the message, so a row whose name is ambiguous
/// (three `python3`s) can be told apart before anything is sent.
Future<bool> confirmKill(
  BuildContext context,
  ProcessRow process,
  KillSeverity severity,
) {
  final force = severity == KillSeverity.force;
  final command = process.cmdline.isEmpty ? '' : '\n\n${process.cmdline}';
  return showMoonswingConfirm(
    context,
    title: force ? 'Force quit ${process.name}?' : 'Quit ${process.name}?',
    message: force
        ? 'PID ${process.pid} ignored the request to quit.$command'
        : 'PID ${process.pid} will be asked to shut down.$command',
    // Spelling out the consequence, because this is the path that loses an
    // editor's unsaved buffer.
    warning: force
        ? 'Forcing it ends it immediately, without giving it a chance to save.'
        : null,
    confirmLabel: force ? 'Force quit' : 'Quit',
  );
}

/// The strip that explains a kill that did not happen.
///
/// [KillOutcome.signalled] needs no banner — the row disappears on the next poll.
/// The others are all cases where nothing happened, and a row that just sits
/// there unchanged reads as a bug.
class KillBanner extends StatelessWidget {
  const KillBanner({
    super.key,
    required this.outcome,
    required this.processName,
    required this.pid,
    required this.onDismiss,
  });

  final KillOutcome outcome;
  final String processName;
  final int pid;
  final VoidCallback onDismiss;

  static String messageFor(KillOutcome outcome, String name, int pid) {
    switch (outcome) {
      case KillOutcome.permissionDenied:
        return 'Could not quit $name (PID $pid): permission denied. It belongs '
            'to another user.';
      case KillOutcome.pidReused:
        return '$name (PID $pid) had already exited, and the PID now belongs to '
            'a different process. Nothing was signalled.';
      case KillOutcome.refused:
        return '$name (PID $pid) cannot be quit from here — it is the process '
            'this monitor runs in, or the init process.';
      case KillOutcome.alreadyGone:
        return '$name (PID $pid) had already exited.';
      case KillOutcome.signalled:
        return '';
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = MoonswingStyle.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      color: theme.accent.withValues(alpha: 0.18),
      child: Row(
        children: [
          Expanded(
            child: Text(
              messageFor(outcome, processName, pid),
              style: TextStyle(
                fontSize: MoonswingFontSizes.secondary,
                fontFamily: theme.fontFamily,
                color: theme.popupForeground.withValues(alpha: 0.9),
              ),
            ),
          ),
          const SizedBox(width: 8),
          MoonswingIconButton(
            icon: MoonswingGlyph.close,
            tooltip: 'Dismiss',
            onTap: onDismiss,
          ),
        ],
      ),
    );
  }
}
