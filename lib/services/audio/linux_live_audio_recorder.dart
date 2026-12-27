import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import '../auto_record/auto_record_settings.dart';
import 'live_audio_recorder.dart';

/// Linux recorder built on ffmpeg's PulseAudio input, which also works on
/// PipeWire through pipewire-pulse. The mic and the default output monitor
/// are mixed into one file.
///
/// Source changes and pauses are handled by closing the current segment and
/// opening a new one with a different input set. The segments are joined
/// with ffmpeg's concat demuxer when the recording stops.
class LinuxLiveAudioRecorder implements LiveAudioRecorder {
  LinuxLiveAudioRecorder._();

  static Future<LinuxLiveAudioRecorder> probe() async {
    final ffmpeg = await Process.run('ffmpeg', ['-version']);
    if (ffmpeg.exitCode != 0) {
      throw StateError('ffmpeg is not installed');
    }
    final pactl = await Process.run('pactl', ['info']);
    if (pactl.exitCode != 0) {
      throw StateError('PulseAudio/PipeWire is not reachable via pactl');
    }
    return LinuxLiveAudioRecorder._();
  }

  final StreamController<double> _level = StreamController<double>.broadcast();

  Process? _proc;
  StreamSubscription<List<int>>? _levelSub;
  final List<String> _segments = <String>[];
  late String _finalPath;
  late String _workDir;
  bool _active = false;
  bool _paused = false;
  bool _mic = true;
  SystemAudioMode _system = SystemAudioMode.off;

  @override
  bool get supportsSystemAudio => true;

  @override
  bool get supportsProcessLoopback => false;

  @override
  bool get supportsVideo => false;

  @override
  bool get supportsLiveMicToggle => true;

  @override
  Stream<double> get audioLevel => _level.stream;

  @override
  Future<bool> isRecording() async => _active && !_paused;

  @override
  Future<bool> hasMicPermission() async => true;

  @override
  Future<bool> requestMicPermission() async => true;

  @override
  Future<bool> requestSystemPermission() async => true;

  @override
  Future<List<int>> findProcessPids({
    String? exePath,
    required String matchKey,
    required AllowlistKind kind,
  }) async =>
      const <int>[];

  @override
  Future<List<CaptureWindow>> findCaptureWindows({
    List<int> pids = const [],
  }) async =>
      const <CaptureWindow>[];

  Future<String> _pactl(String what) async {
    final r = await Process.run('pactl', [what]);
    return (r.stdout as String).trim();
  }

  Future<String> _defaultMonitor() async {
    final sink = await _pactl('get-default-sink');
    return '$sink.monitor';
  }

  List<String> _codecArgs(String path) {
    switch (p.extension(path).toLowerCase()) {
      case '.m4a':
      case '.mp4':
        return ['-c:a', 'aac', '-b:a', '96k'];
      case '.mp3':
        return ['-c:a', 'libmp3lame', '-b:a', '96k'];
      case '.wav':
        return ['-c:a', 'pcm_s16le'];
      default:
        return ['-c:a', 'libopus', '-b:a', '48k'];
    }
  }

  Future<void> _startSegment() async {
    final useMic = _mic;
    final useSys = _system != SystemAudioMode.off;
    final seg = p.join(
        _workDir, 'seg${_segments.length.toString().padLeft(3, '0')}'
            '${p.extension(_finalPath)}');
    final args = <String>['-hide_banner', '-loglevel', 'error', '-nostdin', '-y'];
    var inputs = 0;
    if (useMic) {
      args.addAll(['-f', 'pulse', '-i', await _pactl('get-default-source')]);
      inputs++;
    }
    if (useSys) {
      args.addAll(['-f', 'pulse', '-i', await _defaultMonitor()]);
      inputs++;
    }
    if (inputs == 0) {
      args.addAll([
        '-f',
        'lavfi',
        '-i',
        'anullsrc=r=16000:cl=mono',
      ]);
      inputs = 1;
    }
    final mix = inputs == 2
        ? '[0:a][1:a]amix=inputs=2:duration=longest:normalize=0,'
            'aresample=16000,aformat=channel_layouts=mono[m]'
        : '[0:a]aresample=16000,aformat=channel_layouts=mono[m]';
    args.addAll([
      '-filter_complex',
      '$mix;[m]asplit=2[f][l]',
      '-map', '[f]', ..._codecArgs(seg), seg,
      '-map', '[l]', '-f', 's16le', '-ac', '1', '-ar', '8000', 'pipe:1',
    ]);
    final proc = await Process.start('ffmpeg', args);
    proc.stderr.transform(utf8.decoder).listen((l) {
      if (l.trim().isNotEmpty) debugPrint('ffmpeg: $l');
    });
    _levelSub = proc.stdout.listen(_onPcm);
    _proc = proc;
    _segments.add(seg);
  }

