import 'package:dsh_app/clipboard/clipboard_text_messenger.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const _codec = JSONMethodCodec();
const _platform = 'flutter/platform';
const _picture = '\u00ff\u00d8\u00ff\u00e1\u0000\u0010Exif\u0000\u0000MM';

class _Inner implements BinaryMessenger {
  final sent = <(String, ByteData?)>[];
  final handlers = <String>[];
  ByteData? reply;

  @override
  Future<ByteData?> send(String channel, ByteData? message) async {
    sent.add((channel, message));
    return reply;
  }

  @override
  Future<void> handlePlatformMessage(String channel, ByteData? data, PlatformMessageResponseCallback? callback) async {}

  @override
  void setMessageHandler(String channel, MessageHandler? handler) => handlers.add(channel);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  ByteData call(String method, [Object? args]) => _codec.encodeMethodCall(MethodCall(method, args));
  final getData = call('Clipboard.getData', Clipboard.kTextPlain);

  test('a copied picture read as its bytes pastes nothing (#1684)', () async {
    final inner = _Inner()..reply = _codec.encodeSuccessEnvelope({'text': _picture});
    final reply = await ClipboardTextMessenger(inner).send(_platform, getData);
    expect(_codec.decodeEnvelope(reply!), isNull);
  });

  test('ordinary text, emoji and platform errors keep their original envelopes', () async {
    final inner = _Inner();
    final messenger = ClipboardTextMessenger(inner);
    for (final reply in [
      _codec.encodeSuccessEnvelope({'text': '中文 😀 a\ufffdb\n  '}),
      _codec.encodeSuccessEnvelope(null),
      _codec.encodeErrorEnvelope(code: 'unavailable'),
    ]) {
      inner.reply = reply;
      expect(await messenger.send(_platform, getData), same(reply));
    }
  });

  test('other messages and handlers pass through untouched', () async {
    final inner = _Inner();
    final messenger = ClipboardTextMessenger(inner);
    final hasStrings = call('Clipboard.hasStrings', Clipboard.kTextPlain);
    final setData = call('Clipboard.setData', {'text': 'x'});
    final other = ByteData(4);
    await messenger.send(_platform, hasStrings);
    await messenger.send(_platform, setData);
    await messenger.send(_platform, null);
    await messenger.send('other', other);
    messenger.setMessageHandler('x', null);
    expect(inner.sent, [(_platform, hasStrings), (_platform, setData), (_platform, null), ('other', other)]);
    expect(inner.handlers, ['x']);
  });

  testWidgets('keyboard paste replaces the selection only for actual text', (tester) async {
    final inner = _Inner();
    final messenger = ClipboardTextMessenger(inner);
    tester.binding.defaultBinaryMessenger.setMockMessageHandler(_platform, (message) async {
      if (_codec.decodeMethodCall(message).method != 'Clipboard.getData') return _codec.encodeSuccessEnvelope(null);
      return messenger.send(_platform, message);
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMessageHandler(_platform, null));
    final controller = TextEditingController(text: 'a-b');
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: TextField(controller: controller, autofocus: true)),
      ),
    );
    await tester.pump();
    controller.selection = const TextSelection(baseOffset: 1, extentOffset: 2);
    await tester.pump();
    final editable = tester.state<EditableTextState>(find.byType(EditableText));
    final before = controller.value;
    for (final value in [
      null,
      {'text': _picture},
    ]) {
      inner.reply = _codec.encodeSuccessEnvelope(value);
      await editable.pasteText(SelectionChangedCause.keyboard);
      await tester.pump();
      expect(controller.value, before);
    }
    inner.reply = _codec.encodeSuccessEnvelope({'text': 'key'});
    await editable.pasteText(SelectionChangedCause.keyboard);
    await tester.pump();
    expect(controller.text, 'akeyb');
    expect(controller.selection, const TextSelection.collapsed(offset: 4));
  });
}
