// ignore_for_file: library_private_types_in_public_api

import 'package:flutter/widgets.dart';
import 'package:moonswing_core/pulse_client.dart';
import 'package:moonswing_core/config.dart';
import 'package:moonswing_core/loading_indicator.dart';
import 'package:moonsettings/settings/audio/advanced_tab.dart';
import 'package:moonsettings/settings/audio/apps_tab.dart';
import 'package:moonsettings/settings/audio/input_tab.dart';
import 'package:moonsettings/settings/audio/output_tab.dart';
import 'package:moonsettings/settings/audio/profiles_tab.dart';
import 'package:moonsettings/settings/controls.dart';
import 'package:moonswing_core/shared_scopes.dart';
import 'package:moonswing_core/underline_tabs.dart';

// ---------------------------------------------------------------------------
// AudioSettingsPage
// ---------------------------------------------------------------------------

class AudioSettingsPage extends StatefulWidget {
  const AudioSettingsPage({super.key, this.initialTab});

  /// `output` or `input` — the route's `audioTab`. Null, or a name that is
  /// not a tab, lands on Output.
  final String? initialTab;

  @override
  _AudioSettingsPageState createState() => _AudioSettingsPageState();
}

class _AudioSettingsPageState extends State<AudioSettingsPage> {
  PulseClient? _client;
  bool _clientReady = false;
  String? _initError;
  late int _selectedTab = widget.initialTab == 'input' ? 1 : 0;

  static const _tabs = ['Output', 'Input', 'Apps', 'Profiles', 'Advanced'];

  @override
  void initState() {
    super.initState();
    _initClient();
  }

  Future<void> _initClient() async {
    try {
      final client = PulseClient();
      await client.initialize();
      if (!mounted) return;
      setState(() {
        _client = client;
        _clientReady = true;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _initError = 'PulseAudio unavailable: $e');
    }
  }

  @override
  void dispose() {
    // PulseClient is a singleton — do not dispose here.
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = ThemeScope.of(context);
    if (_initError != null) return _buildError(theme);
    if (!_clientReady) return _buildLoading(theme);
    return _buildLoaded(theme);
  }

  Widget _buildHeader(ThemeConfig theme) =>
      const SettingsPageHeader(title: 'Audio');

  Widget _buildLoading(ThemeConfig theme) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildHeader(theme),
        const Expanded(child: Center(child: LoadingIndicator(size: 22))),
      ],
    );
  }

  Widget _buildError(ThemeConfig theme) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildHeader(theme),
        Expanded(
          child: Center(
            child: Text(
              _initError!,
              style: TextStyle(
                  fontSize: 13,
                  fontFamily: theme.fontFamily,
                  color: theme.accentText),
              textAlign: TextAlign.center,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildLoaded(ThemeConfig theme) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildHeader(theme),
        // The tab strip in the page's column, its rule the column's width.
        SettingsPageColumn(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                height: 40,
                child: Row(
                  // Stretch so each tab's underline sits on the rule below
                  // the strip rather than floating at the tab's intrinsic
                  // height.
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (int i = 0; i < _tabs.length; i++)
                      UnderlineTab(
                        label: _tabs[i],
                        selected: i == _selectedTab,
                        fontSize: 13,
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        onTap: () => setState(() => _selectedTab = i),
                      ),
                  ],
                ),
              ),
              const SettingsRule(),
            ],
          ),
        ),
        Expanded(child: _buildTabContent()),
      ],
    );
  }

  Widget _buildTabContent() {
    final client = _client!;
    switch (_selectedTab) {
      case 0:
        return OutputTab(client: client);
      case 1:
        return InputTab(client: client);
      case 2:
        return AppsTab(client: client);
      case 3:
        return ProfilesTab(client: client);
      case 4:
        return const AdvancedTab();
      default:
        return const SizedBox.shrink();
    }
  }
}
