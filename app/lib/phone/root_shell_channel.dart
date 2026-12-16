import 'package:flutter/services.dart';

Map<Object?, Object?> _map(Object? value) => value is Map ? value.cast<Object?, Object?>() : const {};

String? _code(Object? value) =>
    value is String && RegExp(r'^[a-zA-Z][a-zA-Z0-9_]{0,63}$').hasMatch(value) ? value : null;

int? _nonNegativeInt(Object? value) => value is int && value >= 0 ? value : null;

enum RootShellMode {
  original('ORIGINAL'),
  guarded('GUARDED'),
  full('FULL');

  const RootShellMode(this.wire);
  final String wire;

  static RootShellMode? parse(Object? value) {
    for (final mode in RootShellMode.values) {
      if (mode.wire == value) return mode;
    }
    return null;
  }
}

class RootShellCommand {
  const RootShellCommand({required this.id, required this.group, required this.program, required this.description,
    required this.safe, required this.safeAllowed, required this.fullAllowed});
  factory RootShellCommand.fromMap(Map<Object?, Object?> value) => RootShellCommand(
    id: value['id'] as String? ?? value['name'] as String? ?? '', group: value['group'] as String? ?? '',
    program: value['program'] as String? ?? value['name'] as String? ?? '', description: value['description'] as String? ?? value['desc'] as String? ?? '',
    safe: value['safe'] == true, safeAllowed: value['safeAllowed'] == true, fullAllowed: value['fullAllowed'] == true,
  );
  final String id;
  final String group;
  final String program;
  final String description;
  final bool safe;
  final bool safeAllowed;
  final bool fullAllowed;
}

class RootShellHistoryEntry {
  const RootShellHistoryEntry({required this.id, required this.taskId, required this.lifecycle, required this.commandId,
    required this.startedAt, this.finishedAt, this.exitCode, this.errorCode, this.timedOut = false, this.cancelled = false});
  factory RootShellHistoryEntry.fromMap(Map<Object?, Object?> value) => RootShellHistoryEntry(
    id: value['id'] as String? ?? '', taskId: value['taskId'] is int ? value['taskId'] as int : 0,
    lifecycle: value['lifecycle'] is int ? value['lifecycle'] as int : 0, commandId: value['commandId'] as String? ?? 'custom',
    startedAt: value['startedAt'] is int ? value['startedAt'] as int : 0, finishedAt: value['finishedAt'] as int?,
    exitCode: value['exitCode'] as int?, errorCode: value['errorCode'] as String?, timedOut: value['timedOut'] == true,
    cancelled: value['cancelled'] == true,
  );
  final String id;
  final int taskId;
  final int lifecycle;
  final String commandId;
  final int startedAt;
  final int? finishedAt;
  final int? exitCode;
  final String? errorCode;
  final bool timedOut;
  final bool cancelled;
}

class RootShellGroup {
  const RootShellGroup({required this.id, required this.title, this.description = ''});
  factory RootShellGroup.fromMap(Map<Object?, Object?> value) => RootShellGroup(
    id: value['id'] as String? ?? '', title: value['title'] as String? ?? '', description: value['desc'] as String? ?? '',
  );
  final String id;
  final String title;
  final String description;
}

class RootShellStatus {
  const RootShellStatus({
    this.supported = false,
    this.enabled = false,
    this.effective = false,
    this.mode = RootShellMode.original,
    this.phoneControlEnabled = false,
    this.rootAvailable = false,
    this.reasonCode,
    this.limits = const {},
    this.catalog = const [],
    this.groups = const [],
    this.history = const [],
    this.safeCommands = const {},
    this.fullCommands = const {},
    this.sdcardAccessEnabled = false,
  });

  const RootShellStatus.unavailable(String code) : this(reasonCode: code);

