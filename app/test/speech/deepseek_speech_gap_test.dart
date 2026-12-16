// Account-backed reading may be unavailable on the current connection even
// when the user is signed in. The reader should surface that distinction.

import 'package:dsh_app/l10n/l10n.dart';
import 'package:dsh_app/speech/deepseek_speech.dart';
import 'package:dsh_app/speech/speech_out.dart';
import 'package:dsh_app/ui/speech/speech_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'speech_fakes.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  for (final failure in [DeepSeekSpeechFailure.accountUnusable, DeepSeekSpeechFailure.noCredential]) {
    test('read-aloud reports ${failure.name} before playback', () async {
      final audio = FakeAudio();
      addTearDown(audio.dispose);
      final out = DeepSeekOut(() async => null, audio, gap: () => failure);
      final result = out.events.first;
      out
        ..add('你好。')
        ..finish();
      final error = (await result as SpeechOutFailed).error;
      expect(error, isA<DeepSeekSpeechError>().having((e) => e.failure, 'failure', failure));
      expect(audio.calls, isEmpty);
      final l10n = appL10n;
      expect(
        speechErrorText(l10n, error),
        failure == DeepSeekSpeechFailure.accountUnusable ? l10n.speechAccountUnusable : l10n.speechNoCredential,
      );
    });
  }
}
