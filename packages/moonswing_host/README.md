# moonswing_host

How a Flutter surface interfaces with the Moonswing environment. A client
written against it runs embedded in the Moonswing shell — drawn in the shell's
theme, icon pack and settings controls — or as an app of its own, drawn in the
same theme read from `~/.config/moonswing/`, without a line changed.

```dart
import 'package:moonswing_host/moonswing_host.dart';

class Hello extends StatelessWidget {
  const Hello({super.key});

  @override
  Widget build(BuildContext context) {
    final style = MoonswingStyle.of(context);
    return Row(children: [
      MoonswingIcon(MoonswingGlyph.bullhorn, color: style.accentText),
      MoonswingActionButton(
        label: 'Say hello',
        onTap: () => MoonswingHost.of(context)
            .notify(appName: 'Hello', summary: 'Hello from a client'),
      ),
    ]);
  }
}
```

Standalone:

```dart
import 'package:moonswing_host/standalone.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(MoonswingStandaloneApp(
    title: 'Hello',
    settings: MoonswingSettingsStore(moonswingConfigDirectory())..watch(),
    child: const Hello(),
  ));
}
```

Embedded, the shell puts its own host (`lib/shell_host.dart`) above the client
in a `MoonswingHostScope`. The todo board (`moonkan/`), the code dashboard
(`moonlab/`) and the system monitor (`moonmonitor/`) are its clients.

- `moonswing_host.dart` — `MoonswingHost`, `MoonswingStyle` and the tokens,
  `MoonswingGlyph`, the control specs (`MoonswingActionButton`,
  `MoonswingTextField`, `MoonswingDropdown`, …), `showMoonswingConfirm`.
- `standalone.dart` — `MoonswingStandaloneApp`, `StandaloneMoonswingHost`, the
  settings reader, the controls it draws, `postSessionNotification`,
  `hostEnvironment`.

A control, glyph or palette key a client needs is added here and to both hosts.
