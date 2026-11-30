// ignore_for_file: library_private_types_in_public_api

import 'package:flutter/widgets.dart';
import 'package:moonswing/bar_button.dart';
import 'package:moonswing_core/icons/shell_glyph.dart';
import 'package:moonswing_core/icons/shell_icon.dart';
import 'package:moonswing/popup.dart';
import 'package:moonswing_core/module.dart';
import 'package:moonswing_core/popup_surface.dart';
import 'package:moonswing_core/shared_scopes.dart';
import 'package:moonswing_core/theme/theme_provider.dart';
import 'package:moonswing_core/network/network_status.dart';
export 'package:moonswing_core/network/network_status.dart';


// ---------------------------------------------------------------------------
// Bar widget
// ---------------------------------------------------------------------------

class Network extends StatefulWidget {
  const Network({super.key});

  @override
  NetworkState createState() => NetworkState();
}

class NetworkState extends State<Network> with PopupHost<Network> {
  final NetworkStatusStore _store = NetworkStatusStore.instance;

  @override
  void initState() {
    super.initState();
    _store.acquire();
  }

  @override
  void dispose() {
    _store.release();
    closePopup();
    super.dispose();
  }

  // -------------------------------------------------------------------------
  // Popup
  // -------------------------------------------------------------------------

  void _togglePopup(BuildContext context) {
    if (isPopupOpen) {
      closePopup();
      return;
    }

    openBarPopup(
      context,
      // Loose, so the popup hugs its content: on ethernet the signal-strength
      // rows are not built at all, and a tight box would reserve their height
      // anyway. The maxima are a runaway guard, not a size.
      preferredConstraints: const BoxConstraints(maxWidth: 320, maxHeight: 400),
      child: ThemeProvider(child: _NetworkPopupContent(info: _store.info)),
    );
  }

  // -------------------------------------------------------------------------
  // Bar widget
  // -------------------------------------------------------------------------

  ShellGlyph _networkIcon(NetworkInfo info) {
    switch (info.type) {
      case NetworkType.ethernet:
        return ShellGlyph.ethernet;
      case NetworkType.wifi:
      case NetworkType.none:
        return ShellGlyph.wifi;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = ThemeScope.of(context);
    // ignore: deprecated_member_use
    final dimColor = theme.foreground.withOpacity(0.4);

    return ListenableBuilder(
      listenable: _store,
      builder: (context, _) {
        final info = _store.info;
        final isNone = info.type == NetworkType.none;

        return BarButton(
          active: isPopupOpen,
          onTapDown: (_) => _togglePopup(context),
          // The name beside the glyph on a top bar. On a side bar it goes
          // under the glyph and on its side: a network's name is a word, not a
          // reading, and shrunk to the bar's depth it could not be read.
          child: BarFlex(
            spacing: 4,
            children: [
              ShellIcon(
                _networkIcon(info),
                size: 12,
                color: isNone ? dimColor : theme.foreground,
              ),
              BarRotated(
                child: Text(
                  info.name,
                  maxLines: 1,
                  softWrap: false,
                  style: TextStyle(
                    fontSize: 16,
                    color: isNone ? dimColor : theme.foreground,
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

// ---------------------------------------------------------------------------
// Bar popup
// ---------------------------------------------------------------------------

class _NetworkPopupContent extends StatelessWidget {
  const _NetworkPopupContent({required this.info});

  final NetworkInfo info;

  @override
  Widget build(BuildContext context) {
    final theme = ThemeScope.of(context);
    final fg = theme.popupForeground;

    // ignore: deprecated_member_use
    final labelStyle = TextStyle(fontSize: 11, color: fg.withOpacity(0.6));
    final valueStyle = TextStyle(fontSize: 14, color: fg);

    final ipText = info.ip.isEmpty ? '—' : '${info.ip}/${info.prefix}';

    return Directionality(
      textDirection: TextDirection.ltr,
      child: PopupCard(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('IP Address', style: labelStyle),
            const SizedBox(height: 2),
            Text(ipText, style: valueStyle),
            if (info.type == NetworkType.wifi) ...[
              const SizedBox(height: 10),
              Text('Signal Strength', style: labelStyle),
              const SizedBox(height: 2),
              Text('${info.signal}%', style: valueStyle),
            ],
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Module
// ---------------------------------------------------------------------------

final Module networkModule = Module.simple<NetworkConfig>(
  configKey: 'network',
  fromMap: (map) {
    final config = NetworkConfig.fromMap(map);
    // The store, not the widget, owns the config: polling continues across
    // widget rebuilds, and every bar instance shares the one poller.
    NetworkStatusStore.instance.configure(config);
    return config;
  },
  builder: (context, config) => const Network(),
);
