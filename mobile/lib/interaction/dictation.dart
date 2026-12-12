import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:speech_to_text/speech_to_text.dart';

import '../data/api_client.dart';
import 'mac_dictation.dart';

typedef Transcript = void Function(String);

enum DictationStage {
  idle,
  opening,
  recording,
  stopping,
  uploading,
  recognizing,
  complete,
  failed
}

/// Android recognizers bound the duration of each listen. Keep a user-controlled
/// dictation open across those segments, retaining the best available draft.
class Dictation extends ChangeNotifier {
  Dictation({SpeechToText? speech, bool? supported})
      : _speech = speech ?? SpeechToText(),
        isSupported = supported ?? Platform.isAndroid;

  static Dictation? _owner;
  final SpeechToText _speech;
  final bool isSupported;
  Timer? _ticker;
  Timer? _restart;
  Timer? _waitForService;
  Stopwatch? _elapsed;
  final _chunks = <String>[];
  String _partial = '';
  static const _locale = 'zh-CN';
  static const _platform = MethodChannel('budong/speech_diagnostics');
  String _device = '';
  int _meterEvents = 0;
  String _statusCode = 'idle';
  String? _errorCode;
  int _resultCount = 0;
  Transcript? _commitDraft;
  MacDictation? _mac;
  Uint8List? _recordedWav;
  Future<void>? _cleanup;
  int _capturedBytes = 0;
  int? _nativeStopCode;
  DictationStage stage = DictationStage.idle;
  bool get canRetryUpload =>
      _recordedWav != null && stage == DictationStage.failed;
  bool get usingMac => _mac != null;
  bool full = false;
  bool hasDraft = false;
  bool _closed = false;
  bool _finishing = false;
  int _generation = 0;
  int _emptySegments = 0;
  int _segments = 0;
  int _segmentEpoch = 0;
  bool _segmentFinal = false;
  bool _pollingMeter = false;
  int _lastMeterMs = -120;

  bool starting = false;
  bool recording = false;
  bool listening = false;
  bool get finalizing => _finishing;
  double level = 0;
  String? error;

  String get diagnostic => usingMac
      ? 'Mac 普通话转写 · $_statusCode · 音频 $_capturedBytes 字节'
          '${_nativeStopCode == null ? '' : ' · 采集返回码 $_nativeStopCode'}'
          '${_errorCode == null ? '' : ' · $_errorCode'}'
      : 'Android STT · $_locale · $_statusCode · 分段 $_segments · 文本 $_resultCount · 音量 $_meterEvents'
          '${_errorCode == null ? '' : ' · $_errorCode'}$_device';

  String get preview =>
      [..._chunks, if (_partial.isNotEmpty) _partial].join(' ');
  Duration get elapsed => _elapsed?.elapsed ?? Duration.zero;

  void _notify() {
    if (!_closed) notifyListeners();
  }

