import 'dart:convert';

import 'package:dsh_app/diagnostics/diagnostics_channel.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('persistent evidence is bounded, content-free and distinguishes unavailable from empty', () {
    final raw = {
      'appErrors': [
        for (var i = 0; i < 60; i++)
          {
            'at': i,
            'source': 'flutter',
            'errorType': 'StateError',
            'stack': 'package:dsh_app/main.dart:1:2\nPRIVATE_TOKEN',
            'message': 'PRIVATE_CHAT',
          },
      ],
      'voiceStages': [
        {
          'at': 1,
          'stage': 'failed',
          'backend': 'deepseek',
          'code': 5,
          'text': 'PRIVATE_CHAT',
          'audio': 'PRIVATE_AUDIO',
        },
        {'at': 2, 'stage': 'PRIVATE_CHAT', 'backend': 'deepseek'},
      ],
      'processExits': [
        for (var i = 0; i < 20; i++) {'at': i, 'reason': 6, 'trace': 'PRIVATE_TRACE', 'description': 'PRIVATE_CHAT'},
      ],
      'availability': {'appErrors': 'available', 'voiceStages': 'unavailable', 'processExits': 'unsupported'},
    };
    final facts = NativeDiagnostics.fromMap({'evidence': raw}).evidence;
    expect(facts['appErrors'], hasLength(40));
    expect((facts['appErrors'] as List).first['at'], 20);
    expect(facts['voiceStages'], hasLength(1));
    expect(facts['processExits'], hasLength(8));
    expect(jsonEncode(facts), isNot(contains('PRIVATE_')));
    expect(utf8.encode(jsonEncode(facts)).length, lessThanOrEqualTo(64 * 1024));
    final empty = diagnosticEvidenceFacts({
      'appErrors': [],
      'availability': {'appErrors': 'available'},
    });
    expect((empty['availability'] as Map)['appErrors'], 'available');
    expect((diagnosticEvidenceFacts(null)['availability'] as Map)['appErrors'], 'unavailable');
  });

  test('playback stage writes use the whitelist and tolerate unavailable diagnostics', () async {
    const method = MethodChannel('dsh/diagnostics/evidence-test');
    final calls = <MethodCall>[];
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(method, (call) async {
      calls.add(call);
      throw PlatformException(code: 'evidence_unavailable');
    });
    addTearDown(() => messenger.setMockMethodCallHandler(method, null));
    const channel = DiagnosticsChannel(method);
    await channel.recordVoiceStage('failed', backend: 'deepseek', code: 5);
    await channel.recordVoiceStage('transcribing', backend: 'system');
    await channel.recordVoiceStage('call_started', backend: 'deepseek');
    await channel.recordVoiceStage('PRIVATE_CHAT', backend: 'deepseek');
    await channel.recordVoiceStage('playback_started', backend: 'https://private');
    expect(calls, hasLength(1));
    expect(calls.single.method, 'recordVoiceStage');
    expect(calls.single.arguments, {'stage': 'failed', 'backend': 'deepseek', 'code': 5});
    messenger.setMockMethodCallHandler(method, (_) async => throw MissingPluginException());
    await channel.recordVoiceStage('playback_started', backend: 'deepseek');
  });
}
