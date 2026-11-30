import 'dart:async';
// `widgets.dart` re-exports foundation with a `show` list that carries
// ValueNotifier but not ValueListenable, which is what the popup takes.
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:moonswing/bar_button.dart';
import 'package:moonswing_core/icons/shell_glyph.dart';
import 'package:moonswing_core/icons/shell_icon.dart';
import 'package:moonswing_core/popup_surface.dart';
import 'package:moonswing_core/pulse_client.dart';
import 'package:moonswing/popup.dart';
import 'package:moonswing_core/module.dart';
import 'package:moonswing/scopes.dart';
import 'package:moonswing/scroll_steps.dart';
import 'package:moonswing_core/theme/tokens.dart';
import 'package:moonswing_core/hover_region.dart';
import 'package:moonswing/level_slider.dart';
import 'package:moonswing_core/theme/theme_provider.dart';

/// A sink's level as the shell last saw it.
///
/// A record, so the notifier below gets structural equality for free and does
/// not wake its listeners for a PulseAudio event that moved nothing — and
/// PulseAudio emits plenty of those (a stream connecting, a port switch).
typedef _SinkLevel = ({double volume, bool muted});

ShellGlyph _volumeIconFor(_SinkLevel level) {
  if (level.muted) return ShellGlyph.volumeMuted;
  if (level.volume <= 0.0) return ShellGlyph.volumeOff;
  if (level.volume <= 0.5) return ShellGlyph.volumeLow;
  return ShellGlyph.volumeHigh;
}

class SoundControl extends StatefulWidget {
  const SoundControl({super.key});

  @override
  SoundControlState createState() => SoundControlState();
}

