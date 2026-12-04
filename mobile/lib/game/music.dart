import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';

abstract class MusicOutput {
  Future<void> prepare();
  Future<void> play();
  Future<void> pause();
  Future<void> dispose();
}

class PlayerMusicOutput implements MusicOutput {
  AudioPlayer? _player;
  @override
  Future<void> prepare() async {
    final player = _player ??= AudioPlayer();
    await player.setReleaseMode(ReleaseMode.loop);
    await player.setVolume(0.24);
    await player.setSource(AssetSource('audio/hunter_theme.wav'));
  }

  @override
  Future<void> play() async {
    await _player?.resume();
  }

  @override
  Future<void> pause() async {
    await _player?.pause();
  }

  @override
  Future<void> dispose() async {
    await _player?.dispose();
  }
}

/// Serializes native calls so a delayed load cannot restart music after pause.
class GameMusic extends ChangeNotifier {
  final MusicOutput output;
  bool enabled = true;
  bool failed = false;
  bool _running = false, _prepared = false, _playing = false, _closed = false;
  Future<void> _queue = Future.value();
  GameMusic({MusicOutput? output}) : output = output ?? PlayerMusicOutput();
  Future<void> get settled => _queue;
  void setRunning(bool running) {
    if (_closed) return;
    _running = running;
    _schedule();
  }

  void toggle() {
    if (_closed) return;
    if (failed) {
      failed = false;
      enabled = true;
    } else {
      enabled = !enabled;
    }
    notifyListeners();
    _schedule();
  }

  void _schedule() {
    _queue = _queue.then((_) => _reconcile());
  }

  Future<void> _reconcile() async {
    try {
      if (!_closed && _running && enabled && !failed) {
        if (!_prepared) {
          await output.prepare();
          _prepared = true;
        }
        if (!_closed && _running && enabled && !failed && !_playing) {
          await output.play();
          _playing = true;
        }
      } else if (_playing) {
        await output.pause();
        _playing = false;
      }
    } catch (_) {
      failed = true;
      _playing = false;
      try {
        await output.pause();
      } catch (_) {
        /* Native output may be unavailable. */
      }
      if (!_closed) notifyListeners();
    }
  }

  @override
  void dispose() {
    if (_closed) return;
    _closed = true;
    _running = false;
    _queue = _queue.then((_) => output.dispose()).catchError((Object _) {});
    super.dispose();
  }
}
