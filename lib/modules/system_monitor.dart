import 'package:flutter/widgets.dart';
import 'package:moonswing/bar_button.dart';
import 'package:moonswing_core/config.dart';
import 'package:moonswing_core/icons/shell_glyph.dart';
import 'package:moonswing_core/icons/shell_icon.dart';
import 'package:moonswing/popup.dart';
import 'package:moonswing_core/module.dart';
import 'package:moonswing_core/popup_surface.dart';
import 'package:moonswing/scopes.dart';
import 'package:moonswing_core/theme/tokens.dart';
import 'package:moonswing_core/underline_tabs.dart';
import 'package:moonsettings/settings/controls.dart' show StoreSelector;
import 'package:moonmonitor/monitor/usage_bar.dart';
import 'package:moonmonitor/system/format.dart';
import 'package:moonmonitor/system/models.dart';
import 'package:moonmonitor/system/system_monitor_config.dart';
import 'package:moonmonitor/system/system_stats_store.dart';
import 'package:moonswing_core/theme/theme_provider.dart';

/// CPU, memory and temperature in the panel, with a popup breaking out the
/// per-core figures and the heaviest processes.
///
/// It reads nothing itself: [SystemStatsStore] samples for the whole shell, and
/// this holds a lease on it while mounted. Before that existed, a two-monitor
/// setup ran two independent `/proc` walks. For the full picture see the Monitor
/// tab in the overlay, which is Moonmonitor (`moonmonitor/`).
class SystemMonitor extends StatefulWidget {
  const SystemMonitor({super.key, this.store});

  /// Defaults to the process-wide store; a widget test passes its own.
  final SystemStatsStore? store;

  @override
  SystemMonitorState createState() => SystemMonitorState();
}

typedef _BarReadings = ({
  String cpu,
  String memory,
  ({ShellGlyph glyph, String label})? temperature,
});

