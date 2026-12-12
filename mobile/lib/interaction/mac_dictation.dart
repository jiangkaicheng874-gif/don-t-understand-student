import 'dart:async';

import 'package:flutter/services.dart';

import '../data/api_client.dart';

class MacDictation {
  const MacDictation(this.client, this.sessionId);
  final ApiClient client;
  final int sessionId;
  static const _recorder = MethodChannel('budong/teaching_recording');

  String get _path => '/sessions/$sessionId/dictation';

  Future<bool> available() async {
    try {
      final result =
          await client.get(_path).timeout(const Duration(seconds: 2));
      return result is! Map || result['available'] != false;
    } on TimeoutException {
      return true;
    } on ApiException catch (error) {
      if (error.code == 'unavailable' ||
          error.code == 'timeout' ||
          error.code == 'invalid_response' ||
          error.statusCode >= 500) {
        // A temporary probe failure must not divert capture to Android STT.
        return true;
      }
      if (error.statusCode == 405) return false;
      rethrow;
    }
  }

  Future<void> start() => _recorder.invokeMethod<void>('start');

  Future<Map<String, Object?>> status() async =>
      await _recorder.invokeMapMethod<String, Object>('status') ?? const {};

  Future<void> cancel() => _recorder.invokeMethod<void>('cancel');

  Future<Uint8List> finish() async {
    final wav = await _recorder
        .invokeMethod<Uint8List>('finish')
        .timeout(const Duration(seconds: 5));
    if (wav == null || wav.length < 6444) {
      throw PlatformException(
          code: 'recording_missing', message: '没有录到足够音频，请说完一句后重试。');
    }
    return wav;
  }

  Future<String> transcribe(Uint8List wav,
      {required void Function() onUploaded}) async {
    final body = await client.postWav(_path, wav, onUploaded: onUploaded);
    final text = body is Map ? body['text'] : null;
    if (text is! String || text.trim().isEmpty) {
      throw const ApiException(422, 'dictation_no_words', '没有识别出文字，请重试。');
    }
    return text.trim();
  }
}
