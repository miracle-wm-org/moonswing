import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:moonswing/bar_button.dart';
import 'package:moonswing_core/config.dart';
import 'package:moonswing/clipboard/clipboard_entry.dart' show formatCopiedAt;
import 'package:moonswing/history_overlay.dart';
import 'package:moonswing_core/hover_region.dart';
import 'package:moonswing_core/icons/shell_glyph.dart';
import 'package:moonswing_core/icons/shell_icon.dart';
import 'package:moonswing_core/loading_indicator.dart';
import 'package:moonswing/popup.dart';
import 'package:moonswing/popup_coordinator.dart';
import 'package:moonswing_core/quick_settings.dart';
import 'package:moonswing_core/module.dart';
import 'package:moonswing/notification_badge.dart';
import 'package:moonswing/notification_overlay_controller.dart';
import 'package:moonswing/notification_service.dart';
import 'package:moonswing/notification_sound.dart';
import 'package:moonsettings/settings/controls.dart';
import 'package:moonswing/scopes.dart';
import 'package:moonswing_core/theme/theme_provider.dart';
import 'package:moonswing_core/theme/tokens.dart';
import 'package:moonswing_core/modules/notifications_config.dart';
export 'package:moonswing_core/modules/notifications_config.dart';


/// Bell icon widget that lives in the bar. Lights up and shakes when
/// notifications arrive, and asks for the notification list on click.
///
/// It no longer *owns* that panel: the floating badge asks for the same one from
/// a root-owned surface of its own, and two hosts cannot share a
/// `LayerShellHost` window — so both go through [NotificationOverlayController].
///
/// It is also what holds the chime's lease. The sound is leased rather than
/// started with the shell for the reason every other shared worker here is: one
/// FlutterView per panel per monitor means two bars would otherwise be two
/// players, chiming a frame apart. Holding it *here* is what ties the sound to
/// the module — a user with no `notifications` module in any panel has asked
/// for no notification furniture, and `[modules.notifications]` is where the
/// key that configures it lives.
class Notifications extends StatefulWidget {
  const Notifications({super.key, this.config = const NotificationsConfig()});

  final NotificationsConfig config;

  @override
  State<Notifications> createState() => _NotificationsState();
}

