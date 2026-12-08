// Shell › Calendar: the month grid, and every calendar beside it — each linked
// Google account's, each CalDAV server's, and the ones read from a file.
//
// The sign-in itself is Settings › Accounts, which is the one place a sign-in
// runs; what the shell *does* with an account is ordinary `[google]` and
// `[caldav]` config, and it lives here with the rest of the calendar so it is
// all in one place — one section per linked account, each listing that
// account's calendars. A calendar file has no account at all, so adding one
// is here too.
//
// A Google calendar and a calendar file each carry two switches, one per
// thing the shell does with a calendar: draw it on the Calendar tab, and put
// its meetings on the todo board ([CalendarUseToggles]).

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import 'package:moonswing_core/accounts/accounts_scope.dart';
import 'package:moonswing_core/caldav/caldav_account_store.dart';
import 'package:caldav/caldav_client.dart';
import 'package:moonswing_core/caldav/caldav_config.dart';
import 'package:moonswing_core/calendar_files/calendar_file_config.dart';
import 'package:moonswing_core/calendar_files/calendar_file_import.dart';
import 'package:moonswing_core/calendar_files/calendar_file_reader.dart';
import 'package:moonswing_core/config_store.dart';
import 'package:moonswing_core/google/google_account_store.dart';
import 'package:moonswing_core/google/google_api.dart';
import 'package:moonswing_core/google/google_calendar_store.dart';
import 'package:moonswing_core/google/google_config.dart';
import 'package:moonswing_core/icons/shell_glyph.dart';
import 'package:moonswing_core/icons/shell_icon.dart';
import 'package:moonswing_core/shared_scopes.dart';
import 'package:moonswing_core/theme/tokens.dart';
import 'package:moonsettings/file_picker/file_picker.dart';
import 'package:moonsettings/settings/controls.dart';
import 'package:moonsettings/settings/settings_catalog.dart';
import 'package:moonsettings/settings/settings_highlight.dart';

/// The Calendar category: the month grid's own settings, then Google's, then
/// CalDAV's, then the calendar files.
class CalendarSection extends StatelessWidget {
  const CalendarSection({
    super.key,
    required this.store,
    GoogleAccountStore? account,
    GoogleCalendarStore? calendar,
    CalDavAccountStore? caldav,
    this.pickCalendarFile,
    this.importCalendarFile,
  }) : _account = account,
       _calendar = calendar,
       _caldav = caldav;

  /// Injected by widget tests: see [CalendarFileSettings].
  final CalendarFilePicker? pickCalendarFile;
  final CalendarFileImporter? importCalendarFile;

  final ConfigStore store;

  /// Injected by widget tests, so nothing here touches the network. Null reads
  /// the [AccountsScope].
  final GoogleAccountStore? _account;
  final GoogleCalendarStore? _calendar;
  final CalDavAccountStore? _caldav;

  @override
  Widget build(BuildContext context) {
    return SliverMainAxisGroup(
      slivers: [
        SliverSettingsSection(
          label: 'Calendar',
          children: [
            SettingsRow.field(
              SettingsCatalog.calendarWeekStart,
              // Subscribed per key rather than under a page-level
              // `ListenableBuilder`: [ConfigStore] notifies on every keystroke
              // anywhere in the settings UI. See [ConfigValue].
              control: ConfigValue<String>(
                store: store,
                path: const ['calendar', 'week_start'],
                fallback: 'sunday',
                builder: (context, value) => SettingsChoice<String>(
                  options: const ['sunday', 'monday'],
                  value: value!,
                  onChanged: (v) => store.set(['calendar', 'week_start'], v),
                ),
              ),
            ),
          ],
        ),
        const SliverSettingsSectionGap(),
        GoogleCalendarSettings(
          config: store,
          account: _account,
          calendar: _calendar,
        ),
        const SliverSettingsSectionGap(),
        CalDavCalendarSettings(config: store, accounts: _caldav),
        const SliverSettingsSectionGap(),
        CalendarFileSettings(
          config: store,
          pickFile: pickCalendarFile,
          importFile: importCalendarFile,
        ),
      ],
    );
  }
}

