import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

/// The app-managed global AGENTS.md starts with this (GuestSetup.kt); such a
/// file is the app's, not the person's.
const managedAgentsMarker = '<!-- dsh-app:managed';

class GuestSkill {
  const GuestSkill({required this.name, required this.files});

  final String name;
  final Map<String, String> files;

  static final _path = RegExp(r'^[A-Za-z0-9._-]+(?:/[A-Za-z0-9._-]+){0,3}$');
  static bool isSafePath(String path) => _path.hasMatch(path) && !path.split('/').any((s) => s.startsWith('.'));
}

class GuestFs {
  GuestFs(this.root);

  /// The rootfs directory (guest `/`).
  final Directory root;

  static const maxAgentsMdChars = 64 * 1024;

  /// Guest DSH home.
  static const dshHome = '/root/.dsh';

  /// Guest shared agents home (`$DSH_AGENTS_HOME` default).
  static const agentsHome = '/root/.agents';

  /// Where imported skills go.
  static const skillsRoot = '$dshHome/skills';

  /// Where an imported AGENTS.md goes: the shared agents root, loaded after
  /// DSH home's (app-managed) one.
  static const importedAgentsMd = '$agentsHome/AGENTS.md';

  /// The on-device rootfs; null when the runtime isn't installed.
  static Future<GuestFs?> local() async {
    try {
      final dir = Directory('${(await getApplicationSupportDirectory()).path}/runtime/rootfs');
      return dir.existsSync() ? GuestFs(dir) : null;
    } catch (_) {
      return null;
    }
  }

  File file(String guestPath) => File('${root.path}/${guestPath.replaceFirst(RegExp(r'^/+'), '')}');

  Directory dir(String guestPath) => Directory('${root.path}/${guestPath.replaceFirst(RegExp(r'^/+'), '')}');

  /// The person's own AGENTS.md text: DSH home's unless the app manages it,
  /// else the shared agents root's. Null when there is none.
  Future<String?> readUserAgentsMd() async {
    for (final path in ['$dshHome/AGENTS.md', importedAgentsMd]) {
      final f = file(path);
      try {
        if (!f.existsSync() || f.lengthSync() > maxAgentsMdChars * 4) continue;
        final text = f.readAsStringSync();
        if (text.trimLeft().startsWith(managedAgentsMarker) || text.trim().isEmpty) continue;
        return text.length <= maxAgentsMdChars ? text : null;
      } catch (_) {}
    }
    return null;
  }

  /// The text an import would replace (null: the file doesn't exist).
  Future<String?> readImportedAgentsMd() async {
    final f = file(importedAgentsMd);
    try {
      return f.existsSync() ? f.readAsStringSync() : null;
    } catch (_) {
      return null;
    }
  }

  /// Writes [skill] as `skills/<name>/…`, replacing what was there. The new
  /// files are written beside the skills folder first, so a write that fails
  /// (a full disk) leaves the installed skill as it was.
  void writeSkill(GuestSkill skill) {
    if (!RegExp(r'^[A-Za-z0-9][A-Za-z0-9._-]{0,63}$').hasMatch(skill.name) ||
        !skill.files.containsKey('SKILL.md') ||
        !skill.files.keys.every(GuestSkill.isSafePath)) {
      throw const FormatException('invalid skill');
    }
    final folder = dir('$skillsRoot/${skill.name}');
    final flat = file('$skillsRoot/${skill.name}.md');
    final staging = dir('$skillsRoot.dsh-app-tmp/${skill.name}');
    if (staging.existsSync()) staging.deleteSync(recursive: true);
    staging.createSync(recursive: true);
    for (final MapEntry(key: rel, value: text) in skill.files.entries) {
      final target = File('${staging.path}/$rel');
      target.parent.createSync(recursive: true);
      target.writeAsStringSync(text, flush: true);
    }
    if (flat.existsSync()) flat.deleteSync();
    if (folder.existsSync()) folder.deleteSync(recursive: true);
    folder.parent.createSync(recursive: true);
    staging.renameSync(folder.path);
  }

  Future<void> deleteImportedAgentsMd() async {
    final f = file(importedAgentsMd);
    if (f.existsSync()) f.deleteSync();
  }

  Future<void> writeImportedAgentsMd(String text) async {
    final f = file(importedAgentsMd);
    f.parent.createSync(recursive: true);
    final tmp = File('${f.path}.dsh-app-tmp');
    tmp.writeAsStringSync(text, flush: true);
    tmp.renameSync(f.path);
  }
}

/// The on-device rootfs (null before the runtime is installed). Tests
/// override it with a temp directory.
final guestFsProvider = FutureProvider<GuestFs?>((ref) => GuestFs.local());