class _NotificationsState extends State<Notifications>
    with SingleTickerProviderStateMixin, PopupHost<Notifications> {
  late final AnimationController _shakeController;
  late final Animation<double> _shakeAnimation;

  int _prevCount = 0;
  bool _hovered = false;

  @override
  void initState() {
    super.initState();

    _shakeController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 400),
    );
    _shakeAnimation = TweenSequence<double>([
      TweenSequenceItem(tween: Tween(begin: 0.0, end: -8.0), weight: 1),
      TweenSequenceItem(tween: Tween(begin: -8.0, end: 8.0), weight: 2),
      TweenSequenceItem(tween: Tween(begin: 8.0, end: -8.0), weight: 2),
      TweenSequenceItem(tween: Tween(begin: -8.0, end: 8.0), weight: 2),
      TweenSequenceItem(tween: Tween(begin: 8.0, end: 0.0), weight: 1),
    ]).animate(_shakeController);

    _prevCount = NotificationStore.instance.unreadCount;
    NotificationStore.instance.addListener(_onStoreChanged);
    // Config first, lease second: the store resolves the configured sound
    // lazily, but seeding it before the listener is attached means the first
    // notification of the session is never the one that discovers a typo.
    NotificationSoundStore.instance.configure(widget.config.soundConfig);
    NotificationSoundStore.instance.acquire();
  }

  @override
  void didUpdateWidget(Notifications oldWidget) {
    super.didUpdateWidget(oldWidget);
    // `Module.loadAll` mutates the module's config in place and
    // `Module.configChanges` is what rebuilds this widget with it, so this is
    // the one place a `[modules.notifications]` edit reaches the player.
    // `configure` is a no-op when nothing moved.
    NotificationSoundStore.instance.configure(widget.config.soundConfig);
  }

  @override
  void dispose() {
    NotificationStore.instance.removeListener(_onStoreChanged);
    NotificationSoundStore.instance.release();
    _shakeController.dispose();
    closePopup();
    super.dispose();
  }

  void _onStoreChanged() {
    final store = NotificationStore.instance;
    final newCount = store.unreadCount;
    // Silenced is about interruption, so the shake is the first thing it takes
    // away: the notification is still collected, and the bell still counts it,
    // but nothing moves in the corner of the user's eye to fetch them.
    //
    // Unread rather than the list's length, so the shake follows the same
    // number the bubble shows: marking everything read and then clearing the
    // list must not read as three more notifications arriving.
    if (newCount > _prevCount && !store.silenced) {
      _shakeController.forward(from: 0.0);
    }
    _prevCount = newCount;
    if (mounted) setState(() {});
  }

  /// What the hover label says, or null when a plain working bell has nothing
  /// to explain.
  ///
  /// Two states earn one, and the broken one wins: a bell that is silenced
  /// *and* has lost the daemon is not silencing anything, so saying so would be
  /// the more reassuring of two answers and the wrong one.
  static String? _statusMessage(NotificationStore store) {
    if (store.daemonUnavailable) {
      return 'Notifications are not working — the shell could not claim the '
          'notification service. Click to see why and retry.';
    }
    if (store.silenced) {
      return 'Notifications are silenced. They still collect in the list — '
          'right-click to let them interrupt again.';
    }
    return null;
  }

  /// The hover label that explains the glyph the bell is currently wearing.
  ///
  /// The crossed-out bell and the exclamation dot each say *something* is up;
  /// this is where it says what, without making the user open the overlay to find
  /// out — and, for the silenced bell, where the right-click that undoes it is
  /// named, since nothing about a glyph advertises a gesture.
  void _openStatusTooltip(BuildContext context, String message) {
    if (isPopupOpen) return;
    final renderBox = context.findRenderObject() as RenderBox?;
    if (renderBox == null || !renderBox.hasSize) return;

    openBarPopup(
      context,
      child: ThemeProvider(
        child: TooltipLabel(text: message),
      ),
      preferredConstraints: const BoxConstraints(maxWidth: 260, maxHeight: 96),
      // A hover label must not take down whatever the pointer is travelling
      // towards, and must be dismissed by anything else opening.
      policy: TransientPolicy.tooltip,
      // Its own reopen-guard slot. The overlay is registered with the
      // coordinator by the root rather than under this `State`, but the bell
      // still opens two different surfaces from one element, so the tooltip
      // keeps a slot of its own.
      ownerKey: (this, 'status-tooltip'),
      // A floating card, never glued to the bar — see the dock's tooltip.
      attach: false,
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = ThemeScope.of(context);
    final store = NotificationStore.instance;
    // Unread, not the list's length: the bell is one of the three surfaces
    // that *ask* for the user's attention, and the overlay's check-all button
    // exists to stop all three asking without emptying the list.
    final count = store.unreadCount;
    final hasUnread = count > 0;
    final broken = store.daemonUnavailable;
    final silenced = store.silenced;
    final status = _statusMessage(store);

    final glyph = AnimatedBuilder(
      animation: _shakeAnimation,
      builder: (context, child) {
        return Transform.translate(
          offset: Offset(_shakeAnimation.value, 0),
          child: child,
        );
      },
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          // The glyph *is* the status: a crossed-out bell is what every
          // other shell means by silenced, so it needs no legend. It is also
          // deliberately never the accent colour, unread items or not —
          // accent is the bar's "look at this", which is the one thing a
          // silenced bell has been told not to say. The count bubble below
          // keeps its own colour, so "silenced, and three waiting" is still
          // one glance.
          ShellIcon(
            silenced ? ShellGlyph.bellSlash : ShellGlyph.bell,
            size: 16,
            color: silenced
                ? theme.foreground.withValues(alpha: 0.55)
                : hasUnread
                    ? theme.notificationBadge
                    : theme.foreground,
          ),
          if (hasUnread)
            Positioned(
              right: -4,
              top: -4,
              child: Container(
                padding: const EdgeInsets.all(2),
                decoration: BoxDecoration(
                  // The one colour in the shell that is allowed to be louder
                  // than the palette, and the same one the floating card and
                  // the unread dot wear — see `ThemeConfig.notificationBadge`.
                  color: theme.notificationBadge,
                  shape: BoxShape.circle,
                ),
                constraints: const BoxConstraints(
                  minWidth: 12,
                  minHeight: 12,
                ),
                child: Text(
                  notificationBadgeLabel(count),
                  style: TextStyle(
                    fontSize: 8,
                    color: theme.notificationBadgeForeground,
                    fontWeight: FontWeight.bold,
                  ),
                  textAlign: TextAlign.center,
                ),
              ),
            ),
          // Bottom-right, so it never lands on the unread count. The two
          // are independent — a daemon that lost the name at start-up
          // leaves the bell at zero, but one that had notifications
          // before something else took the name would show both.
          if (broken)
            Positioned(
              right: -3,
              bottom: -3,
              child: _BrokenDot(theme: theme),
            ),
        ],
      ),
    );

    // The pressed state follows the root's window, not a field here: the overlay
    // this opens may equally have been opened (or closed) from the floating
    // badge on another monitor.
    final bell = ValueListenableBuilder<bool>(
      valueListenable: NotificationOverlayController.instance.isOpen,
      builder: (context, isOpen, child) => BarButton(
        active: isOpen,
        // Tap-down, like every other popup toggle in the shell: the ancestor
        // `PopupDismissArea` Listener fires before any descendant recognizer.
        onTapDown: (_) => NotificationOverlayController.instance.toggle(
          // The connector, so the overlay opens on the screen whose bar
          // was clicked; null while outputs are still being enumerated, and
          // the compositor then picks the focused output — where the click
          // just happened.
          output: DisplayScope.of(context)?.name,
        ),
        // No right-click of its own: the module's menu (`context_menus.dart`)
        // answers it, and leads with the silence switch — see
        // [notificationsModule]'s quick settings.
        child: child!,
      ),
      child: glyph,
    );

    // Only a bell with something to explain carries a hover label, so the
    // MouseRegion is only worth its callbacks then; an ordinary one is the
    // plain BarButton it always was.
    if (status == null) return bell;

    return MouseRegion(
      onEnter: (_) {
        _hovered = true;
        // Post-frame, the dock's pattern: the label is placed against this
        // element's render box, which the hover itself may still be resizing.
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || !_hovered) return;
          // Re-read rather than closing over `status`: a frame is long enough
          // for the daemon to come back or for a right-click to land.
          final current = _statusMessage(NotificationStore.instance);
          if (current == null) return;
          _openStatusTooltip(context, current);
        });
      },
      onExit: (_) {
        _hovered = false;
        closePopup();
      },
      child: bell,
    );
  }
}

