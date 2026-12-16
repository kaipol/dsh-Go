// An external voice: what is sent, what comes back, how loud it is, and the
// order sentences play in (with the phone's voice standing in when one fails).

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:dsh_app/speech/deepseek_speech.dart';
import 'package:dsh_app/speech/read_aloud.dart';
import 'package:dsh_app/speech/speech_settings.dart';
import 'package:dsh_app/speech/speech_voice.dart';
import 'package:dsh_app/speech/speech_voice_source.dart';
import 'package:dsh_app/state/connection_state.dart';
import 'package:dsh_app/state/settings_state.dart';
import 'package:dsh_client/dsh_client.dart' show DshClient, DshConnection, DshHttpAbort, DshHttpCarrier;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Interleaved 16-bit PCM: silence followed by a tone at the given channel gains.
Uint8List _wav({int quiet = 200, int loud = 200, int rate = 16000, List<int> gains = const [1]}) {
  final samples = [
    for (var i = 0; i < rate * quiet ~/ 1000; i++) 0,
    for (var i = 0; i < rate * loud ~/ 1000; i++) (sin(2 * pi * 440 * i / rate) * 12000).round(),
  ];
  final stride = 2 * gains.length;
  final data = ByteData(44 + samples.length * stride);
  void text(int at, String s) => s.codeUnits.asMap().forEach((i, c) => data.setUint8(at + i, c));
  text(0, 'RIFF');
  data.setUint32(4, 36 + samples.length * stride, Endian.little);
  text(8, 'WAVE');
  text(12, 'fmt ');
  data.setUint32(16, 16, Endian.little);
  data.setUint16(20, 1, Endian.little);
  data.setUint16(22, gains.length, Endian.little);
  data.setUint32(24, rate, Endian.little);
  data.setUint32(28, rate * stride, Endian.little);
  data.setUint16(32, stride, Endian.little);
  data.setUint16(34, 16, Endian.little);
  text(36, 'data');
  data.setUint32(40, samples.length * stride, Endian.little);
  for (var i = 0; i < samples.length; i++) {
    for (var channel = 0; channel < gains.length; channel++) {
      data.setInt16(44 + i * stride + channel * 2, samples[i] * gains[channel], Endian.little);
    }
  }
  return data.buffer.asUint8List();
}

class _PreviewSpeech implements DeepSeekSpeech {
  _PreviewSpeech(this.audio);
  final Stream<Uint8List> Function() audio;
  var starts = 0;
  var closes = 0;

  @override
  DeepSeekSpeechRoute get route => DeepSeekSpeechRoute.apiKey;

  @override
  Stream<Uint8List> synthesize(String text, {String voice = 'stella'}) {
    starts++;
    return audio();
  }

  @override
  void close() => closes++;
}

class _PreviewSettings extends SettingsController {
  @override
  AppSettings build() => const AppSettings();
}

class _PreviewLoopback extends HttpOverrides {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('audio', () {
    test('kinds by their first bytes', () {
      expect(speechAudioKind(_wav()), 'wav');
      expect(speechAudioKind(Uint8List.fromList([...ascii.encode('ID3'), 3, 0])), 'mp3');
      expect(speechAudioKind(Uint8List.fromList([0xFF, 0xFB, 0x90, 0])), 'mp3');
      expect(speechAudioKind(Uint8List.fromList(ascii.encode('OggS....'))), 'ogg');
      expect(speechAudioKind(Uint8List.fromList(utf8.encode('{"error":1}'))), 'bin');
    });

    test('downloaded WAV levels stay closed in silence and rise with speech', () {
      final levels = speechWavLevels(_wav())!;
      expect(levels, hasLength(10)); // 400 ms at 40 ms.
      expect(levels.take(5), everyElement(0));
      expect(levels.skip(5), everyElement(greaterThan(0.6)));
      expect(levels, everyElement(lessThanOrEqualTo(0.9)));
      expect(speechWavLevels(Uint8List.fromList([0xFF, 0xFB, 0, 0])), isNull);
    });

    for (final (name, gains) in [
      ('left', [1, 0]),
      ('right', [0, 1]),
      ('opposite phase', [1, -1]),
    ]) {
      test('a stereo voice on $name keeps the same timing as mono', () {
        final mono = speechWavLevels(_wav(quiet: 80, loud: 80))!;
        final stereo = speechWavLevels(_wav(quiet: 80, loud: 80, gains: gains))!;
        expect(mono.take(2), everyElement(0));
        expect(mono.skip(2), everyElement(greaterThan(0.6)));
        expect(stereo, hasLength(mono.length));
        for (var i = 0; i < mono.length; i++) {
          expect(stereo[i], closeTo(mono[i], 1e-9));
        }
      });
    }

    test('one sounding channel is quieter than the same tone sounding in both', () {
      const rate = 16000;
      const frameBytes = rate * 40 ~/ 1000 * 4;
      final wav = _wav(quiet: 0, loud: 80, rate: rate, gains: [1, 1]);
      wav.setRange(44 + frameBytes, 44 + 2 * frameBytes, wav, 44);
      final data = ByteData.sublistView(wav);
      for (var at = 44; at < 44 + frameBytes; at += 4) {
        data.setInt16(at, 0, Endian.little);
      }
      final levels = speechWavLevels(wav)!;
      expect(levels, hasLength(2));
      expect(levels.first, closeTo(0.9 * pow(sqrt(0.5), 0.7), 1e-9));
      expect(levels.last, closeTo(0.9, 1e-9));
    });

    test('a silent stereo recording has zero playback levels', () {
      expect(speechWavLevels(_wav(quiet: 0, loud: 80, gains: [0, 0])), [0.0, 0.0]);
    });
  });