class SoundControlState extends State<SoundControl>
    with PopupHost<SoundControl> {
  /// The default sink's level.
  ///
  /// A notifier rather than a pair of `setState` fields because the popup is its
  /// own layer-shell window, built once into a `WindowEntry` builder — the parent
  /// never rebuilds it, so a popup handed a *value* freezes at whatever was
  /// current when it opened. It is also what carries a device switch into an
  /// already-open popup.
  final _level = ValueNotifier<_SinkLevel>((volume: 0.0, muted: false));

  /// The sink every read and write goes to. Re-resolved whenever PulseAudio
  /// reports the default moving — see the `onServerChanged` listener.
  String _defaultSinkName = '';
  bool _available = false;
  PulseClient? _client;
  StreamSubscription<PaSink>? _sinkChangedSub;
  StreamSubscription<PaServerInfo>? _serverChangedSub;
  StreamSubscription<void>? _reconnectedSub;

  @override
  void initState() {
    super.initState();
    _initPulseAudio();
  }

  @override
  void dispose() {
    _sinkChangedSub?.cancel();
    _serverChangedSub?.cancel();
    _reconnectedSub?.cancel();
    closePopup();
    _level.dispose();
    super.dispose();
  }

  Future<void> _initPulseAudio() async {
    try {
      final client = PulseClient();
      await client.initialize();
      _client = client;

      // Subscribe before the first query, never after. These subscriptions are
      // the only thing that keeps the reading live, and a query that throws or
      // never answers would otherwise cost them for the rest of the session.
      // `_defaultSinkName` is empty until the queries land, which just drops
      // the events until then.
      _sinkChangedSub = client.onSinkChanged.listen((sink) {
        if (sink.name != _defaultSinkName) return;
        _level.value = (volume: sink.volume, muted: sink.mute);
      });

      // A default sink moving is reported on PulseAudio's *server* facility and
      // nowhere else: the sink being adopted emits no event of its own. Without
      // this the module goes on filtering events against the name it resolved at
      // start-up, reporting the level of a device the user has stopped listening
      // to — and its slider keeps writing to that device too.
      _serverChangedSub = client.onServerChanged.listen((info) {
        if (info.defaultSinkName == _defaultSinkName) return;
        _adoptDefaultSink(info.defaultSinkName);
      });

      // The server went away and came back. The re-read is unconditional, unlike
      // the `onServerChanged` one above: a restart normally brings the same sink
      // name back, so a name compare would answer "nothing moved" and leave the
      // module showing the level it read from the server that died.
      _reconnectedSub = client.onReconnected.listen((_) async {
        try {
          final info = await client.getServerInfo();
          if (!mounted) return;
          await _adoptDefaultSink(info.defaultSinkName);
        } catch (e) {
          debugPrint(
            'Could not re-read the default sink after a reconnect: $e',
          );
        }
      });

      final serverInfo = await client.getServerInfo();
      await _adoptDefaultSink(serverInfo.defaultSinkName);
    } catch (e) {
      debugPrint('Sound module unavailable: $e');
    }
  }

  /// Points the module at [name] and reads the level it is currently at.
  ///
  /// The name is committed before the query, so an event for the newly adopted
  /// device landing while the query is in flight is kept rather than filtered out
  /// against the name being left.
  ///
  /// `_available` is only ever set, never cleared: a sink the shell cannot find is
  /// far more likely to be a device mid-switch than a machine that has lost its
  /// audio, and a module that popped out of the bar on every switch would be
  /// worse than one showing a stale reading for a moment.
  Future<void> _adoptDefaultSink(String name) async {
    _defaultSinkName = name;
    final client = _client;
    if (client == null) return;
    try {
      for (final sink in await client.getSinkList()) {
        if (sink.name != name) continue;
        // A second switch may have superseded this one while the list was in
        // flight; its own call owns the level from then on.
        if (!mounted || _defaultSinkName != name) return;
        _level.value = (volume: sink.volume, muted: sink.mute);
        if (!_available) setState(() => _available = true);
        return;
      }
    } catch (e) {
      debugPrint('Could not read the default sink: $e');
    }
  }

  /// Scrolling over the bar button. Muted or not, the way the slider's own
  /// percentage is: scrolling sets the level the sink comes back at.
  void _scrollVolume(int steps) {
    final client = _client;
    if (client == null) return;
    final current = _level.value;
    final volume = scrolledLevel(current.volume, steps);
    if (volume == current.volume) return;
    // Shown at once rather than on PulseAudio's echo, so a fast roll steps
    // from where the last notch put it instead of from a reading still in
    // flight. The echo lands within a rounding of it, and the next step snaps
    // back onto the grid either way.
    _level.value = (volume: volume, muted: current.muted);
    client.setSinkVolume(_defaultSinkName, volume).catchError((Object e) {
      debugPrint('Could not set the volume: $e');
    });
  }

  void _togglePopup(BuildContext context) {
    if (isPopupOpen) {
      closePopup();
      return;
    }

    final anchor = BarScope.of(context);
    final client = _client;
    final isVertical = anchor == 'top' || anchor == 'bottom';

    openBarPopup(
      context,
      // Height hugs the content; width stays pinned, both deliberately. A slider
      // has no intrinsic length — _VolumeSlider paints through a CustomPaint
      // sized `double.infinity` along its axis — and this is the one popup that
      // rebuilds while open, swapping its label between `Muted`, `5%` and `100%`
      // on every drag. Flutter's Linux popup does not set the positioner's
      // reactive flag, so a content-width popup would walk away from the bar
      // under the pointer.
      preferredConstraints: isVertical
          ? const BoxConstraints(minWidth: 80, maxWidth: 80, maxHeight: 320)
          : const BoxConstraints(minWidth: 240, maxWidth: 240, maxHeight: 200),
      child: ThemeProvider(
        child: _SoundPopupContent(
          level: _level,
          vertical: isVertical,
          // `_defaultSinkName` is read at call time, never captured into these
          // closures: the default sink can move while the popup is open, and a
          // captured name would go on writing to the device the user left.
          onVolumeChanged: (v) => client?.setSinkVolume(_defaultSinkName, v),
          onMuteChanged: (m) => client?.setSinkMute(_defaultSinkName, m),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!_available) return const SizedBox.shrink();

    final theme = ThemeScope.of(context);
    return ScrollSteps(
      onSteps: _scrollVolume,
      child: ValueListenableBuilder<_SinkLevel>(
        valueListenable: _level,
        builder: (context, level, _) => BarButton(
          active: isPopupOpen,
          onTapDown: (_) => _togglePopup(context),
          // Beside the glyph on a top bar, under it on a side one.
          child: BarFlex(
            spacing: 4,
            verticalSpacing: 2,
            children: [
              ShellIcon(
                _volumeIconFor(level),
                size: 12,
                color: theme.foreground,
              ),
              BarText(
                '${(level.volume * 100).round()}%',
                style: TextStyle(fontSize: 16, color: theme.foreground),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SoundPopupContent extends StatefulWidget {
  const _SoundPopupContent({
    required this.level,
    required this.vertical,
    required this.onVolumeChanged,
    required this.onMuteChanged,
  });

  /// Listened to rather than read once — see [SoundControlState._level] for
  /// why a popup cannot be handed a plain value.
  final ValueListenable<_SinkLevel> level;
  final bool vertical;
  final ValueChanged<double> onVolumeChanged;
  final ValueChanged<bool> onMuteChanged;

  @override
  _SoundPopupContentState createState() => _SoundPopupContentState();
}

class _SoundPopupContentState extends State<_SoundPopupContent> {
  /// A local copy, so a drag paints at the pointer rather than at whatever
  /// PulseAudio last reported. The slider writes only on release, so the two
  /// cannot fight mid-gesture.
  late _SinkLevel _level;

  @override
  void initState() {
    super.initState();
    _level = widget.level.value;
    widget.level.addListener(_onDeviceLevel);
  }

  @override
  void dispose() {
    widget.level.removeListener(_onDeviceLevel);
    super.dispose();
  }

  void _onDeviceLevel() {
    if (!mounted) return;
    setState(() => _level = widget.level.value);
  }

  @override
  Widget build(BuildContext context) {
    final theme = ThemeScope.of(context);
    final muted = _level.muted;
    final volume = _level.volume;

    // A bare `ShellIcon` is a target the size of one glyph, and this one had no
    // `MouseRegion` either — the popup is tighter than a settings row, so it
    // takes the minimum box rather than `SettingsIconButton`'s.
    final muteButton = HoverRegion(
      onTap: () {
        final newMuted = !muted;
        setState(() => _level = (volume: volume, muted: newMuted));
        widget.onMuteChanged(newMuted);
      },
      builder: (context, hovered) => SizedBox.square(
        dimension: ShellSizes.minTapTarget,
        child: Center(
          child: ShellIcon(
            _volumeIconFor(_level),
            size: ShellFontSizes.label,
            color: muted
                ? theme.muted
                : (hovered ? theme.accentText : theme.popupForeground),
          ),
        ),
      ),
    );

    final volumeLabel = Text(muted ? 'Muted' : '${(volume * 100).round()}%');

    void onChanged(double v) =>
        setState(() => _level = (volume: v, muted: muted));

    final content = widget.vertical
        ? Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              volumeLabel,
              const SizedBox(height: 10),
              SizedBox(
                height: 120,
                child: LevelSlider(
                  value: muted ? 0.0 : volume,
                  enabled: !muted,
                  axis: Axis.vertical,
                  onChanged: onChanged,
                  onChangeEnd: widget.onVolumeChanged,
                ),
              ),
              const SizedBox(height: 10),
              muteButton,
            ],
          )
        : Row(
            children: [
              muteButton,
              const SizedBox(width: 8),
              Expanded(
                child: LevelSlider(
                  value: muted ? 0.0 : volume,
                  enabled: !muted,
                  onChanged: onChanged,
                  onChangeEnd: widget.onVolumeChanged,
                ),
              ),
              const SizedBox(width: 8),
              volumeLabel,
            ],
          );

    return Directionality(
      textDirection: TextDirection.ltr,
      child: DefaultTextStyle(
        style: TextStyle(color: theme.popupForeground, fontSize: 13),
        child: PopupCard(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: content,
        ),
      ),
    );
  }
}

final Module soundControlModule = Module.plain(
  configKey: 'sound_control',
  builder: (_) => const SoundControl(),
);