  Future<void> begin(Transcript onDraft, {MacDictation? mac}) async {
    if (!isSupported || starting || recording || _finishing) return;
    if (_owner != null && _owner != this) {
      stage = DictationStage.failed;
      error = '上一段录音仍在释放麦克风，请稍后重试。';
      _notify();
      return;
    }
    _owner = this;
    final generation = ++_generation;
    starting = true;
    _commitDraft = onDraft;
    _chunks.clear();
    _partial = '';
    _mac = null;
    _recordedWav = null;
    _capturedBytes = 0;
    _nativeStopCode = null;
    _elapsed = null;
    stage = DictationStage.opening;
    full = hasDraft = false;
    level = 0;
    _segments = _emptySegments = _resultCount = _meterEvents = 0;
    _device = '';
    _statusCode = 'initializing';
    _errorCode = null;
    _lastMeterMs = -120;
    error = null;
    _notify();
    try {
      await _cleanup;
      if (_closed || generation != _generation) return;
      final macAvailable = mac != null && await mac.available();
      if (_closed || generation != _generation) return;
      if (macAvailable) {
        final backend = mac;
        _mac = backend;
        await backend.start().timeout(const Duration(seconds: 30));
        if (_closed || generation != _generation) return;
        recording = listening = true;
        _statusCode = 'recording';
        stage = DictationStage.recording;
        _elapsed = Stopwatch()..start();
        _ticker = Timer.periodic(const Duration(milliseconds: 300), (_) {
          unawaited(_updateMacMeter(backend, generation));
        });
        return;
      }
      final available = await _speech.initialize(
        options: [SpeechToText.androidNoBluetooth],
        onStatus: (status) => _owner?._status(status),
        onError: (failure) => _owner?._speechError(failure.errorMsg),
        finalTimeout: const Duration(milliseconds: 1200),
      ).timeout(const Duration(seconds: 30));
      if (_closed || generation != _generation) return;
      if (Platform.isAndroid) unawaited(_checkDevice(generation));
      if (!available) {
        final permitted = await _speech.hasPermission
            .timeout(
              const Duration(seconds: 3),
              onTimeout: () => false,
            )
            .catchError((Object _) => false);
        if (_closed || generation != _generation) return;
        _statusCode =
            permitted ? 'service_unavailable' : 'permission_unavailable';
        error = permitted
            ? '系统语音识别服务不可用。请检查平板是否启用了中文语音识别服务。'
            : '麦克风不可用。请在平板的应用权限中允许本应用使用麦克风。';
        return;
      }
      recording = true;
      stage = DictationStage.recording;
      _elapsed = Stopwatch()..start();
      _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
        if (elapsed >= const Duration(minutes: 3)) {
          unawaited(finish());
        } else {
          _notify();
        }
      });
      await _listen(generation);
    } catch (failure) {
      if (generation == _generation && !_closed) {
        _statusCode = 'initialize_failed';
        _errorCode = _code(failure);
        error = _message(failure, '无法启动语音识别，请检查麦克风权限或切换键盘。');
        if (_mac case final MacDictation backend) {
          await _releaseMic(backend);
        }
      }
    } finally {
      if (generation == _generation) {
        starting = false;
        if (!recording && !_finishing && error != null)
          stage = DictationStage.failed;
        if (!recording && !_finishing && _owner == this) _owner = null;
        _notify();
      }
    }
  }

  Future<void> _updateMacMeter(MacDictation backend, int generation) async {
    if (_pollingMeter) return;
    _pollingMeter = true;
    try {
      final status = await backend.status().timeout(const Duration(seconds: 1));
      if (!recording || generation != _generation) return;
      level = (status['level'] as num?)?.toDouble() ?? 0;
      _capturedBytes = (status['bytes'] as int?) ?? _capturedBytes;
      _nativeStopCode = status['readError'] as int?;
      full = status['full'] == true;
      if (full || _nativeStopCode != null) {
        level = 0;
        _elapsed?.stop();
        _ticker?.cancel();
      }
      if (!full && (_nativeStopCode != null || status['active'] == false)) {
        _statusCode = 'recording_interrupted';
        if (_capturedBytes < 6400) {
          error = '麦克风采集已中断，没有录到足够音频。';
        }
        unawaited(finish());
      } else {
        _notify();
      }
    } catch (_) {
      // A missing meter callback does not invalidate already captured audio.
    } finally {
      _pollingMeter = false;
    }
  }

  String _code(Object failure) => switch (failure) {
        ApiException(:final statusCode, :final code) => '$statusCode/$code',
        PlatformException(:final code) => code,
        _ => failure.runtimeType.toString(),
      };

  String _message(Object failure, String fallback) => switch (failure) {
        ApiException(code: 'timeout') => stage == DictationStage.uploading
            ? '录音上传超时，检查连接后可重试同一段录音。'
            : '等待 Mac 识别超时，可重试同一段录音。',
        TimeoutException() =>
          stage == DictationStage.stopping ? '等待麦克风停止超时，请重新录制。' : fallback,
        ApiException(:final message) => message,
        PlatformException(:final message) => message ?? fallback,
        _ => fallback,
      };

  Future<void> _checkDevice(int generation) async {
    try {
      final values = await _platform
          .invokeMapMethod<String, Object>('recognizer')
          .timeout(const Duration(seconds: 2));
      if (_closed || generation != _generation || values == null) return;
      _device = ' · Android SDK ${values['sdk']}'
          ' · 权限 ${values['permission'] == true ? '已授予' : '未授予'}'
          ' · 系统识别 ${values['available'] == true ? '可用' : '不可用'}'
          ' · 服务数 ${values['providers']}';
    } catch (_) {
      if (_closed || generation != _generation) return;
      _device = ' · 无法读取系统识别信息';
    }
    _notify();
  }

  Future<void> _listen(int generation) async {
    if (_closed || !recording || generation != _generation) return;
    _segments++;
    final segment = ++_segmentEpoch;
    _segmentFinal = false;
    _statusCode = 'requesting_listen';
    _waitForService?.cancel();
    _waitForService = Timer(const Duration(seconds: 7), () {
      if (!recording || generation != _generation) return;
      _errorCode = 'no_listen_callback';
      error = '已请求录音，但系统语音识别服务没有响应。请确认系统提供普通话识别。';
      unawaited(finish());
    });
    try {
      await _speech.listen(
        listenOptions: SpeechListenOptions(
          localeId: _locale,
          listenMode: ListenMode.dictation,
          partialResults: true,
          cancelOnError: false,
          pauseFor: const Duration(seconds: 7),
          listenFor: const Duration(seconds: 30),
          contextualPhrases: const [
            '协方差',
            '随机变量',
            '联合分布',
            '贝叶斯',
            '条件概率',
            '循环队列',
            '二叉树',
            '时间复杂度',
            '补码',
            '溢出',
            '寄存器',
            'front',
            'rear',
            'X',
            'Y',
          ],
        ),
        onResult: (result) {
          if (generation == _generation &&
              segment == _segmentEpoch &&
              !_closed &&
              (recording || _finishing)) {
            _waitForService?.cancel();
            _resultCount++;
            _segmentFinal |= result.finalResult;
            _statusCode =
                result.finalResult ? 'final_result' : 'partial_result';
            if (result.recognizedWords.trim().isNotEmpty) {
              _partial = result.recognizedWords.trim();
            }
            _notify();
          }
        },
        onSoundLevelChange: (value) {
          if (!recording ||
              generation != _generation ||
              segment != _segmentEpoch) return;
          _meterEvents++;
          final now = elapsed.inMilliseconds;
          if (now - _lastMeterMs < 120) return;
          _lastMeterMs = now;
          // The Android service uses relative dB values, not absolute loudness.
          level = ((value + 5) / 20).clamp(0.0, 1.0);
          _notify();
        },
      );
    } catch (failure) {
      if (recording && generation == _generation && !_closed) {
        _errorCode = failure.runtimeType.toString();
        error = '语音识别已中断，已识别内容可以继续编辑。';
        unawaited(finish());
      }
    }
  }

  void _status(String status) {
    if (usingMac || _closed || (!recording && !_finishing)) return;
    if (status == SpeechToText.listeningStatus ||
        status == SpeechToText.doneStatus) {
      _waitForService?.cancel();
    }
    if (!_finishing) _statusCode = status;
    listening = !_finishing && status == SpeechToText.listeningStatus;
    _notify();
    if (status == SpeechToText.doneStatus && recording && !_finishing) {
      _nextSegment();
    }
  }

  void _speechError(String code) {
    if (usingMac || (!recording && !starting) || _closed) return;
    _waitForService?.cancel();
    _errorCode = code;
    if (code.contains('no_match') || code.contains('speech_timeout')) {
      _nextSegment(empty: true);
      return;
    }
    error = code.contains('network')
        ? '系统语音识别网络异常，已识别内容将保留。'
        : code.contains('permission')
            ? '麦克风权限被拒绝，请在系统设置中重新授权。'
            : code.contains('language')
                ? '系统无法使用普通话识别，请检查中文语言包。'
                : code.contains('audio')
                    ? '系统无法录音，请检查麦克风是否被占用。'
                    : '语音识别已中断，已识别内容将保留。';
    unawaited(finish());
  }

  void _nextSegment({bool empty = false}) {
    if (!recording || (_restart?.isActive ?? false)) return;
    final generation = _generation;
    final wait = _segmentFinal || empty ? 350 : 1250;
    _restart = Timer(Duration(milliseconds: wait), () {
      if (!recording || generation != _generation) return;
      // Some providers issue a final result just after their "done" callback.
      // Keep it in the same segment until the next listen actually starts.
      if (_partial.isEmpty) {
        _emptySegments++;
      } else {
        _chunks.add(_partial);
        _partial = '';
        _emptySegments = 0;
      }
      if (_emptySegments >= 3 || _segments >= 24 || preview.length >= 3900) {
        if (_emptySegments >= 3) {
          error = '系统多次未识别到语音。请检查麦克风和系统普通话识别服务。';
        }
        unawaited(finish());
      } else {
        unawaited(_listen(generation));
      }
    });
  }

  Future<void> finish() async {
    if (_closed || _finishing || !recording) return;
    final generation = _generation;
    _finishing = true;
    recording = false;
    listening = false;
    _restart?.cancel();
    _waitForService?.cancel();
    _ticker?.cancel();
    _elapsed?.stop();
    stage = _mac == null ? DictationStage.recognizing : DictationStage.stopping;
    _statusCode = _mac == null ? 'recognizing' : 'stopping_mic';
    _notify();
    final backend = _mac;
    try {
      if (backend != null) {
        final wav = await backend.finish();
        if (!_current(generation)) return;
        _capturedBytes = wav.length - 44;
        await _transcribe(backend, wav, generation);
      } else {
        await _speech.stop().timeout(const Duration(seconds: 3));
        await Future<void>.delayed(const Duration(milliseconds: 1250));
      }
    } catch (failure) {
      if (!_current(generation)) return;
      _errorCode = _code(failure);
      error ??= _message(
          failure,
          stage == DictationStage.stopping
              ? '停止录音失败，请重新录制。'
              : '转写未完成，可以重试或改用键盘。');
      if (stage == DictationStage.stopping || backend == null) {
        await _releaseMic(backend);
      }
    }
    _complete(generation);
  }

  Future<void> retryUpload() async {
    final backend = _mac;
    final wav = _recordedWav;
    if (!canRetryUpload ||
        backend == null ||
        wav == null ||
        _closed ||
        starting ||
        recording ||
        _finishing ||
        _owner != null) return;
    final generation = ++_generation;
    _owner = this;
    _finishing = true;
    error = _errorCode = null;
    try {
      await _transcribe(backend, wav, generation);
    } catch (failure) {
      if (!_current(generation)) return;
      _errorCode = _code(failure);
      error = _message(failure, '转写未完成，可以重试或改用键盘。');
    }
    _complete(generation);
  }

  bool _current(int generation) => !_closed && generation == _generation;

  Future<void> _transcribe(
      MacDictation backend, Uint8List wav, int generation) async {
    _recordedWav = wav;
    stage = DictationStage.uploading;
    _statusCode = 'uploading';
    _notify();
    try {
      final result = await backend.transcribe(wav, onUploaded: () {
        if (!_current(generation) || stage != DictationStage.uploading) return;
        stage = DictationStage.recognizing;
        _statusCode = 'recognizing';
        _notify();
      });
      if (!_current(generation)) return;
      _partial = result;
      _recordedWav = null;
    } on ApiException catch (failure) {
      if (_current(generation) &&
          failure.statusCode >= 400 &&
          failure.statusCode < 500 &&
          failure.statusCode != 429) {
        _recordedWav = null;
      }
      rethrow;
    }
  }

  void _complete(int generation) {
    if (!_current(generation)) return;
    starting = _finishing = false;
    if (_owner == this) _owner = null;
    final result = preview.trim();
    if (result.isEmpty) {
      _statusCode = error == null ? 'no_transcript' : '${_statusCode}_failed';
      stage = DictationStage.failed;
      error ??= '没有识别到讲话，可以重试或切回键盘。';
    } else {
      _statusCode = error == null ? 'draft_ready' : 'partial_draft_ready';
      stage = DictationStage.complete;
      hasDraft = true;
      _commitDraft?.call(result);
    }
    if (!canRetryUpload) _commitDraft = null;
    _notify();
  }

  Future<void> _releaseMic(MacDictation? backend) async {
    try {
      if (backend != null) {
        await backend.cancel().timeout(const Duration(seconds: 4));
      } else {
        await _speech.cancel().timeout(const Duration(seconds: 3));
      }
    } catch (_) {
      // Release is bounded so a failing channel cannot block the input box.
    }
  }

  void cancel() {
    _generation++;
    final wasActive = starting || recording || _finishing;
    final ownsMic = _owner == this;
    final shouldRelease = ownsMic && wasActive;
    starting = recording = listening = _finishing = false;
    _restart?.cancel();
    _waitForService?.cancel();
    _ticker?.cancel();
    _elapsed?.stop();
    _chunks.clear();
    _partial = '';
    _recordedWav = null;
    _commitDraft = null;
    stage = DictationStage.idle;
    _statusCode = 'cancelled';
    _errorCode = null;
    error = null;
    if (shouldRelease && _cleanup == null) {
      _cleanup = _releaseMic(_mac).whenComplete(() {
        _cleanup = null;
        if (_owner == this && !starting && !recording && !_finishing) {
          _owner = null;
        }
      });
    } else if (ownsMic && _cleanup == null) {
      _owner = null;
    }
    _notify();
  }

  void clearDraftNotice() {
    if (!hasDraft) return;
    hasDraft = false;
    _notify();
  }

  @override
  void dispose() {
    _closed = true;
    cancel();
    super.dispose();
  }
}