/// What both switches of a calendar mean, behind each section's info tip.
const String _kUsesInfo =
    'Calendar draws the events on the Calendar tab. Todo puts each timed '
    "event today on the todo board as a card with its join link, which moves "
    'from Todo to In Progress to Finished as the meeting comes and goes. '
    'The two are chosen apart.';

/// A calendar's two switches: whether the Calendar tab shows it, and whether
/// the todo board takes its meetings. Each is its own choice, so a calendar
/// can be on either, both or neither.
class CalendarUseToggles extends StatelessWidget {
  const CalendarUseToggles({
    super.key,
    required this.shown,
    required this.todo,
    required this.onShown,
    required this.onTodo,
  });

  final bool shown;
  final bool todo;
  final ValueChanged<bool> onShown;
  final ValueChanged<bool> onTodo;

  @override
  Widget build(BuildContext context) {
    final theme = ThemeScope.of(context);
    Widget caption(String text) => Text(
      text,
      style: TextStyle(
        fontSize: ShellFontSizes.secondary,
        fontFamily: theme.fontFamily,
        color: theme.popupForeground.withValues(alpha: 0.6),
      ),
    );
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        caption('Calendar'),
        const SizedBox(width: 6),
        SettingsToggle(value: shown, onChanged: onShown),
        const SizedBox(width: 16),
        caption('Todo'),
        const SizedBox(width: 6),
        SettingsToggle(value: todo, onChanged: onTodo),
      ],
    );
  }
}

/// Every linked Google account's calendars, one section each, and what the
/// shell uses them for. A sliver.
///
/// Signed out, it says where the sign-in is and links there.
class GoogleCalendarSettings extends StatefulWidget {
  const GoogleCalendarSettings({
    super.key,
    required this.config,
    GoogleAccountStore? account,
    GoogleCalendarStore? calendar,
  }) : _account = account,
       _calendar = calendar;

  final ConfigStore config;
  final GoogleAccountStore? _account;
  final GoogleCalendarStore? _calendar;

  @override
  State<GoogleCalendarSettings> createState() => _GoogleCalendarSettingsState();
}

class _GoogleCalendarSettingsState extends State<GoogleCalendarSettings> {
  late final GoogleAccountStore _account =
      widget._account ?? AccountsScope.googleOf(context);
  late final GoogleCalendarStore _calendar =
      widget._calendar ?? AccountsScope.googleCalendarOf(context);

  String _accountIds = '';

  @override
  void initState() {
    super.initState();
    _account.load();
    _account.addListener(_onAccount);
    _accountIds = _ids();
    if (_account.signedIn) _calendar.loadCalendars();
  }

  String _ids() => _account.accounts.map((a) => a.id).join('\n');

  /// The calendar lists are read when the page opens signed in, and again the
  /// moment an account is linked or unlinked while it is open.
  void _onAccount() {
    final ids = _ids();
    if (ids == _accountIds) return;
    _accountIds = ids;
    if (_account.signedIn) _calendar.loadCalendars();
  }

  @override
  void dispose() {
    _account.removeListener(_onAccount);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _account,
      builder: (context, _) {
        if (!_account.signedIn) return const _GoogleSignedOutSection();
        return SliverMainAxisGroup(
          slivers: [
            _GoogleCalendarsSections(
              account: _account,
              calendar: _calendar,
              config: widget.config,
            ),
            _GoogleOptionsSection(config: widget.config),
          ],
        );
      },
    );
  }
}

/// No account linked: what would be here, and the way to the sign-in.
class _GoogleSignedOutSection extends StatelessWidget {
  const _GoogleSignedOutSection();

