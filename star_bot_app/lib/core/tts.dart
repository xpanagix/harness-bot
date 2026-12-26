import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:path_provider/path_provider.dart';

enum TtsFailure { none, engine, synthesis }

class TtsService {
  TtsService._();

  static final FlutterTts _tts = FlutterTts();
  static final Dio _server = Dio();
  static const MethodChannel _audio = MethodChannel('starbot/audio');
  static final ValueNotifier<String> speakingId = ValueNotifier<String>('');
  static final ValueNotifier<int> _failureTick = ValueNotifier<int>(0);
  static bool _configured = false;
  static int _generation = 0;
  static TtsFailure lastFailure = TtsFailure.none;
  static int _failureGeneration = -1;

  static String _serverBaseUrl = '';
  static String _serverToken = '';
  static bool _audioBound = false;
  static int _audioGeneration = -1;
  static String _pendingText = '';
  static double _pendingRate = 0.5;
  static String _pendingId = '';
  static int _pendingGeneration = -1;
  static int _systemStartedGeneration = -1;
  static bool _fallbackStarted = false;
  // Google TTS tries its online voice and only fails after ~7s when the
  // device has no Chinese voice pack; remember that and skip it next time.
  static final Set<String> _brokenLanguages = {};

  static bool get isSpeaking => speakingId.value.isNotEmpty;

  static bool get _serverReady => _serverBaseUrl.isNotEmpty;

  static String? get failureHint => switch (lastFailure) {
    TtsFailure.synthesis => '语音合成失败，请检查后端语音服务或系统语音包',
    TtsFailure.engine => '没有可用的语音引擎，无法朗读',
    TtsFailure.none => null,
  };

  /// Points the fallback voice at the backend currently configured in
  /// Settings. Called on startup and whenever the connection changes.
  static void configureServer({
    required String baseUrl,
    required String token,
  }) {
    final normalized = baseUrl.trim().replaceAll(RegExp(r'/+$'), '');
    _serverBaseUrl = normalized;
    _serverToken = token.trim();
  }

  static Future<void> _configure() async {
    if (_configured) return;
    _configured = true;
    _tts.setCompletionHandler(_finishSystem);
    _tts.setCancelHandler(_finishSystem);
    _tts.setStartHandler(() {
      _systemStartedGeneration = _pendingGeneration;
    });
    _tts.setErrorHandler((dynamic message) {
      debugPrint('TTS error: $message');
      final generation = _pendingGeneration;
      if (generation != _generation) return;
      // The engine also reports the cancellation we issued to make room for
      // the server voice; that is not a failure of the current utterance.
      if (_fallbackStarted) return;
      if (isSpeaking && _serverReady) {
        unawaited(_speakFromServer(generation));
      } else {
        _fail(TtsFailure.synthesis);
      }
    });
    try {
      // Android holds the speak() result until completion when this is true,
      // and never resolves it on a synthesis error. Playback state is driven
      // by the completion/cancel/error handlers instead.
      await _tts.awaitSpeakCompletion(false);
    } catch (_) {}
  }

  static void _bindAudio() {
    if (_audioBound) return;
    _audioBound = true;
    _audio.setMethodCallHandler((call) async {
      if (call.method != 'completed' && call.method != 'error') return;
      if (_audioGeneration != _generation) return;
      if (call.method == 'error') {
        _fail(TtsFailure.synthesis);
      } else {
        _finish();
      }
    });
  }

  static void _fail(TtsFailure failure) {
    lastFailure = failure;
    _failureGeneration = _generation;
    _failureTick.value += 1;
    _finish();
  }

  /// Reports an engine error for the utterance currently being spoken. The
  /// listener detaches itself on error, completion, cancellation, or when a
  /// new utterance starts.
  static void listenFailure(void Function(TtsFailure failure) onFailure) {
    if (!isSpeaking) return;
    final tick = _failureTick.value;
    late final void Function() onError;
    late final void Function() onStopped;
    void detach() {
      _failureTick.removeListener(onError);
      speakingId.removeListener(onStopped);
    }

    onError = () {
      if (_failureTick.value == tick) return;
      detach();
      onFailure(lastFailure);
    };
    onStopped = () {
      if (isSpeaking) return;
      detach();
    };
    _failureTick.addListener(onError);
    speakingId.addListener(onStopped);
  }

  static void _finish() {
    speakingId.value = '';
  }

  /// System callbacks can arrive after the server fallback has taken over the
  /// utterance, so only the active voice source may end the speaking state.
  static void _finishSystem() {
    if (_fallbackStarted) return;
    _finish();
  }

  static String _languageFor(String text) {
    var cjk = 0;
    for (final rune in text.runes) {
      if ((rune >= 0x4E00 && rune <= 0x9FFF) ||
          (rune >= 0x3400 && rune <= 0x4DBF)) {
        cjk += 1;
      }
    }
    return cjk / text.runes.length >= 0.1 ? 'zh-CN' : 'en-US';
  }

