import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'speech_voice_source.dart';

/// Null until the saved reading voice is loaded. A new installation uses DeepSeek.
class SpeechVoiceSettingsController extends Notifier<SpeechVoiceSettings?> {
  static const _secure = FlutterSecureStorage();
  static const _defaults = SpeechVoiceSettings(source: SpeechVoiceSource.deepseek);

  // Keep the existing read-aloud keys and secure storage separate from plain preferences.
  static const _plainKey = 'speech_voice_v1';
  static const _openaiKey = 'speech_voice_openai_key';
  static const _headersKey = 'speech_voice_custom_headers';
  static const _presetKeysKey = 'speech_voice_preset_keys';

  @override
  SpeechVoiceSettings? build() {
    _loaded = _load();
    return null;
  }

  late Future<void> _loaded;

  /// The settings once they have been read (the defaults when nothing could be).
  Future<SpeechVoiceSettings> ready() async {
    await _loaded;
    return state ?? _defaults;
  }

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_plainKey);
      var settings = SpeechVoiceSettings.fromPlain(raw == null ? null : jsonDecode(raw), defaults: _defaults);
      try {
        final keys = await _secure.read(key: _presetKeysKey);
        final decoded = keys == null ? null : jsonDecode(keys);
        settings = settings.copyWith(
          openaiKey: await _secure.read(key: _openaiKey) ?? '',
          customHeaders: await _secure.read(key: _headersKey) ?? '',
          presetKeys: {
            if (decoded is Map)
              for (final MapEntry(:key, :value) in decoded.entries)
                if (key is String && value is String) key: value,
          },
        );
      } on Object {
        // No secure storage (tests, a broken keystore): no keys, nothing else lost.
      }
      if (ref.mounted && state == null) state = settings;
    } on Object {
      if (ref.mounted && state == null) state = _defaults;
    }
  }

  Future<void> update(SpeechVoiceSettings next) async {
    final before = state;
    state = next;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_plainKey, jsonEncode(next.plain()));
    try {
      if (before?.openaiKey != next.openaiKey) await _secure.write(key: _openaiKey, value: next.openaiKey);
      if (before?.customHeaders != next.customHeaders) await _secure.write(key: _headersKey, value: next.customHeaders);
      if (!mapEquals(before?.presetKeys, next.presetKeys)) {
        await _secure.write(key: _presetKeysKey, value: jsonEncode(next.presetKeys));
      }
    } on Object {
      // Kept for this run only.
    }
  }
}

final speechVoiceSettingsProvider = NotifierProvider<SpeechVoiceSettingsController, SpeechVoiceSettings?>(
  SpeechVoiceSettingsController.new,
);
