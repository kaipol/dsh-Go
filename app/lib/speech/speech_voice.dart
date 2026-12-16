// Android system TTS and downloaded sentence playback share `dsh/speech_voice`.

import 'dart:async';
import 'dart:collection';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show CharacterRange;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import 'deepseek_speech.dart';
import 'speech_voice_source.dart';

enum SpeechVoiceEventType {
  start,
  range,
  done,
  stopped,
  error,

  /// The external voice failed for this sentence; the phone's own reads it.
  fallback,
}

class SpeechVoiceEvent {
  const SpeechVoiceEvent(this.type, this.id, {this.start, this.end, this.loudness});

  final SpeechVoiceEventType type;
  final String id;

  /// For [SpeechVoiceEventType.range]: the characters being spoken now.
  final int? start;
  final int? end;

  /// Playback levels for a downloaded WAV, one per 40 ms.
  final List<double>? loudness;
}

class SpeechVoice {
  SpeechVoice([MethodChannel? channel]) : _channel = channel ?? const MethodChannel('dsh/speech_voice') {
    _channel.setMethodCallHandler(_heard);
  }

  final MethodChannel _channel;
  final _events = StreamController<SpeechVoiceEvent>.broadcast();

  static const pitch = 1.12;
  static const rate = 1.0;

  Stream<SpeechVoiceEvent> get events => _events.stream;

  Future<void> _heard(MethodCall call) async {
    if (call.method != 'event') return;
    final args = call.arguments;
    if (args is! Map) return;
    final type = SpeechVoiceEventType.values.asNameMap()[args['type']];
    final id = args['id'];
    if (type == null || id is! String) return;
    _events.add(
      SpeechVoiceEvent(type, id, start: (args['start'] as num?)?.toInt(), end: (args['end'] as num?)?.toInt()),
    );
  }

  /// Whether the phone's engine can speak [language] (starting it the first time).
  Future<bool> ready({String language = 'zh-CN'}) async {
    try {
      return await _channel.invokeMethod<bool>('ready', {'language': language}) ?? false;
    } on Object {
      return false;
    }
  }

  /// Queues [text] under [id] in the phone's voice, or replaces what it is saying with [flush].
  Future<bool> speak(String id, String text, {bool flush = false}) async {
    try {
      return await _channel.invokeMethod<bool>('speak', {
            'id': id,
            'text': text,
            'flush': flush,
            'pitch': pitch,
            'rate': rate,
          }) ??
          false;
    } on Object {
      return false;
    }
  }

  /// Plays one fetched sentence from [path] under [id].
  Future<bool> play(String id, String path) async {
    try {
      return await _channel.invokeMethod<bool>('play', {'id': id, 'path': path}) ?? false;
    } on Object {
      return false;
    }
  }

  Future<void> stop() async {
    try {
      await _channel.invokeMethod<void>('stop');
    } on Object {
      // Nothing was speaking, or there is no engine.
    }
  }

  void dispose() {
    _channel.setMethodCallHandler(null);
    unawaited(_events.close());
  }
}

final speechVoiceProvider = Provider<SpeechVoice>((ref) {
  final voice = SpeechVoice();
  ref.onDispose(voice.dispose);
  return voice;
});

/// Where fetched requests go out, and where their audio waits to be played; tests answer both.
final speechVoiceClientProvider = Provider<http.Client Function()>((ref) => http.Client.new);
final speechVoiceFolderProvider = Provider<Future<Directory> Function()>((ref) => getTemporaryDirectory);

class _Line {
  _Line(this.id, this.text, this.generation, this.audio);

  final String id;
  final String text;
  final int generation;
  final Future<SpeechVoiceAudio?> audio;
}

// A configured HTTP voice can answer with a second URL. A late response from
// a closed transport must not start a new request for an abandoned sentence.
class _VoiceDownload extends http.BaseClient {
  _VoiceDownload(this.client);

  final http.Client client;
  final cancelled = Completer<void>();
  bool _closed = false;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    if (_closed) throw const SpeechVoiceError('cancelled');
    return client.send(request);
  }

  void cancel() {
    cancelled.complete();
    close();
  }

  @override
  void close() {
    if (_closed) return;
    _closed = true;
    client.close();
  }
}

/// Fetch sentences ahead of playback and read them in order. If an external
/// request or clip fails, the phone's own voice can read the same sentence.
class SpeechVoicePlayer {
  SpeechVoicePlayer(this._voice, this._client, this._folder, [this._deepseek]) {
    _native = _voice.events.listen(_heard);
  }