  factory RootShellStatus.fromMap(Map<Object?, Object?> value) {
    if (value['v'] != 1 || value['v'] is! int || value['supported'] != true) {
      return const RootShellStatus.unavailable('invalidResponse');
    }
    final mode = RootShellMode.parse(value['mode']);
    if (mode == null || value['enabled'] is! bool || value['effective'] is! bool) {
      return const RootShellStatus.unavailable('invalidResponse');
    }
    final limits = _map(value['limits']);
    final catalog = value['catalog'] is List
        ? (value['catalog'] as List).whereType<Map>().map((item) => RootShellCommand.fromMap(item.cast<Object?, Object?>())).toList()
        : const <RootShellCommand>[];
    final history = value['history'] is List ? (value['history'] as List).whereType<Map>().map((item) => RootShellHistoryEntry.fromMap(item.cast<Object?, Object?>())).toList() : const <RootShellHistoryEntry>[];
    final safeCommands = value['safeCommands'] is List ? (value['safeCommands'] as List).whereType<String>().toSet() : const <String>{};
    final fullCommands = value['fullCommands'] is List ? (value['fullCommands'] as List).whereType<String>().toSet() : const <String>{};
    final groups = value['groups'] is List
        ? (value['groups'] as List).whereType<Map>().map((item) => RootShellGroup.fromMap(item.cast<Object?, Object?>())).toList()
        : const <RootShellGroup>[];
    return RootShellStatus(
      supported: true,
      enabled: value['enabled'] == true,
      effective: value['effective'] == true,
      mode: mode,
      phoneControlEnabled: value['phoneControlEnabled'] == true,
      rootAvailable: value['rootAvailable'] == true,
      reasonCode: _code(value['reasonCode']),
      limits: Map.unmodifiable({
        for (final key in const ['defaultTimeoutMs', 'maxTimeoutMs', 'maxCommandBytes', 'maxOutputBytes'])
          key: ?_nonNegativeInt(limits[key]),
      }),
      catalog: List.unmodifiable(catalog),
      groups: List.unmodifiable(groups),
      history: List.unmodifiable(history),
      safeCommands: Set.unmodifiable(safeCommands),
      fullCommands: Set.unmodifiable(fullCommands),
      sdcardAccessEnabled: value['sdcardAccessEnabled'] == true,
    );
  }

  final bool supported;
  final bool enabled;
  final bool effective;
  final RootShellMode mode;
  final bool phoneControlEnabled;
  final bool rootAvailable;
  final String? reasonCode;
  final Map<String, int> limits;
  final List<RootShellCommand> catalog;
  final List<RootShellGroup> groups;
  final List<RootShellHistoryEntry> history;
  final Set<String> safeCommands;
  final Set<String> fullCommands;
  final bool sdcardAccessEnabled;
}

class RootShellResult {
  const RootShellResult(this.ok, {this.errorCode});

  factory RootShellResult.fromMap(Map<Object?, Object?> value) => value['ok'] == true
      ? const RootShellResult(true)
      : RootShellResult(false, errorCode: _code(value['errorCode']) ?? 'invalidResponse');

  final bool ok;
  final String? errorCode;
}

/// Root shell setup controls only; command execution stays on the native MCP path.
class RootShellChannel {
  const RootShellChannel();

  static const _channel = MethodChannel('dsh/phone');

  Future<RootShellStatus> status() async {
    try {
      final value = await _channel.invokeMethod<Object?>('rootShellStatus');
      return value is Map
          ? RootShellStatus.fromMap(value.cast<Object?, Object?>())
          : const RootShellStatus.unavailable('invalidResponse');
    } on MissingPluginException {
      return const RootShellStatus.unavailable('nativeUnavailable');
    } on PlatformException catch (error) {
      return RootShellStatus.unavailable(_code(error.code) ?? 'invalidResponse');
    }
  }

  Future<RootShellResult> configure({required bool enabled, required RootShellMode mode}) async {
    try {
      final value = await _channel.invokeMethod<Object?>('configureRootShell', {
        'enabled': enabled,
        'mode': mode.wire,
      });
      return RootShellResult.fromMap(_map(value));
    } on MissingPluginException {
      return const RootShellResult(false, errorCode: 'nativeUnavailable');
    } on PlatformException catch (error) {
      return RootShellResult(false, errorCode: _code(error.code) ?? 'invalidResponse');
    }
  }

  Future<RootShellResult> configurePolicy({required Set<String> safeCommands, required Set<String> fullCommands,
      required bool sdcardAccessEnabled}) => _result('configureRootShellPolicy', {
    'safeCommands': safeCommands.toList()..sort(), 'fullCommands': fullCommands.toList()..sort(),
    'sdcardAccessEnabled': sdcardAccessEnabled,
  });

  Future<bool> clearHistory() async {
    try {
      return await _channel.invokeMethod<Object?>('rootShellClearHistory') == true;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  Future<RootShellResult> _result(String method, Map<String, Object?> arguments) async {
    try {
      return RootShellResult.fromMap(_map(await _channel.invokeMethod<Object?>(method, arguments)));
    } on MissingPluginException {
      return const RootShellResult(false, errorCode: 'nativeUnavailable');
    } on PlatformException catch (error) {
      return RootShellResult(false, errorCode: _code(error.code) ?? 'invalidResponse');
    }
  }

  Future<bool> stop() async {
    try {
      return await _channel.invokeMethod<Object?>('rootShellStop') == true;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }
}