  group('fetch', () {
    test('OpenAI-compatible: the speech endpoint, the key, the voice, wav please', () async {
      late http.Request sent;
      final client = MockClient((request) async {
        sent = request;
        return http.Response.bytes(_wav(), 200);
      });
      const settings = SpeechVoiceSettings(
        source: SpeechVoiceSource.openai,
        openaiBase: 'https://api.siliconflow.cn/v1/',
        openaiKey: 'sk-test',
        openaiModel: 'FunAudioLLM/CosyVoice2-0.5B',
        openaiVoice: 'FunAudioLLM/CosyVoice2-0.5B:anna',
      );
      final audio = await fetchSpeechVoiceAudio(settings, '你好呀', client);
      expect(sent.url.toString(), 'https://api.siliconflow.cn/v1/audio/speech');
      expect(sent.headers['authorization'], 'Bearer sk-test');
      expect(jsonDecode(sent.body), {
        'model': 'FunAudioLLM/CosyVoice2-0.5B',
        'input': '你好呀',
        'voice': 'FunAudioLLM/CosyVoice2-0.5B:anna',
        'response_format': 'wav',
      });
      expect(audio.ext, 'wav');
    });

    test('custom POST: headers per line, the text escaped inside the template', () async {
      late http.Request sent;
      final client = MockClient((request) async {
        sent = request;
        return http.Response.bytes([0xFF, 0xFB, 0x90, 0x00], 200);
      });
      const settings = SpeechVoiceSettings(
        source: SpeechVoiceSource.custom,
        customUrl: 'http://192.168.1.5:9880/tts',
        customHeaders: 'X-Token: abc\nbroken line\nX-Speaker: 鲸鱼娘',
        customBody: '{"text": "{text}", "lang": "zh"}',
      );
      final audio = await fetchSpeechVoiceAudio(settings, '她说"你好"\n然后笑了', client);
      expect(sent.method, 'POST');
      expect(sent.headers['X-Token'], 'abc');
      expect(sent.headers['X-Speaker'], '鲸鱼娘');
      expect(jsonDecode(sent.body), {'text': '她说"你好"\n然后笑了', 'lang': 'zh'});
      expect(audio.ext, 'mp3');
    });

    test('custom GET with the text in the URL; JSON replies by field, base64 or link', () async {
      final wav = _wav(quiet: 0, loud: 40);
      final client = MockClient((request) async {
        if (request.url.path == '/speak') {
          expect(request.method, 'GET');
          expect(request.url.queryParameters['q'], '早上好');
          return http.Response(
            jsonEncode({
              'data': {'audio': base64.encode(wav)},
            }),
            200,
          );
        }
        if (request.url.path == '/link') {
          return http.Response(
            jsonEncode({
              'items': [
                {'url': 'https://cdn.example/a.wav'},
              ],
            }),
            200,
          );
        }
        if (request.url.host == 'cdn.example') return http.Response.bytes(wav, 200);
        return http.Response('', 404);
      });
      final b64 = await fetchSpeechVoiceAudio(
        const SpeechVoiceSettings(
          source: SpeechVoiceSource.custom,
          customUrl: 'https://tts.example/speak?q={text}',
          customPost: false,
          customField: 'data.audio',
        ),
        '早上好',
        client,
      );
      expect(b64.bytes, wav);
      final link = await fetchSpeechVoiceAudio(
        const SpeechVoiceSettings(
          source: SpeechVoiceSource.custom,
          customUrl: 'https://tts.example/link',
          customField: 'items.0.url',
        ),
        '早上好',
        client,
      );
      expect(link.ext, 'wav');
    });

    test('failures say why', () async {
      Future<String> why(http.Response response, {String field = ''}) async {
        try {
          await fetchSpeechVoiceAudio(
            SpeechVoiceSettings(source: SpeechVoiceSource.custom, customUrl: 'https://x.example', customField: field),
            'hi',
            MockClient((_) async => response),
          );
          return 'no error';
        } on SpeechVoiceError catch (error) {
          return error.reason;
        }
      }

      expect(await why(http.Response('{"error":"bad key"}', 401)), startsWith('HTTP 401'));
      expect(await why(http.Response('{"error":"quota"}', 200)), 'not audio');
      expect(await why(http.Response('{"data":{}}', 200), field: 'data.audio'), 'no field data.audio');
      expect(await why(http.Response('<html>', 200), field: 'data'), 'reply is not JSON');
    });
  });