  final SpeechVoice _voice;
  final http.Client Function() _client;
  final Future<Directory> Function() _folder;

  /// Who pays for DeepSeek's voice, asked per sentence (an account may sign in or out).
  final DeepSeekSpeechResolver? _deepseek;
  late final StreamSubscription<SpeechVoiceEvent> _native;
  final _events = StreamController<SpeechVoiceEvent>.broadcast();

  SpeechVoiceSettings _settings = const SpeechVoiceSettings();
  final _stops = StreamController<void>.broadcast(sync: true);
  bool _phoneReady = false;
  Future<void> _phoneLines = Future.value();
  int _generation = 0;
  // Preview files must stay distinct until native admission completes.
  static int _previews = 0;
  // Private native receipts distinguish the parts of a single failed external line.
  static const _fallbackPrefix = 'speech-fallback-';
  static int _fallbackSerial = 0;
  void Function(SpeechVoiceEvent)? _fallbackReceipt;
  bool _pumping = false;
  final _queue = Queue<_Line>();
  final _downloads = <_VoiceDownload>{};
  final _ends = <String, Completer<void>>{};
  final _loudness = <String, List<double>>{};
  final _files = <String, File>{};
  var _cut = Completer<void>();

  /// Why the last fetched sentence failed, for the settings page.
  String? lastError;

  Stream<SpeechVoiceEvent> get events => _events.stream;

  /// The settings to speak with from now on; a different source cuts what is under way.
  set settings(SpeechVoiceSettings next) {
    if (next.source != _settings.source) stop();
    _settings = next;
  }

  /// Whether [next] can speak now: the engine for the phone's voice; for an
  /// external one, that it is filled in (and the phone's voice warms up as its stand-in).
  Future<bool> ready(SpeechVoiceSettings next) async {
    settings = next;
    if (next.source == SpeechVoiceSource.system) return _phoneReady = await _voice.ready();
    unawaited(_voice.ready().then((ok) => _phoneReady = ok));
    if (next.source == SpeechVoiceSource.deepseek) {
      final speech = await _deepseek?.call();
      speech?.close();
      return speech != null;
    }
    return next.configured;
  }

  /// Start the system engine without interrupting playback.
  Future<bool> warmPhone() async => _phoneReady = await _voice.ready();

  /// With [flush], discard earlier sentences before queuing [text].
  void speak(String id, String text, {bool flush = false}) {
    if (flush) stop();
    if (_settings.source == SpeechVoiceSource.system) {
      // In order, each after the engine is up; a line it won't take ends as
      // an error, or whoever waits for its end would wait for good.
      final generation = _generation;
      _phoneLines = _phoneLines.then((_) async {
        if (generation != _generation) return;
        if (!_phoneReady) await warmPhone();
        if (generation != _generation) return;
        final accepted = await _voice.speak(id, text, flush: flush);
        if (!accepted && generation == _generation && !_events.isClosed) {
          _events.add(SpeechVoiceEvent(SpeechVoiceEventType.error, id));
        }
      });
      return;
    }
    _queue.add(_Line(id, text, _generation, _fetch(_settings, text)));
    unawaited(_pump());
  }

  /// Silence now: nothing queued plays, nothing on its way is waited for.
  void stop() {
    _generation++;
    // A retired native admission can answer after the next generation has started.
    _phoneLines = Future.value();
    _queue.clear();
    for (final download in _downloads) {
      download.cancel();
    }
    _downloads.clear();
    for (final end in _ends.values) {
      if (!end.isCompleted) end.complete();
    }
    _ends.clear();
    if (!_cut.isCompleted) _cut.complete();
    _cut = Completer<void>();
    if (!_stops.isClosed) _stops.add(null);
    unawaited(_voice.stop());
  }

  /// Says [text] with [next] at once, for the person to hear what they set up.
  /// Null when it played; else why not.
  Future<String?> preview(SpeechVoiceSettings next, String text) async {
    settings = next;
    stop();
    final generation = _generation;
    final id = 'preview-${++_previews}';
    if (next.source == SpeechVoiceSource.system) {
      final ready = await _voice.ready();
      if (generation != _generation) return 'cancelled';
      if (!ready) return 'no-phone-voice';
      final accepted = await _voice.speak(id, text, flush: true);
      if (generation != _generation) return 'cancelled';
      return accepted ? null : 'no-phone-voice';
    }
    if (!next.configured) return 'not-set-up';
    try {
      final audio = await _download(next, text);
      if (generation != _generation) return 'cancelled';
      final file = await _write(id, audio);
      _files[id] = file;
      if (generation != _generation) return 'cancelled';
      final accepted = await _voice.play(id, file.path);
      if (generation != _generation) return 'cancelled';
      return accepted ? null : 'cannot play ${audio.ext}';
    } on SpeechVoiceError catch (error) {
      return generation == _generation ? error.reason : 'cancelled';
    } finally {
      // Android opens the descriptor before play answers. A refusal or stop
      // may send no terminal event, so the temporary file can be deleted here.
      _finish(id);
    }
  }

