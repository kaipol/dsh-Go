import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../l10n/l10n.dart';

mixin FieldPaste<T extends StatefulWidget> on State<T> {
  int _pasteGeneration = 0;

  /// A field can be reused for another prompt before the clipboard answers.
  @protected
  void cancelPaste() => _pasteGeneration++;

  @protected
  Future<String?> readClipboard({void Function(String message)? say}) async {
    final generation = _pasteGeneration;
    try {
      final data = await Clipboard.getData(Clipboard.kTextPlain);
      return mounted && generation == _pasteGeneration ? data?.text : null;
    } on PlatformException {
      if (!mounted || generation != _pasteGeneration) return null;
      if (say == null) rethrow;
      say(context.l10n.statePasteFailed);
      return null;
    }
  }
}