  group('presets', () {
    Future<http.Request> sentBy(SpeechVoiceSettings settings, http.Response Function(http.Request) reply) async {
      late http.Request sent;
      await fetchSpeechVoiceAudio(
        settings,
        '你好呀',
        MockClient((request) async {
          if (request.url.host == 'oss.example') return http.Response.bytes(_wav(quiet: 0, loud: 40), 200);
          sent = request;
          return reply(request);
        }),
      );
      return sent;
    }

    test('MiMo: chat completions, the line as the assistant, the style as the user, base64 WAV back', () async {
      const settings = SpeechVoiceSettings(
        source: SpeechVoiceSource.preset,
        presetKeys: {'mimo': 'mimo-key'},
        presetVoices: {'mimo': '茉莉'},
      );
      expect(settings.configured, isTrue);
      final sent = await sentBy(
        settings,
        (_) => http.Response(
          jsonEncode({
            'choices': [
              {
                'message': {
                  'audio': {'data': base64.encode(_wav(quiet: 0, loud: 40))},
                },
              },
            ],
          }),
          200,
        ),
      );
      expect(sent.url.toString(), 'https://api.xiaomimimo.com/v1/chat/completions');
      expect(sent.headers['api-key'], 'mimo-key');
      expect(sent.headers['Authorization'], 'Bearer mimo-key');
      expect(jsonDecode(sent.body), {
        'model': 'mimo-v2.5-tts',
        'messages': [
          {'role': 'user', 'content': speechVoiceStyleDefault},
          {'role': 'assistant', 'content': '你好呀'},
        ],
        'audio': {'format': 'wav', 'voice': '茉莉'},
      });
    });

    test('OpenAI takes the style as instructions; SiliconFlow names its voices; Bailian links its audio', () async {
      final openai = await sentBy(
        const SpeechVoiceSettings(
          source: SpeechVoiceSource.preset,
          preset: 'openai',
          presetKeys: {'openai': 'sk-o'},
          presetStyle: '轻声细语',
        ),
        (_) => http.Response.bytes(_wav(quiet: 0, loud: 40), 200),
      );
      expect(openai.url.toString(), 'https://api.openai.com/v1/audio/speech');
      expect(jsonDecode(openai.body), containsPair('instructions', '轻声细语'));
      expect(jsonDecode(openai.body), containsPair('voice', 'coral'));

      final silicon = await sentBy(
        const SpeechVoiceSettings(
          source: SpeechVoiceSource.preset,
          preset: 'siliconflow',
          presetKeys: {'siliconflow': 'sk-s'},
          presetVoices: {'siliconflow': 'anna'},
        ),
        (_) => http.Response.bytes(_wav(quiet: 0, loud: 40), 200),
      );
      expect(silicon.url.toString(), 'https://api.siliconflow.cn/v1/audio/speech');
      expect(jsonDecode(silicon.body), containsPair('voice', 'FunAudioLLM/CosyVoice2-0.5B:anna'));
      expect(jsonDecode(silicon.body), isNot(contains('instructions')));

      final bailian = await sentBy(
        const SpeechVoiceSettings(source: SpeechVoiceSource.preset, preset: 'bailian', presetKeys: {'bailian': 'sk-b'}),
        (_) => http.Response(
          jsonEncode({
            'output': {
              'audio': {'url': 'https://oss.example/a.wav'},
            },
          }),
          200,
        ),
      );
      expect(bailian.headers['Authorization'], 'Bearer sk-b');
      expect(jsonDecode(bailian.body), {
        'model': 'qwen3-tts-flash',
        'input': {'text': '你好呀', 'voice': 'Cherry'},
      });
    });

    test('a preset without its key is not set up; keys stay out of plain preferences', () {
      const settings = SpeechVoiceSettings(source: SpeechVoiceSource.preset, presetKeys: {'openai': 'sk-o'});
      expect(settings.configured, isFalse); // MiMo is chosen, its key is missing.
      expect(jsonEncode(settings.plain()), isNot(contains('sk-o')));
    });
  });

  group('settings', () {
    test('saved read-aloud voices and secure keys survive an edit and reload', () async {
      FlutterSecureStorage.setMockInitialValues({
        'speech_voice_openai_key': 'sk-read-aloud',
        'speech_voice_custom_headers': 'X-TTS: private',
        'speech_voice_preset_keys': jsonEncode({'mimo': 'sk-preset'}),
      });
      SharedPreferences.setMockInitialValues({
        'speech_voice_enabled': false,
        'speech_voice_v1': jsonEncode({
          'source': 'openai',
          'deepseekVoice': 'tide',
          'openaiBase': 'https://tts.example/v1',
          'openaiModel': 'legacy-model',
          'openaiVoice': 'coral',
          'follow': true,
          'cloneOn': true,
          'cloneSample': '/legacy/sample.wav',
        }),
      });
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final settings = await container.read(speechVoiceSettingsProvider.notifier).ready();
      expect(settings.source, SpeechVoiceSource.openai);
      expect(settings.deepseekVoice, 'tide');
      expect(settings.openaiBase, 'https://tts.example/v1');
      expect(settings.openaiModel, 'legacy-model');
      expect(settings.openaiVoice, 'coral');
      expect(settings.openaiKey, 'sk-read-aloud');
      expect(settings.customHeaders, 'X-TTS: private');
      expect(settings.presetKeys, {'mimo': 'sk-preset'});
      await container
          .read(speechVoiceSettingsProvider.notifier)
          .update(settings.copyWith(source: SpeechVoiceSource.preset));
      final prefs = await SharedPreferences.getInstance();
      final plain = jsonDecode(prefs.getString('speech_voice_v1')!) as Map;
      expect(plain['source'], 'preset');
      expect(plain.keys, isNot(contains('openaiKey')));
      expect(plain.keys, isNot(contains('customHeaders')));
      expect(plain.keys, isNot(contains('presetKeys')));
      expect(prefs.getBool('speech_voice_enabled'), isFalse);
      final reloaded = ProviderContainer();
      addTearDown(reloaded.dispose);
      final saved = await reloaded.read(speechVoiceSettingsProvider.notifier).ready();
      expect(saved.source, SpeechVoiceSource.preset);
      expect(saved.openaiVoice, settings.openaiVoice);
      expect(saved.presetKey, settings.presetKey);
      expect(saved.openaiKey, settings.openaiKey);
      expect(saved.customHeaders, settings.customHeaders);
    });

    test('keys and headers stay out of plain preferences', () {
      const settings = SpeechVoiceSettings(openaiKey: 'sk-secret', customHeaders: 'Authorization: Bearer x');
      expect(jsonEncode(settings.plain()), isNot(contains('sk-secret')));
      expect(jsonEncode(settings.plain()), isNot(contains('Bearer')));
      final back = SpeechVoiceSettings.fromPlain(jsonDecode(jsonEncode(settings.plain())));
      expect(back.openaiKey, '');
      expect(back.source, SpeechVoiceSource.system);
    });
  });