/// The exclamation dot on the bell: "notifications are broken right now".
///
/// A ring in the bar's own colour rather than a bare circle, so the dot reads as
/// punched out of the bell rather than as part of the glyph — the trick an unread
/// badge plays, and what keeps 10 logical pixels legible at any theme.
class _BrokenDot extends StatelessWidget {
  const _BrokenDot({required this.theme});

  final ThemeConfig theme;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 10,
      height: 10,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: kErrorColor,
        shape: BoxShape.circle,
        border: Border.all(color: theme.panelBackground, width: 1),
      ),
      child: const Text(
        '!',
        textAlign: TextAlign.center,
        style: TextStyle(
          fontSize: 7,
          height: 1.0,
          fontWeight: FontWeight.bold,
          color: kOnAccent,
        ),
      ),
    );
  }
}

/// How much of a notification's body is laid out under the list. It scrolls,
/// but nothing bounds what an application may send.
const int _previewChars = 4000;

/// The notification list: everything that has arrived, newest first, in the
/// launcher's shape. Choosing one does what it is about — the sender's default
/// action, or opening the application it came from — and closes the overlay.
///
/// Owned by `_MoonswingRootState` rather than the bell module — both things
/// that ask for it (the bell and the floating badge) ask the root, which is what
/// makes there be exactly one.
class NotificationOverlay extends StatelessWidget {
  const NotificationOverlay({
    super.key,
    required this.closingNotifier,
    required this.onClosed,
    this.now,
  });