  Future<SpeechVoiceAudio?> _fetch(SpeechVoiceSettings settings, String text) async {
    final generation = _generation;
    try {
      final audio = await _download(settings, text);
      if (generation == _generation) lastError = null;
      return audio;
    } on SpeechVoiceError catch (error) {
      if (generation == _generation) lastError = error.reason;
      return null;
    }
  }

  Future<SpeechVoiceAudio> _download(SpeechVoiceSettings settings, String text) async {
    if (settings.source == SpeechVoiceSource.deepseek) {
      try {
        return await fetchDeepSeekVoiceAudio(settings, text, _deepseek, stopped: _stops.stream);
      } on http.ClientException catch (error) {
        throw SpeechVoiceError(error.message);
      }
    }
    final download = _VoiceDownload(_client());
    try {
      final audio = fetchSpeechVoiceAudio(settings, text, download);
      _downloads.add(download);
      return await Future.any([
        audio,
        download.cancelled.future.then<SpeechVoiceAudio>((_) => throw const SpeechVoiceError('cancelled')),
      ]);
    } on http.ClientException catch (error) {
      throw SpeechVoiceError(error.message);
    } finally {
      _downloads.remove(download);
      download.close();
    }
  }

  Future<File> _write(String id, SpeechVoiceAudio audio) async {
    final file = File('${(await _folder()).path}/speech-voice-$id.${audio.ext}');
    await file.writeAsBytes(audio.bytes, flush: true);
    return file;
  }

  Future<void> _pump() async {
    if (_pumping) return;
    _pumping = true;
    try {
      while (_queue.isNotEmpty) {
        final line = _queue.removeFirst();
        if (line.generation != _generation) continue;
        final cut = _cut.future;
        SpeechVoiceAudio? audio;
        // Complete with nothing: the long-lived cut keeps every race's result
        // until the next stop, and the audio bytes shouldn't stay with it.
        await Future.any([
          line.audio.then<void>((a) {
            audio = a;
          }),
          cut,
        ]);
        if (line.generation != _generation) continue;
        final end = _ends[line.id] = Completer<void>();
        try {
          var started = false;
          if (audio case final fetched?) {
            try {
              final file = await _write(line.id, fetched);
              _files[line.id] = file;
              if (line.generation != _generation) continue;
              if (fetched.ext == 'wav') {
                if (speechWavLevels(fetched.bytes) case final levels?) _loudness[line.id] = levels;
              }
              started = await _voice.play(line.id, file.path);
            } on FileSystemException {
              started = false;
            }
          }
          if (line.generation != _generation) continue;
          if (!started && !_phoneReady) {
            // The phone may still be starting when the first external line fails.
            await Future.any([warmPhone(), cut]);
            if (line.generation != _generation) continue;
          }
          if (!started && _phoneReady) {
            _events.add(SpeechVoiceEvent(SpeechVoiceEventType.fallback, line.id));
            if (line.text.length > _systemSpeechLimit) {
              await _speakLongFallback(line);
              continue;
            }
            started = await Future.any([_voice.speak(line.id, line.text), cut.then((_) => false)]);
            if (line.generation != _generation) continue;
          }
          if (!started) {
            _events.add(SpeechVoiceEvent(SpeechVoiceEventType.error, line.id));
          } else {
            await end.future.timeout(const Duration(minutes: 1), onTimeout: () {});
          }
        } finally {
          _finish(line.id);
        }
      }
    } finally {
      _pumping = false;
    }
  }

