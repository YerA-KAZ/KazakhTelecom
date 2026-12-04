import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:telecom_hunter/data.dart';
import 'package:telecom_hunter/main.dart';
import 'package:telecom_hunter/game/engine.dart';
import 'package:telecom_hunter/game/game_tab.dart';
import 'package:telecom_hunter/game/records.dart';
import 'package:telecom_hunter/game/music.dart';

import 'fake_music.dart';

void advance(DeliveryGame game, double seconds) {
  for (var i = 0; i < (seconds * 120).round(); i++) {
    game.advance(1 / 120);
  }
}

void main() {
  test(
    'Cannot deliver remotely or win before delivering; full round trip wins',
    () {
      final game = DeliveryGame()..startRun();
      game.barriers.clear();
      expect(game.deliver(), isFalse);
      advance(game, 1);
      expect(game.phase, GamePhase.outbound);
      game.directions.add(Move.up);
      advance(game, 2.9);
      game.directions.clear();
      expect(game.nearHome, isTrue);
      expect(game.phase, GamePhase.outbound);
      expect(game.deliver(), isTrue);
      expect(game.deliver(), isFalse);
      game.directions.add(Move.down);
      advance(game, 3);
      expect(game.phase, GamePhase.won);
      expect(game.elapsed.inSeconds, greaterThanOrEqualTo(6));
      final finalTime = game.elapsed;
      advance(game, 20);
      expect(game.elapsed, finalTime);
    },
  );
  test('Collision loses and moving barriers can hit a stationary player', () {
    final game = DeliveryGame()..startRun();
    game.player = const Offset(170, 220);
    game.barriers = [MovingBarrier(40, 207, 70, 120)];
    advance(game, 1);
    expect(game.phase, GamePhase.lost);
    final atDeath = game.elapsed;
    advance(game, 1);
    expect(game.elapsed, atDeath);
  });
  test('Thin obstacles cannot be crossed in one slow frame', () {
    final game = DeliveryGame()..startRun();
    game.player = const Offset(180, 240);
    game.barriers = [MovingBarrier(140, 207, 80, 0, height: 2)];
    game.directions.add(Move.up);
    game.advance(0.25);
    expect(game.phase, GamePhase.lost);
  });
  test('Pause freezes motion/time and resumes the correct mission stage', () {
    final game = DeliveryGame()..startRun();
    game.barriers.clear();
    game.player = const Offset(180, 70);
    game.deliver();
    game.pause();
    advance(game, 5);
    expect(game.elapsed, Duration.zero);
    expect(game.phase, GamePhase.paused);
    game.resume();
    expect(game.phase, GamePhase.returning);
    game.startRun();
    expect(game.player, DeliveryGame.start);
    expect(game.phase, GamePhase.outbound);
    expect(game.seconds, 0);
    expect(game.barriers.length, 4);
  });
  test('Diagonal motion is normalized, arena bounds hold, barriers bounce', () {
    final straight = DeliveryGame()
      ..startRun()
      ..barriers.clear();
    final diagonal = DeliveryGame()
      ..startRun()
      ..barriers.clear();
    straight.directions.add(Move.up);
    diagonal.directions.addAll([Move.up, Move.right]);
    advance(straight, 0.5);
    advance(diagonal, 0.5);
    expect(
      (straight.player - DeliveryGame.start).distance,
      closeTo((diagonal.player - DeliveryGame.start).distance, 0.001),
    );
    advance(diagonal, 10);
    expect(
      diagonal.player.dx,
      lessThanOrEqualTo(DeliveryGame.width - DeliveryGame.radius),
    );
    expect(diagonal.player.dy, greaterThanOrEqualTo(DeliveryGame.radius));
    final barrier = MovingBarrier(18, 200, 100, -90)..advance(0.1);
    expect(barrier.x, greaterThanOrEqualTo(18));
    expect(barrier.velocity, greaterThan(0));
    expect(clockTime(const Duration(minutes: 2, seconds: 9)), '02:09');
  });

  group('SQLite and mobile screen', () {
    late Store store;
    setUpAll(sqfliteFfiInit);
    setUp(() async {
      store = await Store.open(
        inMemoryDatabasePath,
        factory: databaseFactoryFfiNoIsolate,
      );
    });
    tearDown(() => store.db.close());
    test(
      'Personal best is persistent and isolated by server and account',
      () async {
        final first = GameRecords(store.db, 'server-a|1');
        final second = GameRecords(store.db, 'server-a|2');
        final anotherServer = GameRecords(store.db, 'server-b|1');
        expect(await first.best(), isNull);
        await first.save(const Duration(seconds: 35));
        await first.save(const Duration(seconds: 22));
        expect(
          await GameRecords(store.db, 'server-a|1').best(),
          const Duration(seconds: 22),
        );
        expect(await second.best(), isNull);
        expect(await anotherServer.best(), isNull);
      },
    );
    testWidgets('Fourth tab, keyboard E, victory time, replay and tab pause', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final user = Hunter({
        'id': 1,
        'name': 'Хантер',
        'email': 'hunter@example.com',
      });
      final capture = GlobalKey();
      final output = FakeMusicOutput();
      final music = GameMusic(output: output);
      await tester.pumpWidget(
        MaterialApp(
          home: RepaintBoundary(
            key: capture,
            child: Dashboard(store: store, user: user, gameMusic: music),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Ойын'));
      await tester.pumpAndSettle();
      expect(find.text('Листовка жеткізу'), findsOneWidget);
      await tester.tap(find.byKey(const Key('start-game')));
      await tester.pump();
      await music.settled;
      expect(output.calls, ['prepare', 'play']);
      await tester.tap(find.byKey(const Key('game-music-toggle')));
      await tester.pump();
      await music.settled;
      expect(output.calls.last, 'pause');
      await tester.tap(find.byKey(const Key('game-music-toggle')));
      await tester.pump();
      await music.settled;
      expect(output.calls.last, 'play');
      final painted = find.byWidgetPredicate(
        (w) => w is CustomPaint && w.painter is GamePainter,
      );
      final game =
          (tester.widget<CustomPaint>(painted).painter as GamePainter).game;
      expect(game.phase, GamePhase.outbound);
      game.barriers.clear();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowUp);
      await tester.pump(const Duration(milliseconds: 100));
      await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowUp);
      expect(game.player.dy, lessThan(DeliveryGame.start.dy));
      final beforeTouch = game.player.dx;
      final touch = await tester.startGesture(
        tester.getCenter(find.bySemanticsLabel('Оңға')),
      );
      await tester.pump(const Duration(milliseconds: 100));
      await touch.up();
      expect(game.player.dx, greaterThan(beforeTouch));
      game.player = const Offset(180, 70);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyE);
      await tester.pump(const Duration(milliseconds: 20));
      expect(find.text('Листовка берілді!'), findsOneWidget);
      final path = Platform.environment['GAME_SCREENSHOT'];
      if (path != null) {
        await tester.runAsync(() async {
          final boundary =
              capture.currentContext!.findRenderObject()
                  as RenderRepaintBoundary;
          final image = await boundary.toImage(pixelRatio: 2);
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          await File(path).writeAsBytes(bytes!.buffer.asUint8List());
          image.dispose();
        });
      }
      game.player = const Offset(180, 480);
      await tester.pump(const Duration(milliseconds: 20));
      await tester.pumpAndSettle();
      expect(find.text('Миссия орындалды!'), findsOneWidget);
      await music.settled;
      expect(output.calls.last, 'pause');
      expect(find.byKey(const Key('win-time')), findsOneWidget);
      final rows = await store.db.query('game_runs');
      expect(rows.length, 1);
      await tester.tap(find.text('Қайта ойнау'));
      await tester.pump();
      expect(game.elapsed, Duration.zero);
      game.barriers.clear();
      game.player = const Offset(180, 70);
      await tester.pump(const Duration(milliseconds: 20));
      await tester.tap(find.byKey(const Key('deliver-button')));
      await tester.pump(const Duration(milliseconds: 20));
      expect(game.phase, GamePhase.returning);
      await tester.tap(find.text('Жаңа'));
      await tester.pumpAndSettle();
      expect(game.phase, GamePhase.paused);
      await music.settled;
      expect(output.calls.last, 'pause');
      final time = game.elapsed;
      await tester.pump(const Duration(seconds: 2));
      expect(game.elapsed, time);
      await tester.tap(find.text('Ойын'));
      await tester.pumpAndSettle();
      expect(find.text('Ойын кідіртілді'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await music.settled;
      expect(output.calls.last, 'dispose');
    });
    testWidgets('Controls fit a small phone', (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          home: Dashboard(
            store: store,
            gameMusic: GameMusic(output: FakeMusicOutput()),
            user: Hunter({
              'id': 1,
              'name': 'Хантер',
              'email': 'test@example.com',
            }),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Ойын'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('start-game')), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  });
}