  /// Flipped by whoever wants the overlay gone without choosing anything —
  /// Escape, the scrim, the shortcut. [onClosed] tears the window down once
  /// the exit has played.
  final ValueNotifier<bool> closingNotifier;
  final VoidCallback onClosed;

  /// The clock the arrival times are written against. For tests.
  final DateTime Function()? now;

  /// How much is on the list, and how much of it is still asking.
  ///
  /// Both numbers, because they answer different questions and "Mark all read"
  /// makes them come apart. None at all over an empty list, which the empty
  /// state already says.
  static String? _countLabel(int count, int unread) {
    if (count == 0) return null;
    final total = count == 1 ? '1 notification' : '$count notifications';
    if (unread == 0) return '$total, all read';
    if (unread == count) return total;
    return '$total, $unread unread';
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: NotificationStore.instance,
    builder: (context, _) => _build(context),
  );

  Widget _build(BuildContext context) {
    final theme = ThemeScope.of(context);
    final store = NotificationStore.instance;
    final items = store.items;
    final unread = store.unreadCount;
    final now = (this.now ?? DateTime.now)();
    return HistoryOverlay<NotificationItem>(
      closingNotifier: closingNotifier,
      onClosed: onClosed,
      hint: 'Search notifications…',
      items: items,
      idOf: (item) => item.id,
      searchText: (item) => '${item.appName}\n${item.summary}\n${item.body}',
      summary: _countLabel(items.length, unread),
      viewControls: [
        // Only while there is something to mark. Nothing here empties the list
        // in one press.
        if (unread > 0)
          HistoryControl(
            label: 'Mark all read',
            icon: ShellGlyph.checkDouble,
            onTap: store.markAllRead,
          ),
      ],
      sideBySide: true,
      // Above the list, not inside it: with the daemon down the list is
      // empty, and "all caught up" alone is a lie the user would act on.
      notice: store.daemonUnavailable
          ? NotificationDaemonBanner(theme: theme)
          : null,
      footer: Row(
        children: [
          Expanded(child: NotificationSilenceRow(theme: theme)),
          const SizedBox(width: 8),
          Expanded(child: NotificationSoundRow(theme: theme)),
        ],
      ),
      empty: const HistoryEmpty(
        // A plain bell, not a crossed-out one: here the crossed bell is the
        // silence switch's glyph, and an empty list is not a silenced one.
        icon: ShellGlyph.bell,
        title: 'You are all caught up',
        message:
            'Notifications from your applications appear here. Choose one to '
            'open what it is about.',
      ),
      rowBuilder: (context, item) => _NotificationRow(item: item, now: now),
      previewBuilder: (context, item) => 
          _NotificationPreview(item: item, now: now),
      itemControls: (item, finish) => [
        HistoryControl(
          label: 'Open',
          icon: ShellGlyph.externalLink,
          shortcut: 'Enter',
          onTap: () => finish(() => store.activate(item.id)),
        ),
        HistoryControl(
          label: 'Dismiss',
          icon: ShellGlyph.close,
          shortcut: 'Del',
          onTap: () => store.dismiss(item.id),
        ),
        if (!item.read)
          HistoryControl(
            label: 'Mark read',
            icon: ShellGlyph.check,
            shortcut: 'Ctrl+R',
            onTap: () => store.markRead(item.id),
          ),
        // The sender's own last: there may be any number of them, and the
        // shell's stay where they are from one notification to the next.
        for (var i = 0; i + 1 < item.actions.length; i += 2)
          if (item.actions[i] != 'default')
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 200),
              child: HistoryControl(
                label: item.actions[i + 1],
                onTap: () => finish(
                  () => store.invokeAction(item.id, item.actions[i]),
                ),
              ),
            ),
      ],
      onSelect: (item) => store.activate(item.id),
      onDelete: (item) => store.dismiss(item.id),
      shortcuts: {LogicalKeyboardKey.keyR: (item) => store.markRead(item.id)},
    );
  }
}