  group('speaker', () {
    const channel = MethodChannel('dsh/speech_voice');
    late List<MethodCall> calls;
    late Directory folder;

    setUp(() {
      calls = [];
      folder = Directory.systemTemp.createTempSync('speech-speaker');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        return switch (call.method) {
          'ready' || 'speak' || 'play' => true,
          _ => null,
        };
      });
    });
    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, null);
      try {
        folder.deleteSync(recursive: true);
      } on FileSystemException {
        // The system clears temp.
      }
    });

    Future<void> native(String type, String id, {int? start, int? end}) =>
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.handlePlatformMessage(
          channel.name,
          const StandardMethodCodec().encodeMethodCall(
            MethodCall('event', {'type': type, 'id': id, 'start': ?start, 'end': ?end}),
          ),
          (_) {},
        );

    Future<void> until(bool Function() done) async {
      for (var i = 0; i < 200 && !done(); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      expect(done(), isTrue);
    }

    test('a saved system voice starts and stops the selected reply on the Android voice channel', () async {
      SharedPreferences.setMockInitialValues({'speech_voice_v1': '{"source":"system"}'});
      FlutterSecureStorage.setMockInitialValues({});
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final reader = container.read(readAloudProvider.notifier);
      await reader.toggle('reply', '**你好**。');
      await until(() => calls.any((call) => call.method == 'speak'));
      expect(calls.first.arguments, {'language': 'zh-CN'});
      final args = calls.singleWhere((call) => call.method == 'speak').arguments as Map;
      expect(args['text'], '你好。');
      expect(container.read(readAloudProvider).phaseOf('reply'), ReadAloudPhase.loading);
      await native('start', args['id'] as String);
      await until(() => container.read(readAloudProvider).phaseOf('reply') == ReadAloudPhase.playing);
      await reader.toggle('reply', '**你好**。');
      expect(container.read(readAloudProvider).phase, ReadAloudPhase.idle);
      expect(calls.map((call) => call.method), ['ready', 'speak', 'stop']);
    });

    test('a fetched right-channel voice carries its levels when native playback starts', () async {
      final bytes = _wav(quiet: 80, loud: 80, gains: [0, 1]);
      final speaker = SpeechVoicePlayer(
        SpeechVoice(),
        () => MockClient((_) async => http.Response.bytes(bytes, 200)),
        () async => folder,
      );
      addTearDown(speaker.dispose);
      final start = speaker.events.firstWhere((event) => event.type == SpeechVoiceEventType.start);
      await speaker.ready(const SpeechVoiceSettings(source: SpeechVoiceSource.openai));
      speaker.speak('stereo', '我听见了。');
      await until(() => calls.any((call) => call.method == 'play'));
      final play = calls.singleWhere((call) => call.method == 'play');
      expect(await File((play.arguments as Map)['path'] as String).readAsBytes(), bytes);
      await native('start', 'stereo');
      final levels = (await start).loudness!;
      await native('done', 'stereo');
      expect(levels, hasLength(4));
      expect(levels.take(2), everyElement(0));
      expect(levels.skip(2), everyElement(greaterThan(0.6)));
    });

    test('fetched sentences play in order, each after the one before; a failed one is read by the phone', () async {
      final client = MockClient((request) async {
        final text = (jsonDecode(request.body) as Map)['input'];
        if (text == '坏的。') return http.Response('nope', 500);
        return http.Response.bytes(_wav(quiet: 0, loud: 80), 200);
      });
      final speaker = SpeechVoicePlayer(SpeechVoice(), () => client, () async => folder);
      addTearDown(speaker.dispose);
      final events = <SpeechVoiceEvent>[];
      speaker.events.listen(events.add);
      expect(await speaker.ready(const SpeechVoiceSettings(source: SpeechVoiceSource.openai)), isTrue);
      await until(() => calls.any((c) => c.method == 'ready'));

      speaker
        ..speak('a', '第一句。')
        ..speak('b', '坏的。')
        ..speak('c', '第三句。');
      await until(() => calls.where((c) => c.method == 'play').length == 1);
      expect((calls.lastWhere((c) => c.method == 'play').arguments as Map)['id'], 'a');
      await native('start', 'a');
      await until(() => events.any((e) => e.type == SpeechVoiceEventType.start && e.id == 'a'));
      expect(events.firstWhere((e) => e.id == 'a').loudness, isNotEmpty);

      await native('done', 'a');
      // b couldn't be fetched: the phone's voice reads it, and says so.
      await until(() => calls.any((c) => c.method == 'speak'));
      expect((calls.lastWhere((c) => c.method == 'speak').arguments as Map)['text'], '坏的。');
      expect(events.map((e) => (e.type, e.id)), contains((SpeechVoiceEventType.fallback, 'b')));
      expect(calls.where((c) => c.method == 'play'), hasLength(1));

      await native('done', 'b');
      await until(() => calls.where((c) => c.method == 'play').length == 2);
      expect((calls.lastWhere((c) => c.method == 'play').arguments as Map)['id'], 'c');
      await native('done', 'c');
      // Played files don't stay.
      await until(() => folder.listSync().isEmpty);
    });

    for (final external in [false, true]) {
      test('a flushed sentence can start before the retired admission answers (external: $external)', () async {
        final first = Completer<void>(), rejected = Completer<bool>();
        final events = <SpeechVoiceEvent>[];
        final speaker = SpeechVoicePlayer(
          SpeechVoice(),
          () => MockClient((_) async => http.Response('unavailable', 503)),
          () async => folder,
        );
        addTearDown(() {
          if (!rejected.isCompleted) rejected.complete(false);
          speaker.dispose();
        });
        speaker.events.listen(events.add);
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
          call,
        ) async {
          calls.add(call);
          if (call.method == 'speak' && (call.arguments as Map)['id'] == 'old') {
            first.complete();
            return rejected.future;
          }
          return call.method == 'ready' || call.method == 'speak';
        });
        await speaker.ready(
          SpeechVoiceSettings(source: external ? SpeechVoiceSource.openai : SpeechVoiceSource.system),
        );
        speaker.speak('old', '旧句。');
        await first.future.timeout(const Duration(seconds: 2));
        speaker.speak('new', '新句。', flush: true);
        await until(() => calls.any((c) => c.method == 'speak' && (c.arguments as Map)['id'] == 'new'));
        rejected.complete(false);
        await native('done', 'new');
        await until(() => events.any((e) => e.id == 'new' && e.type == SpeechVoiceEventType.done));
        expect(events.where((e) => e.id == 'old' && e.type == SpeechVoiceEventType.error), isEmpty);
      });
    }

    test('disposing a short phone fallback while its admission is pending retires its refusal', () async {
      final first = Completer<void>(), rejected = Completer<bool>();
      final speaker = SpeechVoicePlayer(
        SpeechVoice(),
        () => MockClient((_) async => http.Response('unavailable', 503)),
        () async => folder,
      );
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'speak') {
          first.complete();
          return rejected.future;
        }
        return call.method == 'ready';
      });
      await speaker.ready(const SpeechVoiceSettings(source: SpeechVoiceSource.openai));
      speaker.speak('retired', '这句很短。');
      await first.future.timeout(const Duration(seconds: 2));
      final closed = speaker.events.drain<void>();
      speaker.dispose();
      await closed;
      rejected.complete(false);
      await Future<void>.delayed(Duration.zero);
    });

    test('a cold phone fallback waits for startup without holding a stopped queue', () async {
      final phoneReady = Completer<bool>();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        return switch (call.method) {
          'ready' => phoneReady.future,
          'speak' || 'play' => true,
          _ => null,
        };
      });
      final client = MockClient((request) async {
        final text = (jsonDecode(request.body) as Map)['input'];
        return text == '接着说。' ? http.Response.bytes(_wav(quiet: 0, loud: 40), 200) : http.Response('', 503);
      });
      final speaker = SpeechVoicePlayer(SpeechVoice(), () => client, () async => folder);
      addTearDown(() {
        if (!phoneReady.isCompleted) phoneReady.complete(false);
        speaker.dispose();
      });
      final events = <SpeechVoiceEvent>[];
      speaker.events.listen(events.add);
      expect(await speaker.ready(const SpeechVoiceSettings(source: SpeechVoiceSource.openai)), isTrue);

      speaker.speak('stopped', '停下这句。');
      await until(() => speaker.lastError == 'HTTP 503');
      speaker.stop();
      speaker.speak('next', '接着说。');
      await until(() => calls.any((c) => c.method == 'play' && (c.arguments as Map)['id'] == 'next'));
      await native('done', 'next');

      speaker.speak('fallback', '手机读这一句。');
      await until(() => speaker.lastError == 'HTTP 503');
      phoneReady.complete(true);
      await until(
        () =>
            calls.any((c) => c.method == 'speak') ||
            events.any((e) => e.id == 'fallback' && e.type == SpeechVoiceEventType.error),
      );
      expect(
        [
          for (final call in calls)
            if (call.method == 'play' || call.method == 'speak')
              (call.method, (call.arguments as Map)['id'], (call.arguments as Map)['text']),
        ],
        [('play', 'next', null), ('speak', 'fallback', '手机读这一句。')],
      );
      await native('done', 'fallback');
    });

    test(
      "the phone's voice set without ready (configured before startup): the engine starts first; a refused line ends",
      () async {
        final client = MockClient((_) async => http.Response('', 500));
        final speaker = SpeechVoicePlayer(SpeechVoice(), () => client, () async => folder);
        addTearDown(speaker.dispose);
        final events = <SpeechVoiceEvent>[];
        speaker.events.listen(events.add);
        speaker.settings = const SpeechVoiceSettings();
        speaker
          ..speak('a', '一。')
          ..speak('b', '二。');
        await until(() => calls.where((c) => c.method == 'speak').length == 2);
        expect(calls.map((c) => c.method).where((m) => m != 'stop'), ['ready', 'speak', 'speak']);
        expect(calls.where((c) => c.method == 'speak').map((c) => (c.arguments as Map)['id']), ['a', 'b']);

        // The engine won't take it: no progress will come, so it ends here.
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
          channel,
          (call) async => false,
        );
        speaker.speak('c', '三。');
        await until(() => events.any((e) => e.id == 'c'));
        expect(events.singleWhere((e) => e.id == 'c').type, SpeechVoiceEventType.error);
      },
    );

    for (final character in ['か\u3099', '👩‍🔬', '🇸🇬', '。\uFE00']) {
      test('system speech keeps a written character together at the input limit ($character)', () {
        final prefix = '甲' * (3999 - String.fromCharCode(character.runes.first).length);
        expect(systemSpeechParts('$prefix$character后文'), [prefix, '$character后文']);
      });
    }

    test('a decorated sentence stop stays on its spoken sentence', () {
      expect(systemSpeechParts('好。\uFE00过后还有', limit: 5), ['好。\uFE00', '过后还有']);
    });

    test('a single family emoji longer than one utterance preserves every scalar', () {
      const text = '👩‍👩‍👧‍👦好';
      final parts = systemSpeechParts(text, limit: 5).toList();
      expect(parts.join(), text);
      for (final part in parts) {
        expect(part.length, inInclusiveRange(1, 5));
        expect(utf8.decode(utf8.encode(part)), part);
      }
    });

    test('one failed long fetch reads the whole line once, with its original progress and terminal ID', () async {
      final long = '${'甲' * 119}🐳${'乙' * 117}が${'乙' * 3900}。';
      final fetched = <String>[];
      final voice = SpeechVoice();
      final speaker = SpeechVoicePlayer(
        voice,
        () => MockClient((request) async {
          final text = (jsonDecode(request.body) as Map)['input'] as String;
          fetched.add(text);
          return text == long ? http.Response('unavailable', 503) : http.Response.bytes(_wav(), 200);
        }),
        () async => folder,
      );
      final other = SpeechVoicePlayer(voice, () => throw StateError('no fetch'), () async => folder);
      addTearDown(speaker.dispose);
      addTearDown(other.dispose);
      final events = <SpeechVoiceEvent>[];
      final unrelated = <SpeechVoiceEvent>[];
      speaker.events.listen(events.add);
      other.events.listen(unrelated.add);
      await speaker.ready(const SpeechVoiceSettings(source: SpeechVoiceSource.openai));
      expect(await speaker.warmPhone(), isTrue);
      speaker
        ..speak('long', long)
        ..speak('next', '下一句。');

      final heard = StringBuffer();
      final ids = <String>{};
      var count = 0;
      while (heard.length < long.length) {
        count++;
        await until(() => calls.where((c) => c.method == 'speak').length == count);
        expect(calls.where((c) => c.method == 'play'), isEmpty);
        final args = calls.lastWhere((c) => c.method == 'speak').arguments as Map;
        final id = args['id'] as String;
        final text = args['text'] as String;
        expect(ids.add(id), isTrue);
        expect(text.length, inInclusiveRange(1, 3999));
        if (count == 1) expect(text, '甲' * 119);
        if (count == 2) expect(text, '🐳${'乙' * 117}');
        await native('start', id);
        await native('range', id, start: 0, end: text.length);
        await until(() => events.any((e) => e.type == SpeechVoiceEventType.range && e.start == heard.length));
        expect(events.last.end, heard.length + text.length);
        expect(events.any((e) => e.type == SpeechVoiceEventType.done), isFalse);
        heard.write(text);
        await native('done', id);
        await native('done', id); // Duplicate receipts can arrive after the next piece is admitted.
      }
      await until(() => calls.any((c) => c.method == 'play'));
      expect(heard.toString(), long);
      expect(fetched, unorderedEquals([long, '下一句。']));
      expect(events.every((e) => e.id == 'long'), isTrue);
      for (final type in [SpeechVoiceEventType.fallback, SpeechVoiceEventType.start, SpeechVoiceEventType.done]) {
        expect(events.where((e) => e.type == type), hasLength(1));
      }
      expect(unrelated, isEmpty);
      expect(calls.singleWhere((c) => c.method == 'play').arguments['id'], 'next');
      await native('done', 'next');
      await until(() => folder.listSync().isEmpty);
    });

    testWidgets('ongoing fallback progress renews the minute guard; a silent engine errors without advancing', (
      tester,
    ) async {
      final speaker = SpeechVoicePlayer(
        SpeechVoice(),
        () => MockClient((_) async => http.Response('', 503)),
        () async => folder,
      );
      addTearDown(speaker.dispose);
      final events = <SpeechVoiceEvent>[];
      speaker.events.listen(events.add);
      await speaker.ready(const SpeechVoiceSettings(source: SpeechVoiceSource.openai));
      expect(await speaker.warmPhone(), isTrue);
      speaker.speak('slow', '读' * 4000);
      await tester.pump();
      final first = calls.singleWhere((c) => c.method == 'speak').arguments['id'] as String;
      await tester.pump(const Duration(seconds: 59));
      await native('range', first, start: 0, end: 2);
      await tester.pump();
      await tester.pump(const Duration(seconds: 59));
      expect(events.map((e) => e.type), [SpeechVoiceEventType.fallback, SpeechVoiceEventType.range]);
      await tester.pump(const Duration(seconds: 1));
      await native('done', first);
      await tester.pump();
      expect(events.last.id, 'slow');
      expect(events.last.type, SpeechVoiceEventType.error);
      expect(events.where((e) => e.type == SpeechVoiceEventType.done), isEmpty);
      expect(calls.where((c) => c.method == 'speak'), hasLength(1));
    });

    for (final cancel in [false, true]) {
      test('a long clip refused by native stops between parts (explicit stop: $cancel)', () async {
        var fetched = 0;
        final speaker = SpeechVoicePlayer(
          SpeechVoice(),
          () => MockClient((_) async {
            fetched++;
            return http.Response.bytes(_wav(), 200);
          }),
          () async => folder,
        );
        addTearDown(speaker.dispose);
        final events = <SpeechVoiceEvent>[];
        speaker.events.listen(events.add);
        final secondAdmission = Completer<bool>();
        var admitted = 0;
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
          call,
        ) async {
          calls.add(call);
          if (call.method == 'ready') return true;
          if (call.method == 'play') return false;
          if (call.method == 'speak') return ++admitted == 1 ? true : secondAdmission.future;
          return null;
        });
        await speaker.ready(const SpeechVoiceSettings(source: SpeechVoiceSource.openai));
        expect(await speaker.warmPhone(), isTrue);
        speaker.speak('long', '答' * 4000);
        await until(() => admitted == 1);
        final first = calls.lastWhere((c) => c.method == 'speak').arguments['id'] as String;
        await native('start', first);
        await native('done', first);
        await until(() => admitted == 2);
        final second = calls.lastWhere((c) => c.method == 'speak').arguments['id'] as String;
        if (cancel) speaker.stop();
        secondAdmission.complete(cancel);
        final terminal = cancel ? SpeechVoiceEventType.stopped : SpeechVoiceEventType.error;
        await until(() => events.any((e) => e.type == terminal));
        await native('start', second);
        await native('done', second);
        await Future<void>.delayed(Duration.zero);
        expect(events.map((e) => (e.id, e.type)), [
          ('long', SpeechVoiceEventType.fallback),
          ('long', SpeechVoiceEventType.start),
          ('long', terminal),
        ]);
        expect(admitted, 2);
        expect(fetched, 1);
        expect(calls.where((c) => c.method == 'play'), hasLength(1));
        await until(() => folder.listSync().isEmpty);
      });
    }

    test('separate fetched previews keep their files until native admission answers', () async {
      const external = SpeechVoiceSettings(source: SpeechVoiceSource.openai);
      final nativeVoice = SpeechVoice();
      final wav = _wav(quiet: 0, loud: 40);
      http.Client client() => MockClient((_) async => http.Response.bytes(wav, 200));
      final player = SpeechVoicePlayer(nativeVoice, client, () async => folder);
      final secondPlayer = SpeechVoicePlayer(nativeVoice, client, () async => folder);
      addTearDown(player.dispose);
      addTearDown(secondPlayer.dispose);
      final firstAnswer = Completer<bool>();
      final files = <File>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method != 'play') return null;
        final args = call.arguments as Map;
        final file = File(args['path'] as String);
        files.add(file);
        if (files.length == 1) return firstAnswer.future;
        return false;
      });
      final first = player.preview(external, '阅读试听。');
      try {
        await until(() => files.isNotEmpty);
        expect(files[0].readAsBytesSync(), wav);
        expect(await secondPlayer.preview(external, '第二次试听。'), 'cannot play wav');
        expect(files, hasLength(2));
        expect(files[1].path, isNot(files[0].path));
        await until(() => !files[1].existsSync());
        expect(files[0].readAsBytesSync(), wav);
      } finally {
        firstAnswer.complete(true);
      }
      expect(await first, isNull);
      await until(() => !files[0].existsSync());
    });

    for (final dispose in [false, true]) {
      test('retiring voice downloads closes only this speaker before a linked clip (dispose: $dispose)', () async {
        const source = SpeechVoiceSettings(
          source: SpeechVoiceSource.custom,
          customUrl: 'https://tts.example/speech/{text}',
          customPost: false,
          customField: 'audio',
        );
        final metadata = Completer<void>();
        final requested = <String>[];
        final clients = <String, _VoiceTestClient>{};
        http.Client client() {
          late _VoiceTestClient current;
          current = _VoiceTestClient((request) async {
            final path = request.url.pathSegments;
            requested.add(path.join('/'));
            if (path.first == 'clip') return http.Response.bytes(_wav(), 200);
            clients[path.last] = current;
            await metadata.future;
            return http.Response(jsonEncode({'audio': 'https://tts.example/clip/${path.last}'}), 200);
          });
          return current;
        }

        final nativeVoice = SpeechVoice();
        final player = SpeechVoicePlayer(nativeVoice, client, () async => folder);
        final other = SpeechVoicePlayer(nativeVoice, client, () async => folder);
        addTearDown(other.dispose);
        if (!dispose) addTearDown(player.dispose);
        player.settings = source;
        final preview = player.preview(source, 'sample');
        player.speak('old', 'old');
        final live = other.preview(source, 'live');
        await until(() => clients.length == 3);
        if (dispose) {
          player.dispose();
        } else {
          player.stop();
          player.speak('new', 'new');
        }
        final closesAtStop = [clients['sample']!.closes, clients['old']!.closes, clients['live']!.closes];
        metadata.complete();
        expect(await preview, 'cancelled');
        expect(await live, isNull);
        if (!dispose) await until(() => calls.any((c) => c.method == 'play' && (c.arguments as Map)['id'] == 'new'));
        expect(closesAtStop, [1, 1, 0]);
        expect(
          requested.where((path) => path.startsWith('clip/')),
          unorderedEquals(['clip/live', if (!dispose) 'clip/new']),
        );
        expect(clients.values.map((c) => c.closes), everyElement(1));
        expect(calls.where((c) => c.method == 'play' && (c.arguments as Map)['id'] == 'old'), isEmpty);
        if (!dispose) await native('done', 'new');
      });
    }

    test('retiring voice downloads during an audio link resolves the preview before its transport', () async {
      final linked = Completer<void>();
      final lateFailure = Completer<void>();
      final client = _VoiceTestClient((request) async {
        if (request.url.path == '/speech') return http.Response('{"audio":"https://tts.example/clip"}', 200);
        linked.complete();
        await lateFailure.future;
        throw http.ClientException('old transport closed', request.url);
      });
      final speaker = SpeechVoicePlayer(SpeechVoice(), () => client, () async => folder);
      addTearDown(speaker.dispose);
      const source = SpeechVoiceSettings(
        source: SpeechVoiceSource.custom,
        customUrl: 'https://tts.example/speech',
        customPost: false,
        customField: 'audio',
      );
      final result = speaker.preview(source, 'sample').then<Object?>((value) => value, onError: (Object e) => e);
      await linked.future;
      speaker.stop();
      String? first;
      try {
        first = await result
            .then((v) => v.toString())
            .timeout(const Duration(seconds: 1), onTimeout: () => 'still waiting');
      } finally {
        lateFailure.complete();
      }
      final finalResult = await result;
      expect(first, 'cancelled');
      expect(finalResult, 'cancelled');
      expect(client.closes, 1);
      expect(calls.where((c) => c.method == 'play'), isEmpty);
    });

    const deepseekPreview = SpeechVoiceSettings(source: SpeechVoiceSource.deepseek);

    for (final dispose in [false, true]) {
      test(
        'a retired DeepSeek preview releases a late speech resolver without synthesizing (dispose=$dispose)',
        () async {
          final entered = Completer<void>();
          final resolved = Completer<DeepSeekSpeech?>();
          final speech = _PreviewSpeech(() => Stream.value(Uint8List(2)));
          final speaker = SpeechVoicePlayer(SpeechVoice(), http.Client.new, () async => folder, () {
            entered.complete();
            return resolved.future;
          });
          if (!dispose) addTearDown(speaker.dispose);
          final result = speaker.preview(deepseekPreview, '试听一句。');
          await entered.future;
          if (dispose) {
            speaker.dispose();
          } else {
            speaker.stop();
          }
          final beforeResolution = await Future.any([
            result,
            Future<String?>.delayed(Duration.zero, () => 'still waiting'),
          ]);
          resolved.complete(speech);
          final outcome = await result;
          await until(() => speech.closes != 0);
          expect(beforeResolution, 'cancelled');
          expect(outcome, 'cancelled');
          expect(speech.starts, 0);
          expect(speech.closes, 1);
          expect(calls.where((c) => c.method == 'play'), isEmpty);
        },
      );
    }

    test('a DeepSeek preview reports a transport failure from its speech resolver', () async {
      final speaker = SpeechVoicePlayer(
        SpeechVoice(),
        http.Client.new,
        () async => folder,
        () async => throw http.ClientException('credential probe failed'),
      );
      addTearDown(speaker.dispose);
      expect(await speaker.preview(deepseekPreview, '试听一句。'), 'credential probe failed');
      expect(calls.where((c) => c.method == 'play'), isEmpty);
    });

    for (final partial in [false, true]) {
      test('stopping a DeepSeek preview cancels its live PCM subscription (partial=$partial)', () async {
        final started = Completer<void>();
        var cancellations = 0;
        final body = StreamController<Uint8List>(
          onListen: started.complete,
          onCancel: () {
            cancellations++;
          },
        );
        final original = _PreviewSpeech(() => body.stream);
        final next = _PreviewSpeech(() => Stream.value(Uint8List.fromList([1, 0])));
        var requests = 0;
        final speaker = SpeechVoicePlayer(
          SpeechVoice(),
          http.Client.new,
          () async => folder,
          () async => requests++ == 0 ? original : next,
        );
        addTearDown(speaker.dispose);
        final result = speaker.preview(deepseekPreview, '第一句。');
        await started.future;
        if (partial) body.add(Uint8List.fromList([1, 0]));
        await Future<void>.delayed(Duration.zero);
        speaker.stop();
        final beforeEnd = await Future.any([result, Future<String?>.delayed(Duration.zero, () => 'still waiting')]);
        final closesBeforeEnd = original.closes;
        final cancelsBeforeEnd = cancellations;
        await body.close();
        expect(await result, 'cancelled');
        expect(beforeEnd, 'cancelled');
        expect([closesBeforeEnd, cancelsBeforeEnd, original.closes], [1, 1, 1]);
        expect(calls.where((c) => c.method == 'play'), isEmpty);
        expect(await speaker.preview(deepseekPreview, '第二句。'), isNull);
        expect(next.starts, 1);
        expect(calls.where((c) => c.method == 'play'), hasLength(1));
      });
    }

    test('a stopped DeepSeek credential probe releases its GET and the next preview can resolve', () async {
      await HttpOverrides.runWithHttpOverrides(() async {
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        final connection = DshConnection(Uri.parse('http://127.0.0.1:${server.port}'));
        final host = DshClient.withCarrier(DshHttpCarrier(connection));
        final scope = ProviderContainer(
          overrides: [
            activeConnectionProvider.overrideWithValue(AsyncData(HostConnection(client: host, isLocal: true))),
            settingsProvider.overrideWith(_PreviewSettings.new),
          ],
        );
        final entered = Completer<void>();
        final release = Completer<void>();
        final ended = Completer<void>();
        var probes = 0;
        final posted = <String>[];
        server.listen((request) async {
          try {
            if (request.method == 'GET' && request.uri.path.endsWith('/speech')) {
              if (probes++ == 0) {
                entered.complete();
                await release.future;
              }
              request.response.write('{"credential":"account"}');
            } else if (request.method == 'POST') {
              final body = jsonDecode(await utf8.decoder.bind(request).join()) as Map;
              posted.add(body['text'] as String);
              request.response.add([1, 0]);
            }
            await request.response.close();
          } on IOException {
            // The first capability request may have lost its client.
          }
        });
        final original = scope.read(deepSeekSpeechProvider);
        Future<DeepSeekSpeech?> observed({DshHttpAbort? abort}) async {
          try {
            if (original is Future<DeepSeekSpeech?> Function({DshHttpAbort? abort})) {
              return await original(abort: abort);
            }
            return await original();
          } finally {
            if (!ended.isCompleted) ended.complete();
          }
        }

        final speaker = SpeechVoicePlayer(SpeechVoice(), http.Client.new, () async => folder, observed);
        try {
          final first = speaker.preview(deepseekPreview, '不应合成。');
          await entered.future.timeout(const Duration(seconds: 4));
          speaker.stop();
          final endedBeforeHeaders = await ended.future
              .then((_) => true)
              .timeout(const Duration(seconds: 1), onTimeout: () => false);
          release.complete();
          expect(await first, 'cancelled');
          expect(endedBeforeHeaders, isTrue);
          expect(await speaker.preview(deepseekPreview, '仍可试听。'), isNull);
          expect(probes, 2);
          expect(posted, ['仍可试听。']);
        } finally {
          if (!release.isCompleted) release.complete();
          speaker.dispose();
          scope.dispose();
          invalidateDeepSeekSpeech();
          connection.close(force: true);
          await server.close(force: true);
        }
      }, _PreviewLoopback());
    });
  });
}

// Deliberately permits late replies after close, as well as counting transport releases.
class _VoiceTestClient extends MockClient {
  _VoiceTestClient(super.handler);

  int closes = 0;

  @override
  void close() {
    closes++;
    super.close();
  }
}