  @override
  Widget build(BuildContext context) {
    return SliverSettingsSection(
      label: 'Google Calendar',
      info: SettingsCatalog.googleCalendars.description,
      children: [
        const SettingsHint(
          'Link a Google account to choose, calendar by calendar, which show '
          'their events here and which put their meetings on the todo board.',
        ),
        const SizedBox(height: 8),
        Align(
          alignment: Alignment.centerLeft,
          child: SettingsActionButton(
            label: 'Link an account in Accounts',
            icon: ShellGlyph.userPlus,
            compact: true,
            onTap: () => openSettingsAt(context, SettingsCatalog.googleAccount),
          ),
        ),
      ],
    );
  }
}

/// Which calendars are read and what each is for, one section per linked
/// account.
class _GoogleCalendarsSections extends StatelessWidget {
  const _GoogleCalendarsSections({
    required this.account,
    required this.calendar,
    required this.config,
  });

  final GoogleAccountStore account;
  final GoogleCalendarStore calendar;
  final ConfigStore config;

  GoogleConfig _google() =>
      GoogleConfig.fromMap(config.get<Map<String, dynamic>>(['google']));

  /// Every account's own calendar, by id — its list's primary, or its address
  /// while the list is unread.
  List<String> _primaries() => [
    for (final a in account.accounts)
      calendar
              .calendarsOf(a.id)
              .where((c) => c.primary)
              .map((c) => c.id)
              .firstOrNull ??
          a.email,
  ]..removeWhere((id) => id.isEmpty);

  /// What is in effect for [c]: on a list, with that list's use switched on.
  ({bool shown, bool todo}) _useOf(GoogleCalendar c) {
    final google = _google();
    return (
      shown: isCalendarSelected(
        google.shownCalendars,
        id: c.id,
        primary: c.primary,
      ),
      todo: isCalendarSelected(
        google.syncedCalendars,
        id: c.id,
        primary: c.primary,
      ),
    );
  }

  void _setShown(GoogleCalendar c, bool on) {
    final google = _google();
    final next = toggleCalendarUse(
      google.calendars,
      enabled: google.showInCalendar,
      id: c.id,
      primary: c.primary,
      on: on,
      primaries: _primaries(),
    );
    // The board's list reads as this one until it is written down, and this
    // one is about to change: say what the board had first.
    if (config.get<List<dynamic>>(['google', 'todo_calendars']) == null) {
      config.set(['google', 'todo_calendars'], google.todoCalendars);
    }
    config.set(['google', 'calendars'], next.selected);
    if (next.enabled != google.showInCalendar) {
      config.set(['google', 'show_in_calendar'], next.enabled);
    }
  }

  void _setTodo(GoogleCalendar c, bool on) {
    final google = _google();
    final next = toggleCalendarUse(
      google.todoCalendars,
      enabled: google.todoSync,
      id: c.id,
      primary: c.primary,
      on: on,
      primaries: _primaries(),
    );
    config.set(['google', 'todo_calendars'], next.selected);
    if (next.enabled != google.todoSync) {
      config.set(['google', 'todo_sync'], next.enabled);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: calendar,
      builder: (context, _) => SliverMainAxisGroup(
        slivers: [
          for (final a in account.accounts) ...[
            SliverSettingsSection(
              label: a.email.isEmpty ? 'Google calendars' : a.email,
              info: _kUsesInfo,
              trailing: SettingsRescanButton(
                label: 'Reload',
                onTap: calendar.loadCalendars,
              ),
              children: _accountRows(a),
            ),
            const SliverSettingsSectionGap(),
          ],
        ],
      ),
    );
  }

