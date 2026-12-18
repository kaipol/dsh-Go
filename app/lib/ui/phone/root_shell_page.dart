import 'dart:async';

import 'package:flutter/foundation.dart' show setEquals;
import 'package:flutter/material.dart';

import '../../l10n/l10n.dart';
import '../../phone/root_shell_channel.dart';
import '../shell/page_frame.dart';
import '../theme/app_icons.dart';

/// Standalone Root shell permissions; central settings routing is owned elsewhere.
class RootShellPage extends StatefulWidget {
  const RootShellPage({super.key});

  @override
  State<RootShellPage> createState() => _RootShellPageState();
}

class _RootShellPageState extends State<RootShellPage> {
  static const _channel = RootShellChannel();
  late final AppLifecycleListener _lifecycle;
  RootShellStatus _status = const RootShellStatus();
  final Set<String> _expanded = {};
  bool _loading = true;
  bool _busy = false;
  bool _showCatalog = false;
  bool _showHistory = true;
  String? _errorCode;
  Set<String>? _safeCommands;
  Set<String>? _fullCommands;
  bool? _sdcard;
  int _read = 0;
  int _operation = 0;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: () => unawaited(_refresh()));
    unawaited(_refresh());
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    final read = ++_read;
    final status = await _channel.status();
    if (!mounted || read != _read) return;
    setState(() {
      _status = status;
      _loading = false;
      if (_safeCommands != null && setEquals(_safeCommands!, status.safeCommands)) _safeCommands = null;
      if (_fullCommands != null && setEquals(_fullCommands!, status.fullCommands)) _fullCommands = null;
      if (_sdcard == status.sdcardAccessEnabled) _sdcard = null;
    });
  }

  Future<bool> _confirmEnable(RootShellMode mode) async {
    final l10n = context.l10n;
    final accepted = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.rootShellRiskTitle),
        content: Text(mode == RootShellMode.full ? l10n.rootShellRiskFull : l10n.rootShellRiskSafe),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: Text(l10n.rootShellCancel)),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(l10n.rootShellEnable)),
        ],
      ),
    );
    return accepted == true;
  }

  Future<bool> _confirmFullChange() async {
    final l10n = context.l10n;
    final accepted = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.rootShellConfirmFullTitle),
        content: Text(l10n.rootShellChangeConfirm),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: Text(l10n.rootShellCancel)),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(l10n.rootShellAllow)),
        ],
      ),
    );
    return accepted == true && mounted;
  }

  Future<void> _configure({required bool enabled, required RootShellMode mode}) async {
    if (_busy || _loading || !_status.supported) return;
    final enteringFull = mode == RootShellMode.full && _status.mode != RootShellMode.full;
    if (enteringFull && !await _confirmFullChange()) return;
    final needsConfirmation = enabled && !_status.effective && !enteringFull;
    if (needsConfirmation && !await _confirmEnable(mode)) return;
    if (!mounted) return;
    final operation = ++_operation;
    setState(() {
      _busy = true;
      _errorCode = null;
    });
    try {
      final result = await _channel.configure(enabled: enabled, mode: mode);
      if (!mounted || operation != _operation) return;
      setState(() => _errorCode = result.ok ? null : result.errorCode ?? 'invalidResponse');
      await _refresh();
    } finally {
      if (mounted && operation == _operation) setState(() => _busy = false);
    }
  }

  Future<void> _toggleEnabled(bool enabled) => _configure(
    enabled: enabled,
    mode: enabled && _status.mode == RootShellMode.original ? RootShellMode.guarded : _status.mode,
  );

  Future<void> _savePolicy({Set<String>? safe, Set<String>? full, bool? sdcard}) async {
    if (_busy || !_status.supported) return;
    final nextSafe = safe ?? _safeCommands ?? _status.safeCommands;
    final nextFull = full ?? _fullCommands ?? _status.fullCommands;
    final nextSdcard = sdcard ?? _sdcard ?? _status.sdcardAccessEnabled;
    final operation = ++_operation;
    setState(() {
      _busy = true;
      _safeCommands = Set.of(nextSafe);
      _fullCommands = Set.of(nextFull);
      _sdcard = nextSdcard;
      _errorCode = null;
    });
    try {
      final result = await _channel.configurePolicy(
        safeCommands: nextSafe,
        fullCommands: nextFull,
        sdcardAccessEnabled: nextSdcard,
      );
      if (!mounted || operation != _operation) return;
      if (!result.ok) {
        setState(() {
          _errorCode = result.errorCode ?? 'invalidResponse';
          _safeCommands = null;
          _fullCommands = null;
          _sdcard = null;
        });
      }
      await _refresh();
    } finally {
      if (mounted && operation == _operation) setState(() => _busy = false);
    }
  }

  Future<void> _toggleSdcard(bool enabled) async {
    if (enabled) {
      final l10n = context.l10n;
      final accepted = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(l10n.rootShellRiskSdcardTitle),
          content: Text(l10n.rootShellRiskSdcardBody),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: Text(l10n.rootShellCancel)),
            FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(l10n.rootShellAllow)),
          ],
        ),
      );
      if (accepted != true) return;
    }
    unawaited(_savePolicy(sdcard: enabled));
  }

  Future<void> _clearHistory() async {
    if (_busy || _status.history.isEmpty) return;
    setState(() {
      _busy = true;
      _errorCode = null;
    });
    try {
      if (!await _channel.clearHistory() && mounted) setState(() => _errorCode = 'storageFailed');
      await _refresh();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _stop() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _errorCode = null;
    });
    try {
      if (!await _channel.stop() && mounted) setState(() => _errorCode = 'stopFailed');
      await _refresh();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _error(BuildContext context, String code) {
    final l10n = context.l10n;
    return switch (code) {
      'disabled' => l10n.rootShellErrorDisabled,
      'rootUnavailable' => l10n.rootShellErrorUnavailable,
      'originalMode' => l10n.rootShellErrorOriginal,
      'storageFailed' => l10n.rootShellErrorStorage,
      'invalidArguments' => l10n.rootShellErrorInvalid,
      'nativeUnavailable' => l10n.rootShellErrorNative,
      'stopFailed' => l10n.rootShellErrorStop,
      _ => l10n.rootShellErrorCode(code),
    };
  }

  RootShellGroup _localizedGroup(BuildContext context, RootShellGroup group) {
    final l10n = context.l10n;
    final (title, desc) = switch (group.id) {
      'read' => (l10n.rootShellGroupRead, l10n.rootShellGroupReadDesc),
      'file' => (l10n.rootShellGroupFile, l10n.rootShellGroupFileDesc),
      'system' => (l10n.rootShellGroupSystem, l10n.rootShellGroupSystemDesc),
      'network' => (l10n.rootShellGroupNetwork, l10n.rootShellGroupNetworkDesc),
      'packages' => (l10n.rootShellGroupPackages, l10n.rootShellGroupPackagesDesc),
      'script' => (l10n.rootShellGroupScript, l10n.rootShellGroupScriptDesc),
      _ => (group.title, group.description),
    };
    return RootShellGroup(id: group.id, title: title, description: desc);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final canEnable = !_loading && !_busy && _status.supported && _status.rootAvailable && _status.phoneControlEnabled;
    final safe = _safeCommands ?? _status.safeCommands;
    final full = _fullCommands ?? _status.fullCommands;
    final sdcard = _sdcard ?? _status.sdcardAccessEnabled;
    return AppPage.list(
      title: l10n.rootShellTitle,
      subtitle: Text(l10n.rootShellSubtitle),
      children: [
        _notice(context, l10n.rootShellNotice),
        if (!_status.phoneControlEnabled) _notice(context, l10n.rootShellMasterOff),
        _settingsCard(context, canEnable),
        if (_status.mode != RootShellMode.original && _status.supported) ...[
          Card(
            margin: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: Column(
              children: [
                SwitchListTile(
                  title: Text(l10n.rootShellShowCatalog),
                  subtitle: Text(l10n.rootShellCatalogDisclosure),
                  value: _showCatalog,
                  onChanged: (value) => setState(() => _showCatalog = value),
                ),
                if (_status.mode == RootShellMode.guarded)
                  SwitchListTile(
                    key: const ValueKey('root-shell-sdcard'),
                    title: Text(l10n.rootShellSdcardTitle),
                    subtitle: Text(sdcard ? l10n.rootShellSdcardAllowed : l10n.rootShellSdcardReadOnly),
                    value: sdcard,
                    onChanged: _busy ? null : _toggleSdcard,
                  ),
              ],
            ),
          ),
          if (_showCatalog) ...[for (final group in _status.groups) _groupCard(context, group, safe, full)],
          _historyCard(context),
        ],
        Card(
          margin: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: ListTile(
            leading: const Icon(AppIcons.stop),
            title: Text(l10n.rootShellStop),
            subtitle: Text(l10n.rootShellStopHint),
            onTap: _busy ? null : () => unawaited(_stop()),
          ),
        ),
        if (_errorCode case final code?) _notice(context, _error(context, code)),
      ],
    );
  }

  Widget _settingsCard(BuildContext context, bool canEnable) {
    final l10n = context.l10n;
    final modeLabel = switch (_status.mode) {
      RootShellMode.original => l10n.rootShellOriginalModeTitle,
      RootShellMode.guarded => l10n.rootShellSafeModeTitle,
      RootShellMode.full => l10n.rootShellFullModeTitle,
    };
    final modeDescription = switch (_status.mode) {
      RootShellMode.original => l10n.rootShellOriginalModeDescription,
      RootShellMode.guarded => l10n.rootShellSafeModeDescription,
      RootShellMode.full => l10n.rootShellFullModeDescription,
    };
    return Card(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: Column(
        children: [
          SwitchListTile(
            key: const ValueKey('root-shell-enabled'),
            title: Text(l10n.rootShellEnableTitle),
            subtitle: Text(
              _loading
                  ? l10n.rootShellLoading
                  : !_status.rootAvailable
                  ? l10n.rootShellNoSu
                  : _status.effective
                  ? l10n.rootShellEnabledMode(_status.mode.wire)
                  : l10n.rootShellDisabledMode,
            ),
            value: _status.enabled,
            onChanged: canEnable || (_status.supported && !_busy && _status.enabled) ? _toggleEnabled : null,
          ),
          const Divider(height: 1),
          ListTile(
            title: Text(l10n.rootShellMode),
            subtitle: Text('$modeLabel · $modeDescription'),
            trailing: DropdownButton<RootShellMode>(
              value: _status.mode,
              onChanged: _loading || _busy || !_status.supported
                  ? null
                  : (mode) {
                      if (mode == null || mode == _status.mode) return;
                      unawaited(_configure(enabled: _status.enabled, mode: mode));
                    },
              items: [for (final mode in RootShellMode.values) DropdownMenuItem(value: mode, child: Text(mode.wire))],
            ),
          ),
          ListTile(
            title: Text(l10n.rootShellSuStatus),
            subtitle: Text(
              _loading
                  ? l10n.rootShellLoading
                  : _status.rootAvailable
                  ? l10n.rootShellSuFound
                  : _error(context, _status.reasonCode ?? 'rootUnavailable'),
            ),
          ),
          TextButton.icon(
            onPressed: _loading || _busy ? null : () => unawaited(_refresh()),
            icon: const Icon(AppIcons.refresh),
            label: Text(l10n.rootShellRefresh),
          ),
        ],
      ),
    );
  }

  Widget _groupCard(BuildContext context, RootShellGroup rawGroup, Set<String> safe, Set<String> full) {
    final l10n = context.l10n;
    final group = _localizedGroup(context, rawGroup);
    final commands = _status.catalog.where((command) => command.group == group.id).toList();
    if (commands.isEmpty) return const SizedBox.shrink();
    final expanded = _expanded.contains(group.id);
    final safeCommands = commands.where((command) => command.safe).toList();
    final safeAll = safeCommands.isNotEmpty && safeCommands.every((command) => safe.contains(command.id));
    final fullAll = commands.every((command) => full.contains(command.id));
    final safeLocked = ShellUiPolicy.safeLockedGroups.contains(group.id);
    return Card(
      margin: const EdgeInsets.fromLTRB(16, 6, 16, 6),
      child: Column(
        children: [
          ListTile(
            title: Text(group.title),
            subtitle: Text(group.description),
            trailing: IconButton(
              key: ValueKey('root-shell-group-expand-${group.id}'),
              onPressed: () => setState(() {
                expanded ? _expanded.remove(group.id) : _expanded.add(group.id);
              }),
              icon: Icon(expanded ? AppIcons.collapse : AppIcons.expand),
            ),
          ),
          if (expanded) ...[
            SwitchListTile(
              dense: true,
              title: Text(l10n.rootShellGroupToggleSafe),
              value: safeLocked ? false : safeAll,
              onChanged: _busy || safeLocked ? null : (value) => _toggleGroup(group.id, value, safe: true),
            ),
            SwitchListTile(
              dense: true,
              title: Text(l10n.rootShellGroupToggleFull),
              value: fullAll,
              onChanged: _busy ? null : (value) => _toggleGroup(group.id, value, safe: false),
            ),
            for (final command in commands)
              ListTile(
                dense: true,
                title: Text(command.id),
                subtitle: Localizations.localeOf(context).languageCode == 'zh' ? Text(command.description) : null,
                trailing: Wrap(
                  spacing: 8,
                  children: [
                    _miniSwitch(
                      l10n.rootShellToggleSafe,
                      safe.contains(command.id),
                      safeLocked || !command.safe ? null : (value) => _toggleCommand(command.id, value, safe: true),
                      key: ValueKey('root-shell-safe-${command.id}'),
                    ),
                    _miniSwitch(
                      l10n.rootShellToggleFull,
                      full.contains(command.id),
                      (value) => _toggleCommand(command.id, value, safe: false),
                      key: ValueKey('root-shell-full-${command.id}'),
                    ),
                  ],
                ),
              ),
          ],
        ],
      ),
    );
  }

  Widget _miniSwitch(String label, bool value, ValueChanged<bool>? onChanged, {Key? key}) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Text(label),
      Switch(key: key, value: value, onChanged: _busy ? null : onChanged),
    ],
  );

  Future<void> _toggleCommand(String id, bool on, {required bool safe}) async {
    final safeSet = Set<String>.of(_safeCommands ?? _status.safeCommands);
    final fullSet = Set<String>.of(_fullCommands ?? _status.fullCommands);
    final selected = safe ? safeSet : fullSet;
    on ? selected.add(id) : selected.remove(id);
    await _savePolicy(safe: safeSet, full: fullSet);
  }

  Future<void> _toggleGroup(String group, bool on, {required bool safe}) async {
    final safeSet = Set<String>.of(_safeCommands ?? _status.safeCommands);
    final fullSet = Set<String>.of(_fullCommands ?? _status.fullCommands);
    final selected = safe ? safeSet : fullSet;
    for (final command in _status.catalog.where((command) => command.group == group)) {
      if (safe && !command.safe) continue;
      on ? selected.add(command.id) : selected.remove(command.id);
    }
    await _savePolicy(safe: safeSet, full: fullSet);
  }

  Widget _historyCard(BuildContext context) {
    final l10n = context.l10n;
    return Card(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: Column(
        children: [
          ListTile(
            title: Text(l10n.rootShellRecent),
            subtitle: Text(
              '${l10n.rootShellRecentCount(_status.history.length)} ${l10n.rootShellHistorySecretWarning}',
            ),
            trailing: TextButton(
              onPressed: _busy || _status.history.isEmpty ? null : () => unawaited(_clearHistory()),
              child: Text(l10n.rootShellClearHistory),
            ),
          ),
          SwitchListTile(
            title: Text(l10n.rootShellShowHistory),
            value: _showHistory,
            onChanged: (value) => setState(() => _showHistory = value),
          ),
          if (_showHistory)
            for (final entry in _status.history.take(100))
              ListTile(dense: true, title: Text(entry.commandId), subtitle: Text(_historyStatus(context, entry))),
        ],
      ),
    );
  }

  String _historyStatus(BuildContext context, RootShellHistoryEntry entry) {
    final l10n = context.l10n;
    final state = entry.finishedAt == null
        ? l10n.rootShellHistoryRunning
        : entry.errorCode ?? (entry.exitCode == 0 ? 'OK' : 'exit ${entry.exitCode ?? '?'}');
    final time = DateTime.fromMillisecondsSinceEpoch(entry.startedAt).toLocal();
    final stamp =
        '${time.month.toString().padLeft(2, '0')}-${time.day.toString().padLeft(2, '0')} ${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}';
    return l10n.rootShellTaskHistory(entry.taskId, '$state · $stamp');
  }

  Widget _notice(BuildContext context, String text) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
    child: Card(
      color: Theme.of(context).colorScheme.errorContainer,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Text(text, style: TextStyle(color: Theme.of(context).colorScheme.onErrorContainer)),
      ),
    ),
  );
}

class ShellUiPolicy {
  static const safeLockedGroups = {'packages', 'script'};
}
