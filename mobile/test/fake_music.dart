import 'package:telecom_hunter/game/music.dart';

class FakeMusicOutput implements MusicOutput {
  final calls = <String>[];
  @override
  Future<void> prepare() async {
    calls.add('prepare');
  }

  @override
  Future<void> play() async {
    calls.add('play');
  }

  @override
  Future<void> pause() async {
    calls.add('pause');
  }

  @override
  Future<void> dispose() async {
    calls.add('dispose');
  }
}