class _NotificationRow extends StatelessWidget {
  const _NotificationRow({required this.item, required this.now});

  final NotificationItem item;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final theme = ThemeScope.of(context);
    return Row(
      children: [
        // The same dot the rest of the shell means by unread. Its room is kept
        // once it has gone, so marking one read moves no words.
        Container(
          width: 7,
          height: 7,
          decoration: item.read
              ? null
              : BoxDecoration(
                  color: theme.notificationBadge,
                  shape: BoxShape.circle,
                ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              HistoryRowText(
                title: historyOneLine(item.summary),
                trailing: formatCopiedAt(item.arrivedAt, now),
                emphasised: !item.read,
              ),
              const SizedBox(height: 2),
              Text(
                [
                  if (item.appName.isNotEmpty) item.appName,
                  if (item.body.isNotEmpty) historyOneLine(item.body),
                ].join(' · '),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: ShellFontSizes.secondary,
                  color: theme.muted,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// The selected notification in full: a row has room for one line of it.
class _NotificationPreview extends StatelessWidget {
  const _NotificationPreview({required this.item, required this.now});

  final NotificationItem item;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final theme = ThemeScope.of(context);
    final body = item.body.length > _previewChars
        ? '${item.body.substring(0, _previewChars)}…'
        : item.body;
    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            item.summary,
            style: TextStyle(
              fontSize: ShellFontSizes.label,
              height: 1.3,
              fontWeight: FontWeight.w600,
              color: theme.popupForeground,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            [
              if (item.appName.isNotEmpty) item.appName,
              formatCopiedAt(item.arrivedAt, now),
            ].join(' · '),
            style: TextStyle(
              fontSize: ShellFontSizes.secondary,
              color: theme.muted,
            ),
          ),
          if (body.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(
              body,
              style: TextStyle(
                fontSize: ShellFontSizes.body,
                height: 1.3,
                color: theme.popupForeground.withValues(alpha: 0.85),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// The overlay's "do not disturb" switch — the discoverable half of the pair the
/// bell's right-click is the quick half of.
///
/// It sits beside the sound it silences, along the bottom of the overlay.
///
/// Rebuilt by [NotificationOverlay]'s store listener, like
/// [NotificationDaemonBanner] and for the same reason — the flag it renders and
/// the flag it writes are the same store the overlay already listens to.
///
/// Public because in its one real home it is inside a layer-shell window no
/// widget test can pump.
class NotificationSilenceRow extends StatelessWidget {
  const NotificationSilenceRow({super.key, required this.theme});

  final ThemeConfig theme;

  @override
  Widget build(BuildContext context) {
    final store = NotificationStore.instance;
    final silenced = store.silenced;

    return RepaintBoundary(
      child: HoverRegion(
        // The whole row, not just the 44px switch: the label is the biggest
        // thing on it and pointing at a label that does nothing reads as the
        // control being disabled. The switch is a `HoverRegion` of its own and
        // wins the arena as the deeper one, so a tap on it toggles once.
        onTap: store.toggleSilenced,
        builder: (context, hovered) => Container(
          color: hovered ? theme.surfaceHover.atMostAlpha(0.16) : null,
          padding: const EdgeInsets.fromLTRB(16, 10, 12, 10),
          child: Row(
            children: [
              ShellIcon(
                silenced ? ShellGlyph.bellSlash : ShellGlyph.bell,
                size: ShellFontSizes.label,
                color: silenced
                    ? theme.accentText
                    : theme.popupForeground.withValues(alpha: 0.45),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  'Silence notifications',
                  style: TextStyle(
                    fontSize: ShellFontSizes.body,
                    color: theme.popupForeground,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              SettingsToggle(
                value: silenced,
                onChanged: store.setSilenced,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// What the shell plays when a notification arrives, and the one control that
/// proves it.
///
/// The overlay is where a user looks when they want to know why they were not
/// told about something, so this is where the chime reports itself. It renders
/// three states and they are not variations on one another:
///
/// - **A sound, with a preview.** The speaker button plays it, bypassing the
///   rate limit — a preview a user pressed twice in a second must make a sound
///   both times, or the button is what looks broken.
/// - **A reason.** A path that is not there, or an mpv that would not open it.
///   `[modules.notifications] sound` is named, because the fix is a config key
///   and a row that only says "no sound" does not say where to go.
/// - **Nothing is listening.** No `notifications` module in any panel means
///   nothing holds the chime's lease, so a configured sound will never play.
///   That is a real answer to "why did it not chime", and the only surface that
///   can give it is this one — the overlay is reachable from the floating card,
///   which is exactly the shell a user with no bell module has.
///
/// Public, like the rest of the overlay's parts, because in its one real home it
/// is inside a layer-shell window no widget test can pump.
class NotificationSoundRow extends StatelessWidget {
  const NotificationSoundRow({super.key, required this.theme});

  final ThemeConfig theme;

  @override
  Widget build(BuildContext context) {
    // Its own subscription, unlike the silence row: the flag that row renders
    // lives on the store the overlay already listens to, and this one does not.
    return RepaintBoundary(
      child: ListenableBuilder(
        listenable: NotificationSoundStore.instance,
        builder: (context, _) => _build(context),
      ),
    );
  }

  Widget _build(BuildContext context) {
    final sound = NotificationSoundStore.instance;
    final choice = sound.choice;
    final error = sound.error;
    final silent = choice.isSilent;
    final broken = error != null || choice.missing != null;

    final String detail;
    if (broken) {
      detail = error ??
          'No sound called “${choice.missing}” was found. '
              'Set [modules.notifications] sound to one of the shipped '
              'sounds, or to a path.';
    } else if (silent) {
      detail = 'Notifications arrive without a sound. '
          '[modules.notifications] sound turns one on.';
    } else if (!sound.armed) {
      detail = '“${choice.label}” is set, but no notifications '
          'module is in a panel, so nothing plays it.';
    } else {
      detail = choice.label;
    }

    return HoverRegion(
      // The whole row previews, like the silence row toggles from anywhere
      // along it: the button is the discoverable half, not the only half.
      onTap: () => sound.playNow(force: true),
      builder: (context, hovered) => Container(
        color: hovered ? theme.surfaceHover.atMostAlpha(0.16) : null,
        padding: const EdgeInsets.fromLTRB(16, 10, 12, 10),
        child: Row(
          children: [
            ShellIcon(
              silent
                  ? ShellGlyph.volumeMuted
                  : ShellGlyph.volumeHigh,
              size: ShellFontSizes.label,
              color: broken
                  ? kErrorColor
                  : silent
                      ? theme.popupForeground.withValues(alpha: 0.45)
                      : theme.notificationBadge,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Notification sound',
                    style: TextStyle(
                      fontSize: ShellFontSizes.body,
                      color: theme.popupForeground,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    detail,
                    style: TextStyle(
                      fontSize: ShellFontSizes.secondary,
                      height: 1.35,
                      color: broken
                          ? kErrorColor
                          : theme.popupForeground.withValues(alpha: 0.6),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            // Offered even while silent: pressing it then is how a user finds
            // out that "none" is what they have, rather than a broken speaker.
            SettingsIconButton(
              icon: ShellGlyph.play,
              box: ShellSizes.iconButton,
              size: ShellFontSizes.secondary,
              color: theme.popupForeground.withValues(alpha: 0.55),
              onTap: () => sound.playNow(force: true),
            ),
          ],
        ),
      ),
    );
  }
}

/// Why the overlay is empty, and the one control that can change it.
///
/// Shown whenever the shell does not own `org.freedesktop.Notifications` —
/// another daemon claimed it first, or the request errored. Both are recoverable
/// without restarting the shell, which is what Retry is for; the shell cannot
/// detect either happening, so the user has to say when.
///
/// Rebuilt by [NotificationOverlay]'s store listener, so both the reason text
/// and the button's in-flight state follow the store with no listener of its own.
///
/// Public, like [NotificationOverlay] itself, because in its one real home it is
/// inside a layer-shell window no widget test can pump.
class NotificationDaemonBanner extends StatelessWidget {
  const NotificationDaemonBanner({super.key, required this.theme});

  final ThemeConfig theme;

  @override
  Widget build(BuildContext context) {
    final store = NotificationStore.instance;
    return Container(
      color: kErrorColor.withValues(alpha: 0.12),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.only(top: 1),
            child: ShellIcon(
              ShellGlyph.warning,
              size: 14,
              color: kErrorColor,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Notifications are not working',
                  style: TextStyle(
                    fontSize: ShellFontSizes.body,
                    fontWeight: FontWeight.bold,
                    color: theme.popupForeground,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  store.daemonReason ??
                      'The shell could not claim the notification service.',
                  style: TextStyle(
                    fontSize: ShellFontSizes.body,
                    height: 1.4,
                    color: theme.popupForeground.withValues(alpha: 0.8),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          _RetryButton(theme: theme),
        ],
      ),
    );
  }
}

/// The Retry button, which re-runs the name request.
///
/// While an attempt is in flight it becomes a loader rather than a disabled
/// button: `retryDaemon` refuses a second attempt anyway, and a control that
/// still looks pressable but does nothing reads as the retry having failed.
class _RetryButton extends StatelessWidget {
  const _RetryButton({required this.theme});

  final ThemeConfig theme;

  @override
  Widget build(BuildContext context) {
    final store = NotificationStore.instance;
    if (store.daemonRetrying) {
      return const SizedBox(
        width: 68,
        height: ShellSizes.iconButton + 6,
        child: Center(child: LoadingIndicator(size: 14, color: kErrorColor)),
      );
    }

    return HoverRegion(
      onTap: () => store.retryDaemon(),
      builder: (context, hovered) => Container(
        width: 68,
        height: ShellSizes.iconButton + 6,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: hovered ? kErrorColor.withValues(alpha: 0.18) : null,
          border: Border.all(color: kErrorColor.withValues(alpha: 0.6)),
          borderRadius: BorderRadius.circular(ShellRadii.control),
        ),
        child: const Text(
          'Retry',
          style: TextStyle(
            fontSize: ShellFontSizes.body,
            color: kErrorColor,
          ),
        ),
      ),
    );
  }
}

final Module notificationsModule = Module.simple<NotificationsConfig>(
  configKey: 'notifications',
  fromMap: NotificationsConfig.fromMap,
  builder: (_, config) => Notifications(config: config),
  // First in the bell's right-click menu: the one switch the overlay also
  // carries, so silencing is a right-click and a click away from any bar.
  quickSettings: () => [
    QuickAction(
      label: 'Silence notifications',
      icon: ShellGlyph.bellSlash,
      listenable: NotificationStore.instance,
      checked: () => NotificationStore.instance.silenced,
      onTap: NotificationStore.instance.toggleSilenced,
    ),
  ],
);
