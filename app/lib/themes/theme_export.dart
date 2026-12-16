part of 'theme_library.dart';

/// Resolve the existing parent, including aliases, without following the
/// destination itself. A dangling destination link is still an existing item.
Future<File> _exportTarget(File destination) async {
  try {
    final target = File(destination.absolute.uri.normalizePath().toFilePath());
    var parent = target.parent;
    final tail = <String>[target.uri.pathSegments.last];
    while (!await parent.exists()) {
      final next = parent.parent;
      if (next.path == parent.path) throw const ThemeImportException(ThemeImportProblem.storage);
      tail.insert(0, parent.uri.pathSegments.lastWhere((part) => part.isNotEmpty));
      parent = next;
    }
    return File([await parent.resolveSymbolicLinks(), ...tail].join(Platform.pathSeparator));
  } on FileSystemException catch (error) {
    throw ThemeImportException(ThemeImportProblem.storage, null, error.osError?.errorCode);
  }
}

Future<void> _exportTail = Future<void>.value();

Future<void> _commitExport(File target, Future<void> Function(File staging) write) {
  final run = _exportTail.then((_) async {
    File? staging;
    try {
      Future<void> absent() async {
        if (await FileSystemEntity.type(target.path, followLinks: false) != FileSystemEntityType.notFound) {
          throw const ThemeImportException(ThemeImportProblem.storage, 'export_exists');
        }
      }

      await absent();
      await target.parent.create(recursive: true);
      final random = Random.secure();
      final nonce = List.generate(16, (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
      final temporary = File('${target.parent.path}/.theme-export-$nonce.part');
      staging = temporary;
      await write(temporary);
      if (await FileSystemEntity.type(temporary.path, followLinks: false) != FileSystemEntityType.file) {
        throw const ThemeImportException(ThemeImportProblem.storage);
      }
      await absent();
      await temporary.rename(target.path);
    } on FileSystemException catch (error) {
      throw ThemeImportException(ThemeImportProblem.storage, null, error.osError?.errorCode);
    } finally {
      final temporary = staging;
      try {
        if (temporary != null && await temporary.exists()) await temporary.delete();
      } on FileSystemException {
        // Only the private staging file may remain.
      }
    }
  });
  _exportTail = run.then<void>((_) {}, onError: (_) {});
  return run;
}
