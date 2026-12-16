import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

class FakePaste {
  FakePaste(WidgetTester tester, {String? text, this.failed = false, Future<void>? waitFor}) {
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.hasStrings') return {'value': text?.isNotEmpty ?? false};
      if (call.method != 'Clipboard.getData') return null;
      expect(call.arguments, Clipboard.kTextPlain);
      reads++;
      if (waitFor != null) await waitFor;
      if (failed) throw PlatformException(code: 'unavailable');
      return text == null ? null : {'text': text};
    });
    addTearDown(() => messenger.setMockMethodCallHandler(SystemChannels.platform, null));
  }

  bool failed;
  int reads = 0;
}