  void _onPcm(List<int> chunk) {
    final bytes = Uint8List.fromList(chunk);
    final n = bytes.length ~/ 2;
    if (n == 0) return;
    final data = ByteData.sublistView(bytes);
    var sum = 0.0;
    for (var i = 0; i < n; i++) {
      final s = data.getInt16(i * 2, Endian.little) / 32768.0;
      sum += s * s;
    }
    final rms = math.sqrt(sum / n);
    final db = rms <= 0 ? -120.0 : 20 * math.log(rms) / math.ln10;
    const floorDb = -55.0;
    const ceilDb = -12.0;
    _level.add(((db - floorDb) / (ceilDb - floorDb)).clamp(0.0, 1.0));
  }

  Future<void> _endSegment() async {
    final proc = _proc;
    if (proc == null) return;
    _proc = null;
    proc.kill(ProcessSignal.sigint);
    await proc.exitCode.timeout(
      const Duration(seconds: 8),
      onTimeout: () {
        proc.kill(ProcessSignal.sigkill);
        return -1;
      },
    );
    await _levelSub?.cancel();
    _levelSub = null;
    _level.add(0);
  }

  @override
  Future<void> start({
    required String path,
    required bool micEnabled,
    required SystemAudioMode systemMode,
    int? processLoopbackPid,
    int? videoHwnd,
  }) async {
    if (videoHwnd != null) {
      throw UnsupportedError('Video capture is not supported on Linux.');
    }
    _finalPath = path;
    _mic = micEnabled;
    _system = systemMode == SystemAudioMode.processOnly
        ? SystemAudioMode.allSystem
        : systemMode;
    _workDir = (await Directory.systemTemp.createTemp('speakr-rec-')).path;
    _segments.clear();
    _paused = false;
    _active = true;
    await _startSegment();
  }

  Future<void> _restartSegment() async {
    if (!_active || _paused) return;
    await _endSegment();
    await _startSegment();
  }

  @override
  Future<void> pause() async {
    if (!_active || _paused) return;
    _paused = true;
    await _endSegment();
  }

  @override
  Future<void> resume() async {
    if (!_active || !_paused) return;
    _paused = false;
    await _startSegment();
  }

  @override
  Future<void> setMicEnabled(bool enabled) async {
    if (_mic == enabled) return;
    _mic = enabled;
    await _restartSegment();
  }

  @override
  Future<void> setSystemMode(
    SystemAudioMode mode, {
    int? processLoopbackPid,
  }) async {
    final next =
        mode == SystemAudioMode.processOnly ? SystemAudioMode.allSystem : mode;
    if (_system == next) return;
    _system = next;
    await _restartSegment();
  }

  @override
  Future<void> setVideoTarget(int? hwnd) async {}

  @override
  Future<String?> stop() async {
    if (!_active) return null;
    _active = false;
    await _endSegment();
    final usable = <String>[
      for (final s in _segments)
        if (File(s).existsSync() && File(s).lengthSync() > 0) s,
    ];
    String? result;
    try {
      if (usable.isEmpty) return null;
      await File(_finalPath).parent.create(recursive: true);
      if (usable.length == 1) {
        await File(usable.single).copy(_finalPath);
      } else {
        final list = File(p.join(_workDir, 'list.txt'));
        await list.writeAsString(
            usable.map((s) => "file '${s.replaceAll("'", "'\\''")}'").join('\n'));
        final r = await Process.run('ffmpeg', [
          '-hide_banner', '-loglevel', 'error', '-y',
          '-f', 'concat', '-safe', '0', '-i', list.path,
          '-c', 'copy', _finalPath,
        ]);
        if (r.exitCode != 0) {
          debugPrint('ffmpeg concat failed: ${r.stderr}');
          return null;
        }
      }
      result = _finalPath;
    } finally {
      try {
        await Directory(_workDir).delete(recursive: true);
      } catch (_) {}
    }
    return result;
  }

  @override
  Future<void> dispose() async {
    if (_active) {
      _active = false;
      await _endSegment();
    }
    try {
      await Directory(_workDir).delete(recursive: true);
    } catch (_) {}
    await _level.close();
  }
}