  /// One paid request has already failed. Admit one short native utterance at
  /// a time; the page and any reader keep the original ID until the last one.
  Future<void> _speakLongFallback(_Line line) async {
    var announced = false;
    var offset = 0;
    try {
      // Use the reader's normal group size under the existing one-minute
      // watchdog. A 3999-unit utterance can take many minutes to say.
      for (final part in systemSpeechParts(line.text, limit: 120)) {
        final nativeId = '$_fallbackPrefix${++_fallbackSerial}';
        final end = _ends[line.id] = Completer<void>();
        var result = SpeechVoiceEventType.error;
        void finish(SpeechVoiceEventType type) {
          if (end.isCompleted) return;
          result = type;
          end.complete();
        }

        Timer? watchdog;
        void progress() {
          watchdog?.cancel();
          watchdog = Timer(const Duration(minutes: 1), () => finish(SpeechVoiceEventType.error));
        }

        _fallbackReceipt = (event) {
          if (event.id != nativeId || end.isCompleted || line.generation != _generation) return;
          switch (event.type) {
            case SpeechVoiceEventType.start:
              progress();
              if (announced) return;
              announced = true;
              _events.add(SpeechVoiceEvent(event.type, line.id));
            case SpeechVoiceEventType.range:
              progress();
              _events.add(
                SpeechVoiceEvent(
                  event.type,
                  line.id,
                  start: event.start == null ? null : offset + event.start!,
                  end: event.end == null ? null : offset + event.end!,
                ),
              );
            case SpeechVoiceEventType.done || SpeechVoiceEventType.stopped || SpeechVoiceEventType.error:
              finish(event.type);
            case SpeechVoiceEventType.fallback:
              break;
          }
        };
        progress();
        unawaited(
          _voice.speak(nativeId, part).then((ok) {
            if (!ok) finish(SpeechVoiceEventType.error);
          }),
        );
        await end.future;
        watchdog?.cancel();
        if (line.generation != _generation) {
          if (!_events.isClosed) _events.add(SpeechVoiceEvent(SpeechVoiceEventType.stopped, line.id));
          return;
        }
        if (result != SpeechVoiceEventType.done) {
          _events.add(SpeechVoiceEvent(result, line.id));
          return;
        }
        offset += part.length;
      }
      _events.add(SpeechVoiceEvent(SpeechVoiceEventType.done, line.id));
    } finally {
      _fallbackReceipt = null;
    }
  }

  void _heard(SpeechVoiceEvent event) {
    if (event.id.startsWith(_fallbackPrefix)) {
      _fallbackReceipt?.call(event);
      return;
    }
    switch (event.type) {
      case SpeechVoiceEventType.start:
        _events.add(SpeechVoiceEvent(event.type, event.id, loudness: _loudness[event.id]));
        return;
      case SpeechVoiceEventType.done || SpeechVoiceEventType.stopped || SpeechVoiceEventType.error:
        final end = _ends.remove(event.id);
        if (end != null && !end.isCompleted) end.complete();
      case SpeechVoiceEventType.range || SpeechVoiceEventType.fallback:
        break;
    }
    _events.add(event);
  }

  void _finish(String id) {
    _ends.remove(id);
    _loudness.remove(id);
    final file = _files.remove(id);
    if (file != null) unawaited(file.delete().then((_) {}, onError: (Object _) {}));
  }

  void dispose() {
    stop();
    unawaited(_native.cancel());
    unawaited(_stops.close());
    unawaited(_events.close());
  }
}

final speechSpeakerProvider = Provider<SpeechVoicePlayer>((ref) {
  final speaker = SpeechVoicePlayer(
    ref.watch(speechVoiceProvider),
    ref.watch(speechVoiceClientProvider),
    ref.watch(speechVoiceFolderProvider),
    ref.watch(deepSeekSpeechProvider),
  );
  ref.onDispose(speaker.dispose);
  return speaker;
});

// Android 9 rejects even exactly getMaxSpeechInputLength() (4000 UTF-16 units).
const _systemSpeechLimit = 3999;
final _sentenceEnd = RegExp(r'[。！？!?…~～]');

/// Lossless, bounded text for the phone synthesizer. Keep a written character
/// in one utterance when it fits, preferring complete sentences.
Iterable<String> systemSpeechParts(String text, {int limit = _systemSpeechLimit}) sync* {
  for (var start = 0; start < text.length;) {
    var end = text.length;
    if (end - start > limit) {
      end = start + limit;
      final whole = CharacterRange.at(text, end).stringBeforeLength;
      if (whole > start) {
        final stop = _sentenceEnd.allMatches(text.substring(start, whole)).lastOrNull;
        end = stop == null ? whole : text.length - CharacterRange.at(text, start + stop.end).stringAfterLength;
      } else if ((text.codeUnitAt(end - 1) & 0xfc00) == 0xd800) {
        // One grapheme exceeds the native limit. Keep its Unicode scalars intact.
        end--;
      }
    }
    yield text.substring(start, end);
    start = end;
  }
}
