import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:telecom_hunter/game/music.dart';

import 'fake_music.dart';

class DelayedOutput extends FakeMusicOutput {
  final ready = Completer<void>();
  @override
  Future<void> prepare() async {
    calls.add('prepare');
    await ready.future;
  }
}

class FailingOutput extends FakeMusicOutput {
  @override
  Future<void> prepare() async {
    throw StateError('No audio device');
  }
}

void main() {
  test(
    'Loop output prepares once, mute and pause serialize, resume reuses audio',
    () async {
      final output = FakeMusicOutput();
      final music = GameMusic(output: output);
      music.setRunning(true);
      await music.settled;
      music.setRunning(true);
      await music.settled;
      expect(output.calls, ['prepare', 'play']);
      music.toggle();
      await music.settled;
      expect(output.calls.last, 'pause');
      music.toggle();
      await music.settled;
      expect(output.calls.last, 'play');
      music.setRunning(false);
      await music.settled;
      expect(output.calls.last, 'pause');
      music.setRunning(true);
      await music.settled;
      expect(output.calls.where((c) => c == 'prepare').length, 1);
      music.dispose();
      await music.settled;
      expect(output.calls.last, 'dispose');
    },
  );
  test(
    'A paused game never starts music when a slow asset finishes loading',
    () async {
      final output = DelayedOutput();
      final music = GameMusic(output: output);
      music.setRunning(true);
      await Future<void>.delayed(Duration.zero);
      music.setRunning(false);
      output.ready.complete();
      await music.settled;
      expect(output.calls, ['prepare']);
      music.dispose();
      await music.settled;
    },
  );
  test(
    'Audio device failures are contained and do not fail the game',
    () async {
      final music = GameMusic(output: FailingOutput());
      music.setRunning(true);
      await music.settled;
      expect(music.failed, isTrue);
      music.dispose();
      await music.settled;
    },
  );
}
