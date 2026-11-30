import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:moonswing_core/host_process.dart';
import 'package:moonswing_core/system/file_read.dart';
import 'package:moonswing_core/system/format.dart';
import 'package:moonswing/system/input_devices.dart';
import 'package:moonswing/system/proc_reader.dart';

/// A one-shot snapshot of the machine's static identity: hardware, software, and
/// the desktop environment it is running under.
///
/// Unlike [SystemStatsStore], nothing here changes over a session, so there is no
/// store, no polling and no lease. Every field is display-ready and null when its
/// source was missing or unparseable — the UI renders null as an em dash.
@immutable
class SystemInfo {
  const SystemInfo({
    this.hostname,
    this.osName,
    this.kernel,
    this.architecture,
    this.cpuModel,
    this.cpuCores,
    this.totalMemory,
    this.totalSwap,
    this.gpu,
    this.desktop,
    this.sessionType,
    this.shell,
    this.uptime,
    this.bootTime,
    this.inputDevices = const [],
  });

  final String? hostname;
  final String? osName;
  final String? kernel;
  final String? architecture;
  final String? cpuModel;
  final String? cpuCores;
  final String? totalMemory;
  final String? totalSwap;
  final String? gpu;
  final String? desktop;
  final String? sessionType;
  final String? shell;
  final String? uptime;
  final String? bootTime;

  /// What the machine can be typed on, pointed with, spoken into and seen
  /// through, in [InputDeviceKind] order. Empty rather than null when nothing was
  /// reported: a machine with no input devices is not distinguishable from a
  /// `/proc` this build could not read, and the UI renders both the same way.
  final List<InputDevice> inputDevices;
}

/// One labelled value on the System Info page. [value] is null where the
/// machine did not report it.
typedef SystemInfoRow = ({String label, String? value});

/// One titled group of [SystemInfoRow]s.
typedef SystemInfoSection = ({String title, List<SystemInfoRow> rows});

/// [info] as the System Info page lays it out: its sections, in order, each
/// with its rows in order.
///
/// The one spelling of the page's shape, read by both the page and
/// [systemInfoPlainText], so what is copied cannot drift from what is shown.
List<SystemInfoSection> systemInfoSections(SystemInfo info) => [
  (
    title: 'Hardware',
    rows: [
      (label: 'Processor', value: info.cpuModel),
      (label: 'Cores', value: info.cpuCores),
      (label: 'Memory', value: info.totalMemory),
      (label: 'Swap', value: info.totalSwap),
      (label: 'Graphics', value: info.gpu),
    ],
  ),
  (
    title: 'Input devices',
    // The kind is repeated on every row rather than heading a group of them,
    // because the page's whole shape is a label column against a value column:
    // a device whose label cell were left blank would read as a continuation
    // of the value above it. An empty list is one unreported "Devices" row.
    rows: info.inputDevices.isEmpty
        ? [(label: 'Devices', value: null)]
        : [
            for (final device in info.inputDevices)
              (label: device.kind.label, value: device.name),
          ],
  ),
  (
    title: 'Software',
    rows: [
      (label: 'Operating system', value: info.osName),
      (label: 'Kernel', value: info.kernel),
      (label: 'Architecture', value: info.architecture),
    ],
  ),
  (
    title: 'Environment',
    rows: [
      (label: 'Desktop', value: info.desktop),
      (label: 'Session', value: info.sessionType),
      (label: 'Shell', value: info.shell),
      (label: 'Hostname', value: info.hostname),
      (label: 'Uptime', value: info.uptime),
      (label: 'Booted', value: info.bootTime),
    ],
  ),
];

/// Every section of [info] as plain text, for pasting into a bug report or a
/// chat: a heading per section, one `Label: value` line per row, a blank line
/// between sections, and the page's em dash for anything not reported.
///
/// The labels are padded to one column across the whole text, so the values
/// line up wherever it is pasted in a monospaced font and read no worse where
/// it is not.
String systemInfoPlainText(SystemInfo info) {
  final sections = systemInfoSections(info);
  var width = 0;
  for (final section in sections) {
    for (final row in section.rows) {
      if (row.label.length > width) width = row.label.length;
    }
  }
  final out = StringBuffer();
  for (final (index, section) in sections.indexed) {
    if (index > 0) out.writeln();
    out.writeln(section.title);
    for (final row in section.rows) {
      out.writeln(
        '  ${'${row.label}:'.padRight(width + 1)} ${row.value ?? '—'}',
      );
    }
  }
  return out.toString();
}

