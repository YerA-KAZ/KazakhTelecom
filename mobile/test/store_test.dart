import 'dart:convert';
import 'package:flutter/material.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:telecom_hunter/data.dart';
import 'package:telecom_hunter/main.dart';

void main() {
  late Store store;
  late Hunter first, second;
  final input = <String, dynamic>{
    'name': 'Тест клиент',
    'phone': '+7 701 123 45 67',
    'city': 'Алматы',
    'address': 'Абай 10',
    'service': 'home',
    'time': '09:00 – 12:00',
    'language': 'Қазақша',
    'comment': 'Тест',
  };
  setUpAll(sqfliteFfiInit);
  setUp(() async {
    store = await Store.open(
      inMemoryDatabasePath,
      factory: databaseFactoryFfiNoIsolate,
    );
    first = await store.register(
      'Бірінші хантер',
      'one@example.com',
      'password123',
    );
    second = await store.register(
      'Екінші хантер',
      'two@example.com',
      'password456',
    );
  });
  tearDown(() => store.db.close());

  test(
    'Registration, normalized login, hashed password and invalid credentials',
    () async {
      expect(
        (await store.login(' ONE@example.com ', 'password123')).id,
        first.id,
      );
      await expectLater(
        store.login(first.email, 'wrong'),
        throwsA(isA<AppFailure>()),
      );
      await expectLater(
        store.register('Тест', first.email, 'password123'),
        throwsA(isA<AppFailure>()),
      );
      final row = (await store.db.query('hunters')).first;
      expect(row['password_hash'], isNot('password123'));
      expect(row['salt'], isNotEmpty);
    },
  );

  test(
    'CRUD, ownership, atomic claim, complete, reopen, release and delete',
    () async {
      await store.create(input);
      final lead = (await store.list(0, first.id)).single;
      expect((await store.list(0, second.id)).single.id, lead.id);
      await store.claim(lead.id, first.id);
      await expectLater(
        store.claim(lead.id, second.id),
        throwsA(isA<AppFailure>()),
      );
      expect(await store.list(0, second.id), isEmpty);
      expect(await store.list(1, second.id), isEmpty);
      await expectLater(
        store.edit(lead, second.id, input, ''),
        throwsA(isA<AppFailure>()),
      );
      await store.edit(lead, first.id, {
        ...input,
        'city': 'Астана',
      }, 'Хабарластым');
      var mine = (await store.list(1, first.id)).single;
      expect(mine.text('city'), 'Астана');
      expect(mine.text('notes'), 'Хабарластым');
      await expectLater(
        store.delete(mine, first.id),
        throwsA(isA<AppFailure>()),
      );
      await store.transition(mine, first.id, 'done');
      expect(await store.list(1, first.id), isEmpty);
      mine = (await store.list(2, first.id)).single;
      expect(mine.text('completed_at'), isNotEmpty);
      await expectLater(
        store.delete(mine, second.id),
        throwsA(isA<AppFailure>()),
      );
      await store.transition(mine, first.id, 'active');
      await store.transition(mine, first.id, 'new');
      await store.claim(mine.id, second.id);
      await store.transition(mine, second.id, 'done');
      await store.delete(mine, second.id);
      expect(await store.db.query('leads'), isEmpty);
    },
  );

  test(
    'Filters, literal search and import batch validation/deduplication',
    () async {
      final json = jsonEncode([
        {...input, 'id': 'web-1', 'status': 'done', 'assigned_to': first.id},
      ]);
      expect(await store.importJson(json), 1);
      final lead = (await store.list(0, first.id)).single;
      expect(lead.owner, isNull);
      expect(await store.importJson(json), 0);
      expect(await store.list(0, first.id, service: 'tv'), isEmpty);
      expect((await store.list(0, first.id, search: 'Алматы')).length, 1);
      expect(await store.list(0, first.id, search: '%'), isEmpty);
      await expectLater(
        store.importJson(
          jsonEncode([
            {...input, 'id': 'web-2'},
            {...input, 'id': 'web-3', 'phone': '123'},
          ]),
        ),
        throwsA(isA<AppFailure>()),
      );
      expect((await store.list(0, first.id)).length, 1);
    },
  );

  testWidgets('Login and registration screens render on mobile width', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(HunterApp(store: store));
    expect(find.text('Жұмысқа қош келдіңіз'), findsOneWidget);
    await tester.tap(find.text('Жаңа аккаунт ашу'));
    await tester.pumpAndSettle();
    expect(find.text('Аты-жөніңіз'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