  List<Widget> _accountRows(GoogleAccount a) {
    final calendars = calendar.calendarsOf(a.id);
    final error = calendar.calendarsErrorOf(a.id);
    return [
      if (error.isNotEmpty)
        SettingsBanner(
          title: 'Could not read the calendars of ${a.label}',
          message: error,
          action: SettingsActionButton(
            label: 'Retry',
            compact: true,
            onTap: calendar.loadCalendars,
          ),
        )
      else if (!calendar.hasCalendarsOf(a.id))
        const SettingsHint('Reading your calendars…'),
      for (final c in calendars)
        SettingsRow(
          label: c.primary ? '${c.summary} (primary)' : c.summary,
          // Per row and on its own two bools, not on the section:
          // ConfigStore notifies on every keystroke anywhere in settings.
          control: StoreSelector<({bool shown, bool todo})>(
            listenable: config,
            selector: () => _useOf(c),
            builder: (context, use) => CalendarUseToggles(
              shown: use.shown,
              todo: use.todo,
              onShown: (v) => _setShown(c, v),
              onTodo: (v) => _setTodo(c, v),
            ),
          ),
        ),
    ];
  }
}

/// How often the accounts' calendars are read. What each calendar is used
/// for is its own row's two switches.
class _GoogleOptionsSection extends StatelessWidget {
  const _GoogleOptionsSection({required this.config});

  final ConfigStore config;

