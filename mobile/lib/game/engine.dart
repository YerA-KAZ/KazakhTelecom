import 'dart:math' as math;
import 'dart:ui';

enum GamePhase { ready, outbound, returning, paused, lost, won }

enum Move { up, down, left, right }

class MovingBarrier {
  double x;
  final double y, width, height;
  double velocity;
  MovingBarrier(this.x, this.y, this.width, this.velocity, {this.height = 25});
  Rect get rect => Rect.fromLTWH(x, y, width, height);
  void advance(double dt) {
    x += velocity * dt;
    const minimum = 18.0;
    final maximum = DeliveryGame.width - width - minimum;
    if (x > maximum) {
      x = 2 * maximum - x;
      velocity = -velocity.abs();
    }
    if (x < minimum) {
      x = 2 * minimum - x;
      velocity = velocity.abs();
    }
  }
}

/// Fixed logical coordinates keep speed and difficulty equal on every screen.
class DeliveryGame {
  static const width = 360.0, height = 520.0, radius = 11.0, speed = 140.0;
  static const start = Offset(180, 480);
  static const home = Rect.fromLTWH(125, 8, 110, 76);
  static const office = Rect.fromLTWH(120, 439, 120, 80);
  Offset player = start;
  GamePhase phase = GamePhase.ready;
  GamePhase _beforePause = GamePhase.outbound;
  final Set<Move> directions = {};
  double seconds = 0;
  List<MovingBarrier> barriers = [];
  DeliveryGame() {
    _resetBarriers();
  }
  bool get running =>
      phase == GamePhase.outbound || phase == GamePhase.returning;
  bool get nearHome => home.inflate(8).contains(player);
  Duration get elapsed => Duration(milliseconds: (seconds * 1000).round());

  void _resetBarriers() {
    barriers = [
      MovingBarrier(30, 125, 94, 77),
      MovingBarrier(215, 207, 108, -93),
      MovingBarrier(80, 289, 86, 109),
      MovingBarrier(205, 371, 100, -72),
    ];
  }

  void startRun() {
    player = start;
    seconds = 0;
    directions.clear();
    phase = GamePhase.outbound;
    _resetBarriers();
  }

  void pause() {
    if (!running) return;
    _beforePause = phase;
    phase = GamePhase.paused;
    directions.clear();
  }

  void resume() {
    if (phase == GamePhase.paused) phase = _beforePause;
  }

  bool deliver() {
    if (phase != GamePhase.outbound || !nearHome) return false;
    phase = GamePhase.returning;
    return true;
  }

  static bool overlaps(Offset center, Rect rect) {
    final nearest = Offset(
      center.dx.clamp(rect.left, rect.right),
      center.dy.clamp(rect.top, rect.bottom),
    );
    return (center - nearest).distanceSquared <= radius * radius;
  }

  void advance(double dt) {
    if (!running || !dt.isFinite || dt <= 0) return;
    // Substeps prevent tunnelling through moving barriers during a slow frame.
    var remaining = dt.clamp(0.0, 0.25);
    final realTimeRatio = dt / remaining;
    while (remaining > 0.000001 && running) {
      final step = math.min(remaining, 1 / 120);
      seconds += step * realTimeRatio;
      remaining -= step;
      var x =
          (directions.contains(Move.right) ? 1.0 : 0.0) -
          (directions.contains(Move.left) ? 1.0 : 0.0);
      var y =
          (directions.contains(Move.down) ? 1.0 : 0.0) -
          (directions.contains(Move.up) ? 1.0 : 0.0);
      final magnitude = math.sqrt(x * x + y * y);
      if (magnitude > 0) {
        x /= magnitude;
        y /= magnitude;
      }
      player = Offset(
        (player.dx + x * speed * step).clamp(radius, width - radius),
        (player.dy + y * speed * step).clamp(radius, height - radius),
      );
      for (final barrier in barriers) {
        barrier.advance(step);
      }
      if (barriers.any((barrier) => overlaps(player, barrier.rect))) {
        phase = GamePhase.lost;
        directions.clear();
        break;
      }
      if (phase == GamePhase.returning && office.contains(player)) {
        phase = GamePhase.won;
        directions.clear();
      }
    }
  }
}

String clockTime(Duration duration) {
  final minutes = duration.inMinutes.toString().padLeft(2, '0');
  final seconds = (duration.inSeconds % 60).toString().padLeft(2, '0');
  return '$minutes:$seconds';
}
