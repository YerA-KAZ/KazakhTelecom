import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:telecom_hunter/data.dart';
import 'package:telecom_hunter/remote_store.dart';

void main() {
  test(
    'Dart client talks to actual Node API; SQLite cache survives disconnection',
    () async {
      sqfliteFfiInit();
      final process = await Process.start(
        'node',
        ['../server/server.mjs'],
        environment: {'HOST': '127.0.0.1', 'PORT': '0', 'DB_PATH': ':memory:'},
      );
      final errors = process.stderr.transform(utf8.decoder).listen((_) {});
      addTearDown(() async {
        process.kill();
        await process.exitCode;
        await errors.cancel();
      });
      final line = await process.stdout
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .firstWhere((line) => line.startsWith('Telecom server: '))
          .timeout(const Duration(seconds: 20));
      final url = line.substring('Telecom server: '.length);
      final local = await Store.open(
        inMemoryDatabasePath,
        factory: databaseFactoryFfiNoIsolate,
      );
      addTearDown(local.db.close);
      final remote = await RemoteStore.connect(local, url);
      final user = await remote.register(
        'Тест хантер',
        'dart@example.com',
        'password123',
      );
      final secondLocal = await Store.open(
        inMemoryDatabasePath,
        factory: databaseFactoryFfiNoIsolate,
      );
      addTearDown(secondLocal.db.close);
      final other = await RemoteStore.connect(secondLocal, url);
      final second = await other.register(
        'Хантер екі',
        'second@example.com',
        'password123',
      );
      final input = <String, dynamic>{
        'name': 'Сайт клиенті',
        'phone': '+7 700 000 00 01',
        'city': 'Алматы',
        'address': 'Абай 1',
        'service': 'home',
      };
      await remote.create(input);
      final lead = (await other.list(0, second.id)).single;
      await remote.claim(lead.id, user.id);
      await expectLater(
        other.claim(lead.id, second.id),
        throwsA(isA<AppFailure>()),
      );
      expect(await other.list(0, second.id), isEmpty);
      await remote.edit(lead, user.id, {
        ...input,
        'city': 'Астана',
      }, 'Хабарластым');
      var mine = (await remote.list(1, user.id)).single;
      expect(mine.text('city'), 'Астана');
      await remote.transition(mine, user.id, 'done');
      mine = (await remote.list(2, user.id)).single;
      await remote.transition(mine, user.id, 'active');
      expect((await remote.list(1, user.id)).single.id, lead.id);
      process.kill();
      await process.exitCode;
      expect((await remote.list(1, user.id)).single.id, lead.id);
      expect(remote.offline, isTrue);
      await expectLater(
        remote.transition(mine, user.id, 'done'),
        throwsA(isA<NetworkFailure>()),
      );
      await remote.logout();
      await expectLater(remote.list(1, user.id), throwsA(isA<AppFailure>()));
    },
    timeout: const Timeout(Duration(seconds: 60)),
  );

  test('API address validation rejects credentials and unexpected paths', () {
    expect(RemoteStore.parseAddress('http://10.0.2.2:8080').host, '10.0.2.2');
    expect(
      () => RemoteStore.parseAddress('file:///secret'),
      throwsA(isA<AppFailure>()),
    );
    expect(
      () => RemoteStore.parseAddress('http://user:pass@localhost:8080'),
      throwsA(isA<AppFailure>()),
    );
    expect(
      () => RemoteStore.parseAddress('http://localhost:8080/api'),
      throwsA(isA<AppFailure>()),
    );
  });
}
