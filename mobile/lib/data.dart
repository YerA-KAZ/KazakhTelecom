import 'dart:convert';
import 'dart:math';

import 'package:cryptography/cryptography.dart';
import 'package:sqflite/sqflite.dart';

const services = <String, String>{
  'home': 'Үй интернеті',
  'tv': 'Теледидар және кино',
  'bundle': 'Интернет + ТВ + мобильді байланыс',
  'phone': 'Телефон және құрылғылар',
  'business': 'Бизнеске арналған байланыс',
  'digital': 'Цифрлық сервистер',
};

class AppFailure implements Exception {
  final String message;
  AppFailure(this.message);
  @override
  String toString() => message;
}

class Hunter {
  final int id;
  final String name;
  final String email;
  Hunter(Map<String, Object?> row)
    : id = row['id'] as int,
      name = row['name'] as String,
      email = row['email'] as String;
}

class Lead {
  final Map<String, Object?> values;
  Lead(this.values);
  String text(String key) => values[key]?.toString() ?? '';
  String get id => text('id');
  String get status => text('status');
  int? get owner => values['assigned_to'] as int?;
}

class Store {
  final Database db;
  Store(this.db);
  bool get offline => false;
  Future<void> logout() async {}
  static Future<Store> open(String path, {DatabaseFactory? factory}) async {
    final db = await (factory ?? databaseFactory).openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: 1,
        onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
        onCreate: (db, version) async {
          await db.execute('''CREATE TABLE hunters (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            name TEXT NOT NULL, email TEXT NOT NULL UNIQUE,
            salt TEXT NOT NULL, password_hash TEXT NOT NULL)''');
          await db.execute('''CREATE TABLE leads (
            id TEXT PRIMARY KEY, name TEXT NOT NULL, phone TEXT NOT NULL,
            city TEXT NOT NULL, address TEXT NOT NULL, service TEXT NOT NULL,
            time TEXT NOT NULL DEFAULT '', language TEXT NOT NULL DEFAULT 'Қазақша',
            comment TEXT NOT NULL DEFAULT '', notes TEXT NOT NULL DEFAULT '',
            status TEXT NOT NULL DEFAULT 'new' CHECK(status IN ('new','active','done')),
            assigned_to INTEGER REFERENCES hunters(id),
            created_at TEXT NOT NULL, completed_at TEXT,
            CHECK ((status = 'new' AND assigned_to IS NULL) OR
              (status IN ('active','done') AND assigned_to IS NOT NULL)))''');
          await db.execute(
            'CREATE INDEX lead_queue ON leads(status, assigned_to, service)',
          );
        },
      ),
    );
    return Store(db);
  }

  Future<String> _hash(String password, List<int> salt) async {
    final key = await Pbkdf2(
      macAlgorithm: Hmac.sha256(),
      iterations: 210000,
      bits: 256,
    ).deriveKey(secretKey: SecretKey(utf8.encode(password)), nonce: salt);
    return base64Encode(await key.extractBytes());
  }

  Future<Hunter> register(String name, String email, String password) async {
    name = name.trim();
    email = email.trim().toLowerCase();
    if (name.length < 2 ||
        !RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(email) ||
        password.length < 8) {
      throw AppFailure(
        'Аты-жөнді, дұрыс email және кемінде 8 таңбалы құпиясөз енгізіңіз.',
      );
    }
    final salt = List<int>.generate(16, (_) => Random.secure().nextInt(256));
    final hash = await _hash(password, salt);
    try {
      final id = await db.insert('hunters', {
        'name': name,
        'email': email,
        'salt': base64Encode(salt),
        'password_hash': hash,
      });
      return Hunter({'id': id, 'name': name, 'email': email});
    } on DatabaseException catch (e) {
      if (e.isUniqueConstraintError()) {
        throw AppFailure('Бұл email тіркелген.');
      }
      rethrow;
    }
  }

  Future<Hunter> login(String email, String password) async {
    final rows = await db.query(
      'hunters',
      where: 'email = ?',
      whereArgs: [email.trim().toLowerCase()],
    );
    if (rows.isEmpty) throw AppFailure('Email немесе құпиясөз қате.');
    final row = rows.first;
    final actual = await _hash(password, base64Decode(row['salt'] as String));
    final expected = row['password_hash'] as String;
    var difference = actual.length ^ expected.length;
    for (var i = 0; i < min(actual.length, expected.length); i++) {
      difference |= actual.codeUnitAt(i) ^ expected.codeUnitAt(i);
    }
    if (difference != 0) throw AppFailure('Email немесе құпиясөз қате.');
    return Hunter(row);
  }

  Future<List<Lead>> list(
    int tab,
    int hunterId, {
    String? service,
    String search = '',
  }) async {
    final conditions = <String>[
      tab == 0 ? "status = 'new'" : 'status = ? AND assigned_to = ?',
    ];
    final args = <Object?>[
      if (tab != 0) ...[tab == 1 ? 'active' : 'done', hunterId],
    ];
    if (service != null) {
      conditions.add('service = ?');
      args.add(service);
    }
    if (search.trim().isNotEmpty) {
      conditions.add(
        "(name LIKE ? ESCAPE '\\' OR phone LIKE ? ESCAPE '\\' OR city LIKE ? ESCAPE '\\')",
      );
      final query =
          '%${search.trim().replaceAll('\\', '\\\\').replaceAll('%', '\\%').replaceAll('_', '\\_')}%';
      args.addAll([query, query, query]);
    }
    return (await db.query(
      'leads',
      where: conditions.join(' AND '),
      whereArgs: args,
      orderBy: 'created_at DESC, id DESC',
    )).map(Lead.new).toList();
  }

  Map<String, Object?> validate(Map<String, dynamic> input) {
    String field(String key, {int max = 250, bool required = true}) {
      final value = input[key];
      if (value != null && value is! String) {
        throw AppFailure('$key мәтін болуы керек.');
      }
      final text = (value as String? ?? '').trim();
      if ((required && text.isEmpty) || text.length > max) {
        throw AppFailure('$key өрісі бос немесе тым ұзын.');
      }
      return text;
    }

    final service = field('service');
    if (!services.containsKey(service)) {
      throw AppFailure('Қызмет түрі белгісіз.');
    }
    final phone = field('phone', max: 30);
    if (!RegExp(r'^[78]7\d{9}$')
        .hasMatch(phone.replaceAll(RegExp(r'\D'), ''))) {
      throw AppFailure('Телефон форматы: +7 7XX XXX XX XX');
    }
    return {
      'name': field('name', max: 100),
      'phone': phone,
      'city': field('city', max: 100),
      'address': field('address'),
      'service': service,
      'time': field('time', required: false, max: 100),
      'language': field('language', required: false, max: 50),
      'comment': field('comment', required: false, max: 1000),
    };
  }

  Future<void> create(Map<String, dynamic> input) async {
    final values = validate(input);
    await db.insert('leads', {
      ...values,
      'id':
          'local-${DateTime.now().microsecondsSinceEpoch}-${Random.secure().nextInt(1 << 30)}',
      'created_at': DateTime.now().toUtc().toIso8601String(),
    });
  }

  Future<int> importJson(String source) async {
    dynamic parsed;
    try {
      parsed = jsonDecode(source);
    } catch (_) {
      throw AppFailure('JSON форматы қате.');
    }
    if (parsed is! List || parsed.length > 500) {
      throw AppFailure(
        '500-ден аспайтын өтінімнен тұратын JSON массивін енгізіңіз.',
      );
    }
    // Validate the entire batch before writing; ownership/status cannot be imported.
    final prepared = <Map<String, Object?>>[];
    for (final raw in parsed) {
      if (raw is! Map<String, dynamic>) {
        throw AppFailure('Әр өтінім объект болуы керек.');
      }
      final values = validate(raw);
      final id = raw['id'];
      if (id is! String || id.trim().isEmpty || id.length > 150) {
        throw AppFailure('Әр өтінімде тұрақты id болуы керек.');
      }
      prepared.add({
        ...values,
        'id': id,
        'created_at': DateTime.now().toUtc().toIso8601String(),
      });
    }
    return db.transaction((txn) async {
      var count = 0;
      for (final row in prepared) {
        final exists = await txn.query(
          'leads',
          columns: ['id'],
          where: 'id = ?',
          whereArgs: [row['id']],
        );
        if (exists.isNotEmpty) continue;
        await txn.insert('leads', row);
        count++;
      }
      return count;
    });
  }

  Future<void> claim(String id, int hunterId) async {
    final changed = await db.update(
      'leads',
      {'status': 'active', 'assigned_to': hunterId},
      where: "id = ? AND status = 'new' AND assigned_to IS NULL",
      whereArgs: [id],
    );
    if (changed != 1) {
      throw AppFailure('Бұл өтінімді басқа хантер алып қойған.');
    }
  }

  Future<void> edit(
    Lead lead,
    int hunterId,
    Map<String, dynamic> input,
    String notes,
  ) async {
    final values = validate(input);
    if (notes.length > 2000) {
      throw AppFailure('Ескерту 2000 таңбадан аспауы керек.');
    }
    final changed = await db.update(
      'leads',
      {...values, 'notes': notes.trim()},
      where: "id = ? AND assigned_to = ? AND status = 'active'",
      whereArgs: [lead.id, hunterId],
    );
    if (changed != 1) {
      throw AppFailure('Тек өзіңіздегі белсенді клиентті өңдей аласыз.');
    }
  }

  Future<void> transition(Lead lead, int hunterId, String target) async {
    if (!['new', 'done', 'active'].contains(target)) {
      throw AppFailure('Күй белгісіз.');
    }
    final from = target == 'active' ? 'done' : 'active';
    final changed = await db.update(
      'leads',
      {
        'status': target,
        'assigned_to': target == 'new' ? null : hunterId,
        'completed_at': target == 'done'
            ? DateTime.now().toUtc().toIso8601String()
            : null,
      },
      where: 'id = ? AND assigned_to = ? AND status = ?',
      whereArgs: [lead.id, hunterId, from],
    );
    if (changed != 1) {
      throw AppFailure('Өтінім күйі өзгерген. Тізімді жаңартыңыз.');
    }
  }

  Future<void> delete(Lead lead, int hunterId) async {
    final changed = await db.delete(
      'leads',
      where: "id = ? AND assigned_to = ? AND status = 'done'",
      whereArgs: [lead.id, hunterId],
    );
    if (changed != 1) {
      throw AppFailure('Тек өзіңіз аяқтаған өтінімді жоя аласыз.');
    }
  }
}
