import 'dart:async';

import 'package:dsh_app/speech/deepseek_speech.dart';
import 'package:dsh_app/speech/speech_audio.dart';
import 'package:dsh_app/speech/speech_out.dart';
import 'package:flutter/services.dart';

/// The native side, played by the test: records requests and emits playback events.
class FakeAudio extends SpeechAudio {
  FakeAudio() : super(const MethodChannel('test/speech'));

  final calls = <String>[];
  final written = <String, List<int>>{};
  final _events = StreamController<SpeechAudioEvent>.broadcast(sync: true);

  void emit(SpeechAudioEvent event) => _events.add(event);

  @override
  Stream<SpeechAudioEvent> get events => _events.stream;

  @override
  Future<bool> open(String id, {int rate = 24000, bool levels = false}) async {
    calls.add('open:$id');
    written[id] = [];
    return true;
  }

  @override
  Future<int> write(String id, Uint8List bytes) async {
    written[id]!.addAll(bytes);
    return 0;
  }

  @override
  Future<int> waiting(String id) async => 0;

  @override
  Future<void> end(String id) async => calls.add('end:$id');

  @override
  Future<void> stop() async => calls.add('stop');
}

/// DeepSeek, answering with the bytes of each text's UTF-8 (so order shows).
class FakeDeepSeek implements DeepSeekSpeech {
  FakeDeepSeek({this.fail});

  final DeepSeekSpeechError? fail;
  final asked = <String>[];
  bool closed = false;

  @override
  DeepSeekSpeechRoute get route => DeepSeekSpeechRoute.apiKey;

  @override
  Stream<Uint8List> synthesize(String text, {String voice = 'stella'}) async* {
    asked.add(text);
    if (fail case final error?) throw error;
    final bytes = Uint8List.fromList(text.codeUnits.expand((c) => [c & 0xFF, c >> 8]).toList());
    yield bytes.sublist(0, bytes.length ~/ 2);
    await Future<void>.delayed(Duration.zero);
    yield bytes.sublist(bytes.length ~/ 2);
  }

  @override
  void close() => closed = true;
}

class FakeOut implements SpeechOut {
  final added = <String>[];
  final _events = StreamController<SpeechOutEvent>.broadcast(sync: true);
  bool finished = false;
  bool stopped = false;
  bool _firing = false;
  final _later = <SpeechOutEvent>[];

  void emit(SpeechOutEvent event) {
    if (_firing) {
      _later.add(event);
      return;
    }
    _firing = true;
    try {
      _events.add(event);
      while (_later.isNotEmpty) {
        _events.add(_later.removeAt(0));
      }
    } finally {
      _firing = false;
    }
  }

  @override
  void add(String text) => added.add(text);

  @override
  void finish() => finished = true;

  @override
  void stop() {
    stopped = true;
    emit(const SpeechOutDone());
  }

  @override
  Stream<SpeechOutEvent> get events => _events.stream;

  @override
  bool get ended => stopped;
}
