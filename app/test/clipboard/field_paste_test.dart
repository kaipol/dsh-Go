import 'dart:async';

import 'package:dsh_app/ui/common/field_paste.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

class _Field extends StatefulWidget {
  const _Field();

  @override
  State<_Field> createState() => _FieldState();
}

class _FieldState extends State<_Field> with FieldPaste<_Field> {
  Future<String?> read({void Function(String)? say}) => readClipboard(say: say);
  void giveUp() => cancelPaste();

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}

void main() {
  Future<_FieldState> pump(WidgetTester tester, Future<Object?> Function() getData) async {
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method != 'Clipboard.getData') return null;
      expect(call.arguments, Clipboard.kTextPlain);
      return getData();
    });
    addTearDown(() => messenger.setMockMethodCallHandler(SystemChannels.platform, null));
    await tester.pumpWidget(const MaterialApp(home: _Field()));
    return tester.state<_FieldState>(find.byType(_Field));
  }

  testWidgets('reads the Android clipboard without changing its text', (tester) async {
    final field = await pump(tester, () async => {'text': '  raw\n'});
    expect(await field.read(), '  raw\n');
  });

  testWidgets('a clipboard failure propagates to the field', (tester) async {
    final field = await pump(tester, () async => throw PlatformException(code: 'unavailable'));
    await expectLater(field.read(), throwsA(isA<PlatformException>()));
  });

  testWidgets('a sheet can show a clipboard failure without exposing native details', (tester) async {
    final field = await pump(tester, () async => throw PlatformException(code: 'unavailable', message: 'native text'));
    final messages = <String>[];
    expect(await field.read(say: messages.add), isNull);
    expect(messages.single, isNot(contains('native text')));
  });

  testWidgets('a new prompt cannot receive a paste requested by the previous prompt', (tester) async {
    final pending = Completer<Object?>();
    final field = await pump(tester, () => pending.future);
    final read = field.read();
    field.giveUp();
    pending.complete({'text': 'previous'});
    expect(await read, isNull);
  });
}
