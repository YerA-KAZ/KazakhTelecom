import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import 'engine.dart';
import 'records.dart';
import 'music.dart';

const _blue = Color(0xFF0755F0);

class HunterGameTab extends StatefulWidget {
  final bool active;
  final GameRecords records;
  final GameMusic? music;
  const HunterGameTab({
    super.key,
    required this.active,
    required this.records,
    this.music,
  });
  @override
  State<HunterGameTab> createState() => _HunterGameTabState();
}

class _HunterGameTabState extends State<HunterGameTab>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  final game = DeliveryGame();
  final focus = FocusNode(debugLabel: 'Hunter delivery game');
  final Map<int, Move> touches = {};
  final Set<Move> keyboard = {};
  late final Ticker ticker;
  late final GameMusic music;
  Duration? lastTick, best;
  bool saving = false;
  String? saveError;
  int run = 0;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    ticker = createTicker(tick);
    music = widget.music ?? GameMusic();
    music.addListener(audioChanged);
    loadBest();
  }

  void audioChanged() {
    if (mounted) setState(() {});
  }

  Future<void> loadBest() async {
    try {
      final value = await widget.records.best();
      if (mounted) setState(() => best = value);
    } catch (_) {
      if (mounted) setState(() => saveError = 'Рекордты оқу мүмкін болмады.');
    }
  }

  @override
  void didUpdateWidget(HunterGameTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.active && oldWidget.active) pause();
    if (widget.active && !oldWidget.active) focus.requestFocus();
    if (widget.active != oldWidget.active) lastTick = null;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) pause();
    lastTick = null;
  }

  void pause() {
    music.setRunning(false);
    ticker.stop();
    game.pause();
    keyboard.clear();
    touches.clear();
    game.directions.clear();
    lastTick = null;
    if (mounted) setState(() {});
  }

  void begin() {
    setState(() {
      run++;
      game.startRun();
      lastTick = null;
      saveError = null;
      keyboard.clear();
      touches.clear();
    });
    if (!ticker.isActive && widget.active) ticker.start();
    music.setRunning(widget.active && game.running);
    focus.requestFocus();
  }

  void resume() {
    setState(() {
      game.resume();
      lastTick = null;
    });
    if (!ticker.isActive && widget.active) ticker.start();
    music.setRunning(widget.active && game.running);
    focus.requestFocus();
  }

  void deliver() {
    if (!widget.active) return;
    setState(() {
      game.deliver();
    });
    focus.requestFocus();
  }

  void tick(Duration elapsed) {
    final previous = lastTick;
    lastTick = elapsed;
    if (!mounted || !widget.active || !game.running || previous == null) return;
    game.directions
      ..clear()
      ..addAll(keyboard)
      ..addAll(touches.values);
    final before = game.phase;
    game.advance(
      (elapsed - previous).inMicroseconds / Duration.microsecondsPerSecond,
    );
    if (!game.running) {
      ticker.stop();
      music.setRunning(false);
    }
    setState(() {});
    if (before != GamePhase.won && game.phase == GamePhase.won) {
      saveWin(run, game.elapsed);
    }
  }

  Future<void> saveWin(int currentRun, Duration duration) async {
    setState(() => saving = true);
    try {
      await widget.records.save(duration);
      final value = await widget.records.best();
      if (mounted) {
        setState(() {
          best = value;
        });
      }
    } catch (_) {
      if (mounted && currentRun == run) {
        setState(() => saveError = 'Нәтижені SQLite-қа сақтау мүмкін болмады.');
      }
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  KeyEventResult keyEvent(FocusNode node, KeyEvent event) {
    if (!widget.active) return KeyEventResult.ignored;
    final direction = <LogicalKeyboardKey, Move>{
      LogicalKeyboardKey.arrowUp: Move.up,
      LogicalKeyboardKey.keyW: Move.up,
      LogicalKeyboardKey.arrowDown: Move.down,
      LogicalKeyboardKey.keyS: Move.down,
      LogicalKeyboardKey.arrowLeft: Move.left,
      LogicalKeyboardKey.keyA: Move.left,
      LogicalKeyboardKey.arrowRight: Move.right,
      LogicalKeyboardKey.keyD: Move.right,
    }[event.logicalKey];
    if (direction != null) {
      if (event is KeyUpEvent) {
        keyboard.remove(direction);
      } else if (game.running) {
        keyboard.add(direction);
      }
      return KeyEventResult.handled;
    }
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    if (event.logicalKey == LogicalKeyboardKey.keyE) {
      deliver();
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.space) {
      if (game.phase == GamePhase.paused) {
        resume();
      } else {
        pause();
      }
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.enter ||
        event.logicalKey == LogicalKeyboardKey.keyR) {
      if (game.phase == GamePhase.ready ||
          game.phase == GamePhase.lost ||
          game.phase == GamePhase.won) {
        begin();
      }
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    ticker.dispose();
    music.removeListener(audioChanged);
    music.dispose();
    focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final returning = game.phase == GamePhase.returning;
    final title = returning ? 'Листовка берілді!' : 'Клиентке листовка жеткіз';
    final subtitle = returning
        ? 'Енді Қазақтелекомға аман орал.'
        : 'Үйге жетіп, E батырмасын бас.';
    return Focus(
      focusNode: focus,
      autofocus: widget.active,
      onKeyEvent: keyEvent,
      onFocusChange: (hasFocus) {
        if (!hasFocus && game.running) pause();
      },
      child: SafeArea(
        top: false,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final compact = constraints.maxHeight < 560;
            return Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 650),
                child: Column(
                  children: [
                    Padding(
                      padding: EdgeInsets.fromLTRB(16, compact ? 6 : 12, 12, 4),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  title,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: compact ? 16 : 19,
                                    fontWeight: FontWeight.w800,
                                    color: returning
                                        ? const Color(0xFF16815B)
                                        : const Color(0xFF172B4D),
                                  ),
                                ),
                                Text(
                                  subtitle,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: Colors.blueGrey,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Text(
                            clockTime(game.elapsed),
                            key: const Key('game-clock'),
                            style: const TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.w800,
                              fontFeatures: [ui.FontFeature.tabularFigures()],
                            ),
                          ),
                          IconButton(
                            key: const Key('game-music-toggle'),
                            tooltip: music.failed
                                ? 'Әуенді қайта қосу'
                                : music.enabled
                                ? 'Фондық әуенді өшіру'
                                : 'Фондық әуенді қосу',
                            onPressed: () {
                              music.toggle();
                              focus.requestFocus();
                            },
                            icon: Icon(
                              music.enabled && !music.failed
                                  ? Icons.volume_up_rounded
                                  : Icons.volume_off_rounded,
                              color: music.failed ? Colors.deepOrange : _blue,
                            ),
                          ),
                          IconButton(
                            tooltip: game.phase == GamePhase.paused
                                ? 'Жалғастыру'
                                : 'Пауза',
                            onPressed: game.running
                                ? pause
                                : game.phase == GamePhase.paused
                                ? resume
                                : null,
                            icon: Icon(
                              game.phase == GamePhase.paused
                                  ? Icons.play_arrow_rounded
                                  : Icons.pause_rounded,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        child: Center(
                          child: AspectRatio(
                            aspectRatio:
                                DeliveryGame.width / DeliveryGame.height,
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(20),
                              child: Stack(
                                fit: StackFit.expand,
                                children: [
                                  Semantics(
                                    label: 'Жоғарыда клиент үйі, төменде Қазақтелеком. Арасында төрт қозғалатын кедергі.',
                                    child: CustomPaint(
                                      painter: GamePainter(game),
                                    ),
                                  ),
                                  if (!game.running) overlay(),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    Padding(
                      padding: EdgeInsets.fromLTRB(16, compact ? 4 : 8, 16, 2),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Text(
                              best == null
                                  ? 'Рекорд: —'
                                  : 'Рекорд: ${clockTime(best!)}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.blueGrey,
                                fontSize: 12,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          const Flexible(
                            child: Text(
                              'WASD / ↑↓←→ · E · Space',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.right,
                              style: TextStyle(
                                color: Colors.blueGrey,
                                fontSize: 11,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          controlPad(44),
                          SizedBox(
                            width: compact ? 134 : 148,
                            child: FilledButton(
                              key: const Key('deliver-button'),
                              onPressed:
                                  game.phase == GamePhase.outbound &&
                                      game.nearHome
                                  ? deliver
                                  : null,
                              style: FilledButton.styleFrom(
                                backgroundColor: _blue,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 15,
                                ),
                              ),
                              child: const Text(
                                'E · Листовка беру',
                                textAlign: TextAlign.center,
                                style: TextStyle(fontSize: 13),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget controlPad(double size) => SizedBox(
    width: size * 3 + 8,
    height: size * 2 + 4,
    child: Column(
      children: [
        directionButton(Move.up, Icons.keyboard_arrow_up, 'Жоғары', size),
        const SizedBox(height: 4),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            directionButton(
              Move.left,
              Icons.keyboard_arrow_left,
              'Солға',
              size,
            ),
            directionButton(
              Move.down,
              Icons.keyboard_arrow_down,
              'Төмен',
              size,
            ),
            directionButton(
              Move.right,
              Icons.keyboard_arrow_right,
              'Оңға',
              size,
            ),
          ],
        ),
      ],
    ),
  );
  Widget directionButton(Move move, IconData icon, String label, double size) {
    final pressed = touches.containsValue(move) || keyboard.contains(move);
    return Semantics(
      label: label,
      button: true,
      child: Listener(
        onPointerDown: (event) {
          if (!game.running) return;
          focus.requestFocus();
          setState(() => touches[event.pointer] = move);
        },
        onPointerUp: (event) => setState(() => touches.remove(event.pointer)),
        onPointerCancel: (event) =>
            setState(() => touches.remove(event.pointer)),
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            color: pressed ? _blue : Colors.white,
            border: Border.all(color: const Color(0xFFD4DFEF)),
            borderRadius: BorderRadius.circular(11),
          ),
          child: Icon(icon, color: pressed ? Colors.white : _blue, size: 28),
        ),
      ),
    );
  }

  Widget overlay() {
    final won = game.phase == GamePhase.won,
        lost = game.phase == GamePhase.lost;
    final paused = game.phase == GamePhase.paused;
    return ColoredBox(
      color: const Color(0xC7EDF3FD),
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(15),
          child: Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(18),
              boxShadow: const [
                BoxShadow(color: Color(0x14203E6D), blurRadius: 20),
              ],
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    won
                        ? Icons.emoji_events_rounded
                        : lost
                        ? Icons.sentiment_dissatisfied_rounded
                        : paused
                        ? Icons.pause_circle_outline
                        : Icons.local_post_office_outlined,
                    color: won
                        ? const Color(0xFFE9A421)
                        : lost
                        ? const Color(0xFFE75A59)
                        : _blue,
                    size: 38,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    won
                        ? 'Миссия орындалды!'
                        : lost
                        ? 'Кедергіге соғылдың!'
                        : paused
                        ? 'Ойын кідіртілді'
                        : 'Листовка жеткізу',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 21,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    won
                        ? 'Листовка берілді, Қазақтелекомға оралдың.'
                        : lost
                        ? 'Жолда абай бол. Қайтадан көр!'
                        : paused
                        ? 'Дайын болғанда жалғастыр.'
                        : 'Қазақтелекомнан үйге бар. Кедергілерге соғылма. Үй жанында E басып, кері орал.',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: Colors.blueGrey,
                      height: 1.45,
                      fontSize: 13,
                    ),
                  ),
                  if (won) ...[
                    const SizedBox(height: 12),
                    Text(
                      clockTime(game.elapsed),
                      key: const Key('win-time'),
                      style: const TextStyle(
                        color: _blue,
                        fontWeight: FontWeight.w900,
                        fontSize: 36,
                      ),
                    ),
                    const Text(
                      'минут : секунд',
                      style: TextStyle(color: Colors.blueGrey, fontSize: 12),
                    ),
                    if (saving)
                      const Text(
                        'Нәтиже сақталуда…',
                        style: TextStyle(fontSize: 12),
                      ),
                  ],
                  if (saveError != null)
                    Text(
                      saveError!,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Colors.deepOrange,
                        fontSize: 12,
                      ),
                    ),
                  const SizedBox(height: 16),
                  FilledButton(
                    key: const Key('start-game'),
                    onPressed: paused ? resume : begin,
                    child: Text(
                      paused
                          ? 'Жалғастыру'
                          : won || lost
                          ? 'Қайта ойнау'
                          : 'Ойынды бастау',
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class GamePainter extends CustomPainter {
  final DeliveryGame game;
  GamePainter(this.game);
  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(
      size.width / DeliveryGame.width,
      size.height / DeliveryGame.height,
    );
    final fill = Paint();
    canvas.drawRect(
      const Rect.fromLTWH(0, 0, 360, 520),
      fill..color = const Color(0xFFEAF2FC),
    );
    canvas.drawRect(
      const Rect.fromLTWH(0, 0, 360, 94),
      fill..color = const Color(0xFFE0F3E8),
    );
    canvas.drawRect(
      const Rect.fromLTWH(0, 432, 360, 88),
      fill..color = const Color(0xFFDCE9FF),
    );
    // Pavement and crossing markings visually separate the four moving lanes.
    for (final y in [115.0, 197.0, 279.0, 361.0]) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(0, y, 360, 46),
          const Radius.circular(4),
        ),
        fill..color = const Color(0xFFD7E2F0),
      );
      for (double x = 12; x < 360; x += 36) {
        canvas.drawRect(
          Rect.fromLTWH(x, y + 21, 18, 3),
          fill..color = Colors.white.withValues(alpha: 0.75),
        );
      }
    }
    for (final point in [
      const Offset(40, 44),
      const Offset(320, 48),
      const Offset(38, 475),
      const Offset(320, 480),
    ]) {
      canvas.drawCircle(
        point + const Offset(0, 8),
        17,
        fill..color = const Color(0xFFC5DBD3),
      );
      canvas.drawCircle(point, 17, fill..color = const Color(0xFF84BC9C));
      canvas.drawCircle(
        point + const Offset(-5, -4),
        9,
        fill..color = const Color(0xFF9DD0AE),
      );
    }
    // Client home, at the top.
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(146, 33, 68, 43),
        const Radius.circular(5),
      ),
      fill..color = const Color(0xFFFFF9EB),
    );
    canvas.drawPath(
      Path()
        ..moveTo(137, 34)
        ..lineTo(180, 9)
        ..lineTo(223, 34)
        ..close(),
      fill..color = const Color(0xFFF2AD66),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(173, 49, 15, 27),
        const Radius.circular(2),
      ),
      fill..color = const Color(0xFF7AA4CC),
    );
    canvas.drawRect(
      const Rect.fromLTWH(153, 45, 12, 12),
      fill..color = const Color(0xFFBFE3F7),
    );
    canvas.drawRect(
      const Rect.fromLTWH(195, 45, 12, 12),
      fill..color = const Color(0xFFBFE3F7),
    );
    label(
      canvas,
      'КЛИЕНТТІҢ ҮЙІ',
      const Offset(180, 91),
      10,
      const Color(0xFF527464),
    );
    // Office at the bottom.
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(133, 453, 94, 49),
        const Radius.circular(6),
      ),
      fill..color = _blue,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(130, 446, 100, 15),
        const Radius.circular(3),
      ),
      fill..color = const Color(0xFF0645C3),
    );
    for (double x = 144; x < 220; x += 19) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(x, 469, 11, 15),
          const Radius.circular(2),
        ),
        fill..color = const Color(0xFFBBD9FF),
      );
    }
    label(
      canvas,
      'ҚАЗАҚТЕЛЕКОМ',
      const Offset(180, 515),
      10,
      const Color(0xFF244D85),
    );
    for (final barrier in game.barriers) {
      final r = barrier.rect;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          r.shift(const Offset(0, 3)),
          const Radius.circular(7),
        ),
        fill..color = const Color(0x22243D59),
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(r, const Radius.circular(7)),
        fill..color = const Color(0xFFEE6C65),
      );
      canvas.save();
      canvas.clipRRect(
        RRect.fromRectAndRadius(r.deflate(3), const Radius.circular(5)),
      );
      for (double x = r.left - 20; x < r.right + 20; x += 25) {
        canvas.drawPath(
          Path()
            ..moveTo(x, r.top + 3)
            ..lineTo(x + 10, r.top + 3)
            ..lineTo(x + 27, r.bottom - 3)
            ..lineTo(x + 17, r.bottom - 3)
            ..close(),
          fill..color = const Color(0xFFFFD9B0),
        );
      }
      canvas.restore();
    }
    // A round head with a blue cap and face.
    final p = game.player;
    canvas.drawCircle(
      p + const Offset(0, 3),
      13,
      fill..color = const Color(0x25213D66),
    );
    canvas.drawCircle(
      p,
      DeliveryGame.radius,
      fill..color = const Color(0xFFFFD0A2),
    );
    canvas.drawArc(
      Rect.fromCircle(center: p, radius: 12),
      3.14,
      3.14,
      true,
      fill..color = _blue,
    );
    canvas.drawCircle(
      p + const Offset(-4, 2),
      1.5,
      fill..color = const Color(0xFF223453),
    );
    canvas.drawCircle(
      p + const Offset(4, 2),
      1.5,
      fill..color = const Color(0xFF223453),
    );
    canvas.drawArc(
      Rect.fromCenter(center: p + const Offset(0, 5), width: 7, height: 4),
      0,
      3.14,
      false,
      Paint()
        ..color = const Color(0xFFAD7056)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2,
    );
    if (game.phase == GamePhase.outbound && game.nearHome) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(
            center: p - const Offset(0, 28),
            width: 78,
            height: 23,
          ),
          const Radius.circular(7),
        ),
        fill..color = Colors.white,
      );
      label(canvas, 'E · Листовка', p - const Offset(0, 21), 11, _blue);
    }
    canvas.restore();
  }

  void label(
    Canvas canvas,
    String text,
    Offset bottomCenter,
    double fontSize,
    Color color,
  ) {
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          fontSize: fontSize,
          color: color,
          fontWeight: FontWeight.w800,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    painter.paint(
      canvas,
      bottomCenter - Offset(painter.width / 2, painter.height),
    );
  }

  @override
  bool shouldRepaint(GamePainter oldDelegate) => true;
}