  @override
  Widget build(BuildContext context) {
    return SliverSettingsSection(
      label: 'Google Calendar',
      children: [
        SettingsRow.field(
          SettingsCatalog.googleRefreshMinutes,
          control: ConfigValue<num>(
            store: config,
            path: const ['google', 'refresh_minutes'],
            fallback: 5,
            builder: (context, value) => SettingsNumberField(
              value: value!,
              isInt: true,
              onChanged: (v) => config.set(
                ['google', 'refresh_minutes'],
                v.toInt().clamp(
                  GoogleConfig.minRefreshMinutes,
                  GoogleConfig.maxRefreshMinutes,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Every CalDAV account's calendars, one section each, and whether they are
/// shown. A sliver.
///
/// Signed out, it says where the sign-in is and links there.
class CalDavCalendarSettings extends StatefulWidget {
  const CalDavCalendarSettings({
    super.key,
    required this.config,
    CalDavAccountStore? accounts,
  }) : _accounts = accounts;

  final ConfigStore config;
  final CalDavAccountStore? _accounts;

  @override
  State<CalDavCalendarSettings> createState() => _CalDavCalendarSettingsState();
}

class _CalDavCalendarSettingsState extends State<CalDavCalendarSettings> {
  late final CalDavAccountStore _accounts =
      widget._accounts ?? AccountsScope.caldavOf(context);

  @override
  void initState() {
    super.initState();
    // The calendars are looked for again as the page opens, as Google's are:
    // one made on the server since shows up here, and an account kept by a
    // build that only looked for task lists finds its calendars of events.
    _accounts.load().then((_) {
      if (mounted && _accounts.signedIn) _accounts.refreshAll();
    });
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _accounts,
      builder: (context, _) {
        if (!_accounts.signedIn) return const _CalDavSignedOutSection();
        return SliverMainAxisGroup(
          slivers: [
            for (final a in _accounts.accounts) ...[
              SliverSettingsSection(
                label: a.label,
                info: SettingsCatalog.caldavCalendars.description,
                trailing: SettingsRescanButton(
                  label: 'Reload',
                  onTap: () => _accounts.refresh(a.id),
                ),
                children: _accountRows(a),
              ),
              const SliverSettingsSectionGap(),
            ],
            _CalDavUseSection(config: widget.config),
          ],
        );
      },
    );
  }

  List<String> _selected() => CalDavConfig.fromMap(
    widget.config.get<Map<String, dynamic>>(['caldav']),
  ).calendars;

  void _toggle(CalDavCollection c, bool on) {
    final url = c.url.toString();
    final next = [..._selected()]..remove(url);
    if (on) next.add(url);
    widget.config.set(['caldav', 'calendars'], next);
  }

  List<Widget> _accountRows(CalDavAccount a) {
    final calendars = a.eventCalendars;
    final error = _accounts.errorOf(a.id);
    return [
      if (error.isNotEmpty)
        SettingsBanner(
          title: 'Could not read the calendars of ${a.label}',
          message: error,
          action: SettingsActionButton(
            label: 'Retry',
            compact: true,
            onTap: () => _accounts.refresh(a.id),
          ),
        )
      else if (calendars.isEmpty)
        SettingsHint(
          _accounts.refreshing(a.id)
              ? 'Reading your calendars…'
              : 'No calendars of events on this account.',
        ),
      for (final c in calendars)
        SettingsRow(
          label: c.name,
          // Per row and on a bool, not on the section: ConfigStore notifies
          // on every keystroke anywhere in settings.
          control: StoreSelector<bool>(
            listenable: widget.config,
            selector: () => _selected().contains(c.url.toString()),
            builder: (context, on) =>
                SettingsToggle(value: on, onChanged: (v) => _toggle(c, v)),
          ),
        ),
    ];
  }
}

/// No CalDAV account: what would be here, and the way to the sign-in.
class _CalDavSignedOutSection extends StatelessWidget {
  const _CalDavSignedOutSection();

  @override
  Widget build(BuildContext context) {
    return SliverSettingsSection(
      label: 'CalDAV calendars',
      info: SettingsCatalog.caldavCalendars.description,
      children: [
        const SettingsHint(
          'Add a CalDAV server — Nextcloud, Radicale, Fastmail, iCloud and '
          'others — to show its calendars here.',
        ),
        const SizedBox(height: 8),
        Align(
          alignment: Alignment.centerLeft,
          child: SettingsActionButton(
            label: 'Add a server in Accounts',
            icon: ShellGlyph.userPlus,
            compact: true,
            onTap: () => openSettingsAt(context, SettingsCatalog.caldavAccount),
          ),
        ),
      ],
    );
  }
}

/// Whether the CalDAV calendars are shown, and how often they are re-read.
class _CalDavUseSection extends StatelessWidget {
  const _CalDavUseSection({required this.config});

  final ConfigStore config;

  @override
  Widget build(BuildContext context) {
    return SliverSettingsSection(
      label: 'Use CalDAV calendars for',
      children: [
        SettingsRow.field(
          SettingsCatalog.caldavShowInCalendar,
          info: SettingsCatalog.caldavShowInCalendar.description,
          control: ConfigValue<bool>(
            store: config,
            path: const ['caldav', 'show_in_calendar'],
            fallback: true,
            builder: (context, value) => SettingsToggle(
              value: value!,
              onChanged: (v) => config.set(['caldav', 'show_in_calendar'], v),
            ),
          ),
        ),
        SettingsRow.field(
          SettingsCatalog.caldavRefreshMinutes,
          control: ConfigValue<num>(
            store: config,
            path: const ['caldav', 'refresh_minutes'],
            fallback: 5,
            builder: (context, value) => SettingsNumberField(
              value: value!,
              isInt: true,
              onChanged: (v) => config.set(
                ['caldav', 'refresh_minutes'],
                v.toInt().clamp(
                  CalDavConfig.minRefreshMinutes,
                  CalDavConfig.maxRefreshMinutes,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Calendar files
// ---------------------------------------------------------------------------

/// Picks one file to add as a calendar. Injected by tests.
typedef CalendarFilePicker = Future<String?> Function(BuildContext context);

/// Reads a picked file as a calendar and keeps a copy
/// (`calendar_file_import.dart`). Injected by tests.
typedef CalendarFileImporter =
    Future<ImportedCalendarFile> Function(CalendarFileImportRequest request);

/// The files a calendar is exported as.
const FilePickerFilter kCalendarFileFilter = FilePickerFilter(
  label: 'Calendar files',
  extensions: {'.ics', '.ical', '.icalendar', '.ifb', '.vcs', '.csv'},
);

Future<String?> _pickCalendarFile(BuildContext context) async {
  final paths = await showFilePicker(
    context,
    // What a file is is read from its contents, so "All files" is a real
    // choice here and not an escape hatch.
    filters: const [kCalendarFileFilter, FilePickerFilter.all],
    allowMultiple: false,
  );
  return paths == null || paths.isEmpty ? null : paths.first;
}

/// Off the UI isolate: an export with years in it is megabytes to parse.
Future<ImportedCalendarFile> _importInBackground(
  CalendarFileImportRequest request,
) => compute(importCalendarFile, request);

/// `[[calendar.files]]`: the calendars read from a file, with no account
/// behind them. A sliver.
///
/// Adding one copies the picked file into the shell's own data directory, so
/// it outlives the download it came from; the row then names it, switches it
/// on for the Calendar tab and the todo board, and can replace its contents
/// with a newer export.
class CalendarFileSettings extends StatefulWidget {
  const CalendarFileSettings({
    super.key,
    required this.config,
    this.pickFile,
    this.importFile,
  });

  final ConfigStore config;
  final CalendarFilePicker? pickFile;
  final CalendarFileImporter? importFile;

  @override
  State<CalendarFileSettings> createState() => _CalendarFileSettingsState();
}

class _CalendarFileSettingsState extends State<CalendarFileSettings> {
  ConfigStore get _config => widget.config;

  bool _importing = false;
  String _error = '';

  /// A copy, to edit and write back.
  List<CalendarFileConfig> _files() => [
    ...CalendarFileConfig.parseList(
      _config.get<List<dynamic>>(['calendar', 'files']),
    ),
  ];

  void _write(List<CalendarFileConfig> files) {
    if (files.isEmpty) {
      _config.remove(['calendar', 'files']);
    } else {
      _config.set(['calendar', 'files'], [for (final f in files) f.toMap()]);
    }
  }

  void _update(
    int index,
    CalendarFileConfig Function(CalendarFileConfig) edit,
  ) {
    final files = _files();
    if (index < 0 || index >= files.length) return;
    files[index] = edit(files[index]);
    _write(files);
  }

  /// Picks a file and takes it in: as a new calendar, or — with [replacing] —
  /// as the new contents of the one at that index.
  Future<void> _import({int? replacing}) async {
    if (_importing) return;
    final picked = await (widget.pickFile ?? _pickCalendarFile)(context);
    if (picked == null || !mounted) return;
    final before = _files();
    final old = replacing == null || replacing >= before.length
        ? null
        : before[replacing];
    setState(() {
      _importing = true;
      _error = '';
    });
    try {
      final imported = await (widget.importFile ?? _importInBackground)(
        CalendarFileImportRequest(
          source: picked,
          directory: calendarFilesDirectory(),
          replacing: old?.resolvedPath,
        ),
      );
      if (!mounted) return;
      // Read again: the list may have been edited while the file was read.
      final files = _files();
      final at = old == null ? -1 : files.indexWhere((f) => f.id == old.id);
      if (at >= 0) {
        files[at] = files[at].copyWith(path: imported.path);
      } else {
        final taken = {for (final f in files) f.color};
        files.add(
          CalendarFileConfig(
            path: imported.path,
            name: imported.suggestedName,
            color:
                imported.color ??
                kCalendarFileColors.firstWhere(
                  (c) => !taken.contains(c),
                  orElse: () =>
                      kCalendarFileColors[files.length %
                          kCalendarFileColors.length],
                ),
          ),
        );
      }
      _write(files);
    } on CalendarFileException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (e) {
      if (mounted) setState(() => _error = 'Could not read the file');
      debugPrint('calendar files: import failed: $e');
    } finally {
      if (mounted) setState(() => _importing = false);
    }
  }

  void _remove(int index) {
    final files = _files();
    if (index < 0 || index >= files.length) return;
    final removed = files.removeAt(index);
    _write(files);
    // The copy an import made goes with its entry; a file the entry merely
    // pointed at is the user's own.
    deleteImportedCalendarFile(removed.resolvedPath);
  }

  String _signature() => [
    for (final f in _files())
      '${f.path}\u0000${f.name}\u0000${f.color}\u0000'
          '${f.showInCalendar}\u0000${f.todoSync}',
  ].join('\n');

  @override
  Widget build(BuildContext context) {
    return SliverSettingsSection(
      label: 'Calendar files',
      info: '${SettingsCatalog.calendarFiles.description} $_kUsesInfo',
      children: [
        if (_error.isNotEmpty) ...[
          SettingsBanner(title: 'Could not add that file', message: _error),
          const SizedBox(height: 8),
        ],
        // On the list's own signature, not under a page-level builder:
        // ConfigStore notifies on every keystroke anywhere in settings.
        StoreSelector<String>(
          listenable: _config,
          selector: _signature,
          builder: (context, _) {
            final files = _files();
            return SettingsList(
              itemCount: files.length,
              emptyText:
                  'No calendar files yet. Add an .ics or CSV export to show '
                  'a calendar without linking an account.',
              handleOnly: true,
              removeTooltip: 'Remove calendar',
              itemKey: (i) => ValueKey(files[i].path),
              onRemove: _remove,
              onReorder: (from, to) => _write(reorderedList(files, from, to)),
              iconBuilder: (context, i) => _CalendarFileSwatch(file: files[i]),
              itemBuilder: (context, i) => _CalendarFileRow(
                file: files[i],
                onName: (name) => _update(
                  i,
                  (f) => CalendarFileConfig(
                    path: f.path,
                    name: name.trim().isEmpty ? null : name.trim(),
                    color: f.color,
                    showInCalendar: f.showInCalendar,
                    todoSync: f.todoSync,
                  ),
                ),
                onShown: (v) =>
                    _update(i, (f) => f.copyWith(showInCalendar: v)),
                onTodo: (v) => _update(i, (f) => f.copyWith(todoSync: v)),
              ),
              trailingBuilder: (context, i) => SettingsIconButton(
                icon: ShellGlyph.upload,
                tooltip: 'Replace with a newer file',
                onTap: () => unawaited(_import(replacing: i)),
              ),
              adder: SettingsListAddRow(
                label: _importing
                    ? 'Reading the file…'
                    : 'Add a calendar file…',
                onTap: () => unawaited(_import()),
              ),
            );
          },
        ),
      ],
    );
  }
}

/// The colour a file's events are drawn in — or, for a file that is not
/// there, the warning that says so.
class _CalendarFileSwatch extends StatelessWidget {
  const _CalendarFileSwatch({required this.file});

  final CalendarFileConfig file;

  @override
  Widget build(BuildContext context) {
    final theme = ThemeScope.of(context);
    final path = file.resolvedPath;
    if (!File(path).existsSync()) {
      return SettingsTooltip(
        message: 'File not found: $path',
        child: const ShellIcon(
          ShellGlyph.warning,
          size: 12,
          color: kWarningColor,
        ),
      );
    }
    final hex = file.color;
    return Container(
      width: 10,
      height: 10,
      decoration: BoxDecoration(
        color: hex == null
            ? theme.accent
            : Color(0xFF000000 | int.parse(hex.substring(1), radix: 16)),
        shape: BoxShape.circle,
      ),
    );
  }
}

/// One calendar file: its name, to edit, and its two switches.
class _CalendarFileRow extends StatelessWidget {
  const _CalendarFileRow({
    required this.file,
    required this.onName,
    required this.onShown,
    required this.onTodo,
  });

  final CalendarFileConfig file;
  final ValueChanged<String> onName;
  final ValueChanged<bool> onShown;
  final ValueChanged<bool> onTodo;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: SettingsCommitField(
            initial: file.label,
            onCommitted: onName,
            hint: 'Name',
          ),
        ),
        const SizedBox(width: 12),
        CalendarUseToggles(
          shown: file.showInCalendar,
          todo: file.todoSync,
          onShown: onShown,
          onTodo: onTodo,
        ),
        const SizedBox(width: 4),
      ],
    );
  }
}