/// Gathers a [SystemInfo] from `/proc`, `/etc`, the environment, and a couple of
/// best-effort shell-outs.
///
/// The roots, environment and process runner are constructor parameters — the
/// shape [ProcReader] and [DiskReader] use — so tests point them at a temp
/// directory and never touch the real machine. Every read is best-effort: a
/// missing file or a failed command leaves that field null rather than throwing.
class SystemInfoReader {
  SystemInfoReader({
    this.procRoot = '/proc',
    this.etcRoot = '/etc',
    this.sysRoot = '/sys',
    Map<String, String>? env,
    ProcReader? proc,
    InputDeviceReader? inputs,
    Future<ProcessResult> Function(String, List<String>)? runner,
  }) : _env = env ?? Platform.environment,
       _proc = proc ?? ProcReader(procRoot: procRoot),
       _inputs =
           inputs ?? InputDeviceReader(procRoot: procRoot, sysRoot: sysRoot),
       _run = runner ?? runHostProcess;

  final String procRoot;
  final String etcRoot;
  final String sysRoot;
  final Map<String, String> _env;
  final ProcReader _proc;
  final InputDeviceReader _inputs;
  final Future<ProcessResult> Function(String, List<String>) _run;

  Future<SystemInfo> read() async {
    final memory = _proc.readMemory();
    final cpu = _proc.readCpu();
    final uptimeSeconds = _proc.readUptimeSeconds();

    return SystemInfo(
      hostname: readStringOrNull('$procRoot/sys/kernel/hostname')?.trim(),
      osName: parseOsReleasePrettyName(
        readStringOrNull('$etcRoot/os-release') ?? '',
      ),
      kernel: readStringOrNull('$procRoot/sys/kernel/osrelease')?.trim(),
      architecture: await _runFirstLine('uname', const ['-m']),
      cpuModel: _proc.readCpuModel(),
      cpuCores: cpu != null && cpu.coreCount > 0 ? '${cpu.coreCount}' : null,
      totalMemory: memory.totalKb > 0 ? formatBytesKb(memory.totalKb) : null,
      totalSwap: memory.swapTotalKb > 0
          ? formatBytesKb(memory.swapTotalKb)
          : null,
      gpu: parseLspciGpu(await _runFull('lspci', const []) ?? ''),
      desktop: _envValue('XDG_CURRENT_DESKTOP'),
      sessionType: _envValue('XDG_SESSION_TYPE'),
      shell: _envValue('SHELL'),
      uptime: uptimeSeconds != null
          ? formatUptime(Duration(seconds: uptimeSeconds.round()))
          : null,
      bootTime: cpu?.bootTime != null ? _formatBootTime(cpu!.bootTime!) : null,
      inputDevices: _inputs.read(),
    );
  }

  String? _envValue(String key) {
    final value = _env[key]?.trim();
    return value == null || value.isEmpty ? null : value;
  }

  Future<String?> _runFull(String executable, List<String> args) async {
    try {
      final result = await _run(executable, args);
      if (result.exitCode != 0) return null;
      final out = result.stdout;
      return out is String ? out : null;
    } catch (_) {
      return null;
    }
  }

  Future<String?> _runFirstLine(String executable, List<String> args) async {
    final out = await _runFull(executable, args);
    if (out == null) return null;
    final line = out.trim();
    return line.isEmpty ? null : line.split('\n').first.trim();
  }
}

/// Pulls `PRETTY_NAME` out of an `/etc/os-release` file, stripping the optional
/// surrounding quotes. Returns null if the key is absent or empty.
String? parseOsReleasePrettyName(String contents) {
  for (final line in contents.split('\n')) {
    if (!line.startsWith('PRETTY_NAME=')) continue;
    var value = line.substring('PRETTY_NAME='.length).trim();
    if (value.length >= 2 &&
        ((value.startsWith('"') && value.endsWith('"')) ||
            (value.startsWith("'") && value.endsWith("'")))) {
      value = value.substring(1, value.length - 1);
    }
    return value.isEmpty ? null : value;
  }
  return null;
}

/// Picks the first display adapter out of `lspci` output — the description after
/// a "VGA compatible controller" or "3D controller" class. Returns null if no
/// such line is present.
String? parseLspciGpu(String contents) {
  for (final line in contents.split('\n')) {
    final lower = line.toLowerCase();
    if (!lower.contains('vga compatible controller') &&
        !lower.contains('3d controller') &&
        !lower.contains('display controller')) {
      continue;
    }
    // A line reads like: "01:00.0 VGA compatible controller: NVIDIA ...".
    final colon = line.indexOf(':', line.indexOf(':') + 1);
    final value = colon >= 0 ? line.substring(colon + 1).trim() : line.trim();
    if (value.isNotEmpty) return value;
  }
  return null;
}

String _formatBootTime(DateTime t) {
  String two(int n) => n.toString().padLeft(2, '0');
  return '${t.year}-${two(t.month)}-${two(t.day)} ${two(t.hour)}:${two(t.minute)}';
}