class SystemMonitorState extends State<SystemMonitor>
    with PopupHost<SystemMonitor> {
  late final SystemStatsStore _store =
      widget.store ?? SystemStatsStore.instance;

  @override
  void initState() {
    super.initState();
    _store.acquireLight();
  }

  @override
  void dispose() {
    _store.releaseLight();
    closePopup();
    super.dispose();
  }

  void _togglePopup(BuildContext context) {
    if (isPopupOpen) {
      closePopup();
      return;
    }

    final anchor = BarScope.of(context);
    final isVertical = anchor == 'left' || anchor == 'right';

    openBarPopup(
      context,
      preferredConstraints: isVertical
          ? const BoxConstraints.tightFor(width: 440, height: 420)
          : const BoxConstraints.tightFor(width: 420, height: 440),
      child: ThemeProvider(child: _SystemMonitorPopup(store: _store)),
    );
  }

  /// What the button shows, as it is spelt there, or null before the first
  /// poll.
  _BarReadings? _readings() {
    if (!_store.hasData) return null;
    final tempC = _store.temperatureCelsius;
    return (
      cpu: '${_store.cpuPercent.round()}%',
      memory: formatBytesKb(_store.memory.usedKb),
      temperature: tempC == null
          ? null
          : (
              glyph: temperatureIcon(tempC),
              label: formatTemperature(tempC, _store.config.tempUnit),
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // The store notifies on every poll, since its graphs gain a sample each
    // time, and a rebuild here is a frame of every bar and background on every
    // monitor. So the button follows the text it draws, not the store.
    return StoreSelector<_BarReadings?>(
      listenable: _store,
      selector: _readings,
      builder: (context, readings) {
        if (readings == null) return const SizedBox.shrink();

        final theme = ThemeScope.of(context);

        final style = TextStyle(fontSize: 12, color: theme.foreground);
        // Each reading beside its glyph on a top bar; on a side bar each
        // under its glyph, and the three stacked down the bar.
        Widget reading(ShellGlyph glyph, String value) => BarFlex(
              spacing: 4,
              verticalSpacing: 1,
              children: [
                ShellIcon(glyph, size: 11, color: theme.foreground),
                BarText(value, style: style),
              ],
            );

        return BarButton(
          active: isPopupOpen,
          onTapDown: (_) => _togglePopup(context),
          child: BarFlex(
            spacing: 8,
            verticalSpacing: 6,
            children: [
              reading(ShellGlyph.microchip, readings.cpu),
              reading(ShellGlyph.memory, readings.memory),
              if (readings.temperature case final temperature?)
                reading(temperature.glyph, temperature.label),
            ],
          ),
        );
      },
    );
  }
}

// ---------------------------------------------------------------------------
// Popup
// ---------------------------------------------------------------------------

enum _PopupTab { cpu, memory }

/// The popup's sub-tabs are denser than the overlay's, and that density is the
/// only thing that made them a hand-rolled clone of [UnderlineTab].
const double _kTabIconSize = 11;
const EdgeInsets _kTabPadding =
    EdgeInsets.symmetric(horizontal: 10, vertical: 8);

class _SystemMonitorPopup extends StatefulWidget {
  const _SystemMonitorPopup({required this.store});

  final SystemStatsStore store;

  @override
  State<_SystemMonitorPopup> createState() => _SystemMonitorPopupState();
}

class _SystemMonitorPopupState extends State<_SystemMonitorPopup> {
  late final SystemStatsStore _store = widget.store;
  _PopupTab _tab = _PopupTab.cpu;

  /// The process walk is expensive, so the popup only pays for it while the
  /// memory tab — the only thing that shows processes — is actually on screen.
  bool _holdingDetail = false;

  @override
  void dispose() {
    _releaseDetail();
    super.dispose();
  }

  void _selectTab(_PopupTab tab) {
    setState(() => _tab = tab);
    if (tab == _PopupTab.memory) {
      if (!_holdingDetail) {
        _holdingDetail = true;
        _store.acquireDetail();
      }
    } else {
      _releaseDetail();
    }
  }

  void _releaseDetail() {
    if (!_holdingDetail) return;
    _holdingDetail = false;
    _store.releaseDetail();
  }

  @override
  Widget build(BuildContext context) {
    final theme = ThemeScope.of(context);

    return Directionality(
      textDirection: TextDirection.ltr,
      child: DefaultTextStyle(
        style: TextStyle(color: theme.popupForeground, fontSize: 12),
        child: PopupCard(
          // Clipped by default, and it earns it here: no padding, and the
          // tab bar, the divider and the charts all paint to their own edges.
          child: ListenableBuilder(
            listenable: _store,
            builder: (context, _) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _buildTabBar(theme),
                Container(height: 1, color: theme.divider),
                Expanded(
                  child: _tab == _PopupTab.cpu
                      ? _buildCpuTab(theme)
                      : _buildMemoryTab(theme),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildTabBar(ThemeConfig theme) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Row(
        children: [
          UnderlineTab(
            icon: ShellGlyph.gauge,
            label: 'CPU',
            selected: _tab == _PopupTab.cpu,
            iconSize: _kTabIconSize,
            fontSize: ShellFontSizes.secondary,
            padding: _kTabPadding,
            onTap: () => _selectTab(_PopupTab.cpu),
          ),
          const SizedBox(width: 4),
          UnderlineTab(
            icon: ShellGlyph.server,
            label: 'Memory',
            selected: _tab == _PopupTab.memory,
            iconSize: _kTabIconSize,
            fontSize: ShellFontSizes.secondary,
            padding: _kTabPadding,
            onTap: () => _selectTab(_PopupTab.memory),
          ),
        ],
      ),
    );
  }

  Widget _buildCpuTab(ThemeConfig theme) {
    final cores = _store.cores;
    if (cores.isEmpty) {
      return Center(
        child: Text('No CPU data',
            style:
                TextStyle(color: theme.popupForeground.withValues(alpha: 0.5))),
      );
    }

    final tempC = _store.temperatureCelsius;

    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      children: [
        if (tempC != null) ...[
          Row(
            children: [
              ShellIcon(temperatureIcon(tempC),
                  size: 11,
                  color: theme.popupForeground.withValues(alpha: 0.7)),
              const SizedBox(width: 6),
              Text('Temperature',
                  style: TextStyle(
                      color: theme.popupForeground.withValues(alpha: 0.7),
                      fontSize: 11)),
              const Spacer(),
              Text(formatTemperature(tempC, _store.config.tempUnit),
                  style: TextStyle(color: theme.popupForeground, fontSize: 12)),
            ],
          ),
          const SizedBox(height: 8),
          Container(height: 1, color: theme.divider),
          const SizedBox(height: 8),
        ],
        for (final core in cores) _buildCoreRow(core, theme),
      ],
    );
  }

  Widget _buildCoreRow(CoreUsage core, ThemeConfig theme) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          SizedBox(
            width: 40,
            child: Text(
              'CPU${core.index}',
              style: TextStyle(
                  color: theme.popupForeground.withValues(alpha: 0.7),
                  fontSize: 11),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: UsageBar(
              value: core.percent / 100,
              fillColor: theme.accent,
              trackColor: theme.sliderTrack,
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(
            width: 36,
            child: Text(
              '${core.percent.round()}%',
              textAlign: TextAlign.right,
              style: TextStyle(color: theme.popupForeground, fontSize: 12),
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(
            width: 64,
            child: Text(
              formatUptime(core.busyTime),
              textAlign: TextAlign.right,
              style: TextStyle(
                  color: theme.popupForeground.withValues(alpha: 0.59),
                  fontSize: 11),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMemoryTab(ThemeConfig theme) {
    final memory = _store.memory;
    final processes = _store.processes.where((p) => p.rssKb > 0).toList()
      ..sort((a, b) => b.rssKb.compareTo(a.rssKb));
    final top = processes.take(20).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
          child: Row(
            children: [
              ShellIcon(ShellGlyph.memory,
                  size: 11,
                  color: theme.popupForeground.withValues(alpha: 0.7)),
              const SizedBox(width: 6),
              Text('System Memory',
                  style: TextStyle(
                      color: theme.popupForeground.withValues(alpha: 0.7),
                      fontSize: 11)),
              const Spacer(),
              Text(
                  '${formatBytesKb(memory.usedKb)} / '
                  '${formatBytesKb(memory.totalKb)}',
                  style: TextStyle(color: theme.popupForeground, fontSize: 12)),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 2, 12, 6),
          child: UsageBar(
            value: memory.usedFraction,
            fillColor: theme.accent,
            trackColor: theme.sliderTrack,
            height: 4,
          ),
        ),
        Container(height: 1, color: theme.divider),
        Expanded(
          child: top.isEmpty
              ? Center(
                  child: Text('Loading...',
                      style: TextStyle(
                          color: theme.popupForeground.withValues(alpha: 0.5))))
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
                  itemCount: top.length,
                  itemBuilder: (context, i) => _buildProcessRow(
                    top[i],
                    memory.totalKb.toDouble(),
                    theme,
                  ),
                ),
        ),
      ],
    );
  }

  Widget _buildProcessRow(ProcessRow proc, double totalKb, ThemeConfig theme) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          SizedBox(
            width: 120,
            child: Text(
              proc.name,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: theme.popupForeground, fontSize: 12),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: UsageBar(
              // Against total RAM, not against the largest process: normalising
              // to the biggest row makes whatever is at the top always look
              // like it has eaten the machine.
              value: totalKb > 0 ? proc.rssKb / totalKb : 0,
              fillColor: theme.accent,
              trackColor: theme.sliderTrack,
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(
            width: 56,
            child: Text(
              formatBytesKb(proc.rssKb),
              textAlign: TextAlign.right,
              style: TextStyle(
                  color: theme.popupForeground.withValues(alpha: 0.78),
                  fontSize: 11),
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Module registration
// ---------------------------------------------------------------------------

final Module systemMonitorModule = Module.simple<SystemMonitorConfig>(
  configKey: 'system_monitor',
  fromMap: (map) {
    final config = SystemMonitorConfig.fromMap(map);
    // The store, not the widget, owns the config: the overlay's Monitor tab
    // reads the same settings and must see them even when no panel carries
    // this module.
    SystemStatsStore.instance.configure(config);
    return config;
  },
  builder: (context, config) => const SystemMonitor(),
);

/// The thermometer for [celsius] in the bar and its popup.
ShellGlyph temperatureIcon(double celsius) {
  if (celsius >= 80) return ShellGlyph.temperatureHigh;
  if (celsius <= 30) return ShellGlyph.temperatureLow;
  return ShellGlyph.temperatureHalf;
}
