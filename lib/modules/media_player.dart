import 'package:flutter/widgets.dart';

import 'package:moonswing/bar_button.dart';
import 'package:moonswing_core/icons/shell_glyph.dart';
import 'package:moonswing/media/media_controls.dart';
import 'package:moonswing/media/mpris_store.dart';
import 'package:moonswing/popup.dart';
import 'package:moonswing/popup_coordinator.dart';
import 'package:moonswing_core/module.dart';
import 'package:moonswing_core/shared_scopes.dart';
import 'package:moonswing_core/theme/popup_effect.dart';
import 'package:moonswing_core/theme/theme_provider.dart';
import 'package:moonswing_core/theme/tokens.dart';
import 'package:moonswing_core/modules/media_player_config.dart';
export 'package:moonswing_core/modules/media_player_config.dart';

/// The hover label's bounds: wide enough for most titles on one line, and deep
/// enough for a very long one to wrap rather than be cut short again.
const BoxConstraints kTrackTooltipConstraints =
    BoxConstraints(maxWidth: 420, maxHeight: 160);

/// The whole of what the bar's title may have scrolled or cut short.
///
/// Sized to the text: a [TooltipLabel] alone fills whatever it is allowed, and
/// what a long title needs is a very empty box around a short one.
class TrackTooltip extends StatelessWidget {
  const TrackTooltip({super.key, required this.text});

  final String text;

  @override
  Widget build(BuildContext context) => IntrinsicWidth(
        child: IntrinsicHeight(child: TooltipLabel(text: text)),
      );
}

/// The bar's now-playing strip: transport buttons and the track title, with the
/// full title on hover.
///
/// All the MPRIS bookkeeping this used to carry — the session-bus connection, the
/// per-player `PropertiesChanged` subscriptions, the active-player rule — lives
/// in [MprisStore] now, which the desktop's media widget reads as well. One
/// connection for the machine, leased.
class MediaPlayer extends StatefulWidget {
  // Not const: the default store is the process-wide singleton, which a const
  // constructor cannot reach.
  MediaPlayer({super.key, required this.config, MprisStore? store})
      : store = store ?? MprisStore.instance;

  final MediaPlayerConfig config;

  /// Injected by tests, which seed a store rather than reaching a session bus.
  final MprisStore store;

  @override
  MediaPlayerState createState() => MediaPlayerState();
}

class MediaPlayerState extends State<MediaPlayer> with PopupHost<MediaPlayer> {
  /// Whether the pointer is over the module. A field, not state: nothing is
  /// drawn from it.
  bool _hovered = false;

  /// What the open hover label says, to tell a track change from every other
  /// notification the store sends.
  String? _tooltipText;

  @override
  void initState() {
    super.initState();
    // A light lease: the bar shows no progress, so it does not want the
    // one-second `Position` poll a detail lease adds.
    widget.store.acquire();
    widget.store.addListener(_onChanged);
  }

  @override
  void didUpdateWidget(MediaPlayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.store == widget.store) return;
    oldWidget.store
      ..removeListener(_onChanged)
      ..release();
    widget.store
      ..acquire()
      ..addListener(_onChanged);
  }

  @override
  void dispose() {
    widget.store
      ..removeListener(_onChanged)
      ..release();
    closePopup();
    super.dispose();
  }

  void _onChanged() {
    if (!mounted) return;
    final player = widget.store.active;
    // The module is about to draw nothing, and a region taken out from under
    // the pointer is never told that it left.
    if (player == null) _hovered = false;
    if (isPopupOpen && player?.displayText != _tooltipText) {
      // A popup is sized once, as it opens, so a new title is a new label.
      closePopup();
      _openTooltipAfterFrame();
    }
    setState(() {});
  }

  void _openTooltipAfterFrame() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _hovered) _openTooltip();
    });
  }

  void _openTooltip() {
    final text = widget.store.active?.displayText;
    if (isPopupOpen || text == null || text.isEmpty) return;
    _tooltipText = text;
    openBarPopup(
      context,
      child: ThemeProvider(child: TrackTooltip(text: text)),
      preferredConstraints: kTrackTooltipConstraints,
      // A hover label displaces nothing, and never attaches to the bar — see
      // the dock's tooltip.
      policy: TransientPolicy.tooltip,
      attach: false,
      effect: PopupEffect.none,
    );
  }

  @override
  Widget build(BuildContext context) {
    final player = widget.store.active;
    // Nothing playing and nothing paused: the module takes no room at all,
    // rather than leaving a gap in the bar where a title will one day be.
    if (player == null) return const SizedBox.shrink();

    final theme = ThemeScope.of(context);

    // Down the bar on a side bar: the buttons stacked, and the title turned
    // on its side so it scrolls along the bar rather than across it, where a
    // bar's depth is no room for a title at all.
    return MouseRegion(
      onEnter: (_) {
        _hovered = true;
        _openTooltipAfterFrame();
      },
      onExit: (_) {
        _hovered = false;
        closePopup();
      },
      child: BarFlex(
        children: [
          BarFlex(
            spacing: 2,
            children: [
              if (player.canGoPrevious && player.canControl)
                MediaTransportButton(
                  icon: ShellGlyph.skipBack,
                  onPressed: widget.store.previous,
                  semanticLabel: 'Previous track',
                ),
              if (player.canControl && (player.canPlay || player.canPause))
                MediaTransportButton(
                  icon: player.isPlaying ? ShellGlyph.pause : ShellGlyph.play,
                  onPressed: widget.store.playPause,
                  semanticLabel: player.isPlaying ? 'Pause' : 'Play',
                ),
              if (player.canControl)
                MediaTransportButton(
                  icon: ShellGlyph.stop,
                  onPressed: widget.store.stop,
                  semanticLabel: 'Stop',
                ),
              if (player.canGoNext && player.canControl)
                MediaTransportButton(
                  icon: ShellGlyph.skipForward,
                  onPressed: widget.store.next,
                  semanticLabel: 'Next track',
                ),
            ],
          ),
          const SizedBox(width: 6, height: 6),
          // The marquee measures the text itself and only scrolls (or, with
          // `scroll` off, cuts short) what genuinely does not fit, so the
          // strip's length is `max_text_width` either way and the modules
          // beside it never shift as tracks change.
          BarRotated(
            child: TrackMarquee(
              text: player.displayText,
              maxWidth: widget.config.maxTextWidth,
              scroll: widget.config.scroll,
              style: TextStyle(
                fontFamily: theme.fontFamily,
                fontSize: ShellFontSizes.secondary,
                color: theme.foreground,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

final Module mediaPlayerModule = Module.simple(
  configKey: 'media_player',
  fromMap: MediaPlayerConfig.fromMap,
  builder: (context, config) => MediaPlayer(config: config),
);