  /// Returns true when playback actually started. Use [listenFailure] to learn
  /// about engine errors that arrive after this returns.
  static Future<bool> speak(
    String text, {
    double rate = 0.5,
    String id = '',
  }) async {
    final plain = plainText(text);
    if (plain.isEmpty) return false;
    if (isSpeaking) await stop();
    final generation = ++_generation;
    lastFailure = TtsFailure.none;
    _failureGeneration = -1;
    _pendingText = plain;
    _pendingRate = rate;
    _pendingId = id;
    _pendingGeneration = generation;
    _systemStartedGeneration = -1;
    _fallbackStarted = false;
    try {
      await _configure();
      final language = _languageFor(plain);
      if (_serverReady && _brokenLanguages.contains(language)) {
        return await _speakFromServer(generation);
      }
      final available = await _tts.isLanguageAvailable(language);
      if (available == false) {
        // Some engines report the language as missing while still speaking
        // with the default voice, so try anyway and let speak() decide.
        debugPrint('TTS reports language unavailable: $language');
      }
      await _tts.setLanguage(language);
      await _tts.setSpeechRate(rate.clamp(0.2, 1.0));
      await _tts.setPitch(1.0);
      await _tts.setVolume(1.0);
      if (generation != _generation) return false;
      speakingId.value = id;
      final result = await _tts.speak(plain);
      if (generation != _generation) return false;
      if (_failureGeneration == generation) return false;
      if (result != 1 && result != true) {
        return await _speakFromServer(generation);
      }
      // Google TTS can sit in its online retry loop for seconds without ever
      // starting. Give local voices a moment, then fall back in parallel.
      Timer(const Duration(milliseconds: 1500), () {
        if (generation != _generation ||
            !isSpeaking ||
            _systemStartedGeneration == generation ||
            _fallbackStarted ||
            !_serverReady) {
          return;
        }
        unawaited(_speakFromServer(generation));
      });
      return true;
    } catch (error) {
      debugPrint('TTS failed: $error');
      if (generation != _generation) return false;
      return _speakFromServer(generation);
    }
  }

  static Future<bool> _speakFromServer(int generation) async {
    if (generation != _generation || _fallbackStarted) return false;
    final text = _pendingText;
    if (text.isEmpty || !_serverReady) {
      _fail(TtsFailure.synthesis);
      return false;
    }
    _fallbackStarted = true;
    _brokenLanguages.add(_languageFor(text));
    try {
      // Cancel a system utterance that is still retrying; its cancel handler
      // clears the speaking state, so set it again below.
      await _tts.stop();
    } catch (_) {}
    if (generation != _generation) return false;
    speakingId.value = _pendingId;
    try {
      await _audio.invokeMethod('stop');
    } catch (_) {}
    try {
      final response = await _server.post<List<int>>(
        '$_serverBaseUrl/v1/tts',
        data: {'text': text, 'rate': _pendingRate},
        options: Options(
          responseType: ResponseType.bytes,
          headers: {
            if (_serverToken.isNotEmpty)
              'Authorization': 'Bearer $_serverToken',
          },
          sendTimeout: const Duration(seconds: 20),
          receiveTimeout: const Duration(seconds: 60),
        ),
      );
      if (generation != _generation) return false;
      final bytes = response.data;
      if (bytes == null || bytes.isEmpty) {
        _fail(TtsFailure.synthesis);
        return false;
      }
      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/starbot_tts.mp3');
      await file.writeAsBytes(bytes, flush: true);
      if (generation != _generation) return false;
      _audioGeneration = generation;
      _bindAudio();
      final playing = await _audio.invokeMethod<bool>('play', {
        'path': file.path,
      });
      if (playing != true) {
        _fail(TtsFailure.synthesis);
        return false;
      }
      return true;
    } catch (error) {
      debugPrint('Server TTS failed: $error');
      if (generation == _generation) _fail(TtsFailure.synthesis);
      return false;
    }
  }

  static Future<void> stop() async {
    _generation += 1;
    _audioGeneration = -1;
    _finish();
    try {
      await _tts.stop();
    } catch (_) {}
    try {
      await _audio.invokeMethod('stop');
    } catch (_) {}
  }

  static String plainText(String raw) {
    var text = raw.replaceAll(RegExp(r'```[\s\S]*?```'), ' ');
    text = text.replaceAll(RegExp(r'`[^`]*`'), ' ');
    text = text.replaceAll(RegExp(r'!\[[^\]]*\]\([^)]*\)'), ' ');
    text = text.replaceAllMapped(
      RegExp(r'\[([^\]]+)\]\([^)]*\)'),
      (match) => match.group(1) ?? '',
    );
    text = text.replaceAll(RegExp(r'https?://\S+'), ' ');
    text = text.replaceAll(RegExp(r'^\s{0,3}#{1,6}\s*', multiLine: true), '');
    text = text.replaceAll(RegExp(r'^\s{0,3}>\s?', multiLine: true), '');
    text = text.replaceAll(RegExp(r'^\s*\|.*\|\s*$', multiLine: true), ' ');
    text = text.replaceAll(RegExp(r'[*_~]{1,3}'), '');
    text = text.replaceAll(RegExp(r'\n{3,}'), '\n\n');
    text = text.replaceAll(RegExp(r'[ \t]{2,}'), ' ');
    final trimmed = text.trim();
    if (trimmed.length <= 6000) return trimmed;
    return '${trimmed.substring(0, 6000)}…';
  }
}
