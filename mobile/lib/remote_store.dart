import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:sqflite/sqflite.dart';

import 'data.dart';

class NetworkFailure extends AppFailure {
  NetworkFailure()
    : super(
        'Серверге қосыла алмадық. Серверді іске қосып, адресін тексеріңіз.',
      );
}

/// The server owns assignments. SQLite is a per-server, per-account read cache.
class RemoteStore extends Store {
  Uri base;
  String? _token;
  int? _userId;
  String? _pendingCreateKey;
  String? _pendingCreatePayload;
  bool _offline = false;
  @override
  bool get offline => _offline;
  RemoteStore(super.db, this.base);

  static Future<RemoteStore> connect(Store local, String address) async {
    await local.db.execute(
      '''CREATE TABLE IF NOT EXISTS api_cache (
      cache_key TEXT PRIMARY KEY, payload TEXT NOT NULL, saved_at TEXT NOT NULL)''',
    );
    return RemoteStore(local.db, parseAddress(address));
  }

  static Uri parseAddress(String address) {
    final uri = Uri.tryParse(address.trim());
    if (uri == null ||
        !['http', 'https'].contains(uri.scheme) ||
        uri.host.isEmpty ||
        uri.hasQuery ||
        uri.hasFragment ||
        uri.userInfo.isNotEmpty ||
        (uri.path.isNotEmpty && uri.path != '/')) {
      throw AppFailure('Сервер адресін енгізіңіз: http://10.0.2.2:8080');
    }
    return uri.replace(path: '', query: null, fragment: null);
  }

  void changeAddress(String value) {
    final next = parseAddress(value);
    if (next != base) {
      _token = null;
      _userId = null;
      _offline = false;
      base = next;
    }
  }

  Future<Map<String, dynamic>> _call(
    String method,
    String path, {
    Map<String, dynamic>? body,
    Map<String, String>? query,
  }) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 4);
    try {
      final uri = base.replace(path: path, queryParameters: query);
      final request = await client
          .openUrl(method, uri)
          .timeout(const Duration(seconds: 5));
      request.headers.contentType = ContentType.json;
      if (_token != null) {
        request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $_token');
      }
      if (body != null) request.write(jsonEncode(body));
      final response = await request.close().timeout(
        const Duration(seconds: 8),
      );
      final text = await utf8.decoder
          .bind(response)
          .join()
          .timeout(const Duration(seconds: 8));
      final data = jsonDecode(text) as Map<String, dynamic>;
      _offline = false;
      if (response.statusCode < 200 || response.statusCode >= 300) {
        if (response.statusCode == 401) {
          _token = null;
          _userId = null;
        }
        throw AppFailure(
          data['error']?.toString() ?? 'Сервер сұранысты қабылдамады.',
        );
      }
      return data;
    } on SocketException {
      _offline = true;
      throw NetworkFailure();
    } on TimeoutException {
      _offline = true;
      throw NetworkFailure();
    } on HttpException {
      _offline = true;
      throw NetworkFailure();
    } on FormatException {
      throw AppFailure(
        'Бұл адрес Telecom API емес. Сервер адресін тексеріңіз.',
      );
    } finally {
      client.close(force: true);
    }
  }

  Future<Hunter> _auth(String endpoint, Map<String, dynamic> body) async {
    final response = await _call('POST', '/api/auth/$endpoint', body: body);
    final user = Hunter(Map<String, Object?>.from(response['user'] as Map));
    _token = response['token'] as String;
    _userId = user.id;
    return user;
  }

  @override
  Future<Hunter> register(String name, String email, String password) =>
      _auth('register', {'name': name, 'email': email, 'password': password});
  @override
  Future<Hunter> login(String email, String password) =>
      _auth('login', {'email': email, 'password': password});
  @override
  Future<void> logout() async {
    try {
      if (_token != null) await _call('POST', '/api/auth/logout');
    } on AppFailure {
      /* A disconnected logout still removes local credentials. */
    } finally {
      _token = null;
      _userId = null;
      _offline = false;
    }
  }

  void _checkUser(int hunterId) {
    if (_token == null || _userId != hunterId) {
      throw AppFailure('Аккаунтқа қайта кіріңіз.');
    }
  }

  @override
  Future<List<Lead>> list(
    int tab,
    int hunterId, {
    String? service,
    String search = '',
  }) async {
    _checkUser(hunterId);
    final query = {
      'scope': ['new', 'active', 'done'][tab],
      'service': ?service,
      if (search.trim().isNotEmpty) 'search': search.trim(),
    };
    final key = jsonEncode([
      base.toString(),
      hunterId,
      tab,
      service,
      search.trim(),
    ]);
    try {
      final response = await _call('GET', '/api/leads', query: query);
      final rows = response['leads'] as List;
      await db.insert('api_cache', {
        'cache_key': key,
        'payload': jsonEncode(rows),
        'saved_at': DateTime.now().toUtc().toIso8601String(),
      }, conflictAlgorithm: ConflictAlgorithm.replace);
      return rows
          .map((r) => Lead(Map<String, Object?>.from(r as Map)))
          .toList();
    } on NetworkFailure {
      final cache = await db.query(
        'api_cache',
        where: 'cache_key = ?',
        whereArgs: [key],
      );
      if (cache.isEmpty) rethrow;
      final rows = jsonDecode(cache.single['payload'] as String) as List;
      return rows
          .map((r) => Lead(Map<String, Object?>.from(r as Map)))
          .toList();
    }
  }

  Future<void> _invalidate() => db
      .delete('api_cache', where: 'cache_key LIKE ?', whereArgs: ['%'])
      .then((_) {});
  @override
  Future<void> create(Map<String, dynamic> input) async {
    final payload = jsonEncode(input);
    if (_pendingCreateKey == null || _pendingCreatePayload != payload) {
      _pendingCreateKey =
          'mobile-${DateTime.now().microsecondsSinceEpoch}-${_userId ?? 0}';
      _pendingCreatePayload = payload;
    }
    await _call(
      'POST',
      '/api/leads',
      body: {...input, 'consent': true, 'requestKey': _pendingCreateKey},
    );
    await _invalidate();
    _pendingCreateKey = null;
    _pendingCreatePayload = null;
  }

  @override
  Future<int> importJson(String source) async {
    dynamic rows;
    try {
      rows = jsonDecode(source);
    } catch (_) {
      throw AppFailure('JSON форматы қате.');
    }
    if (rows is! List) throw AppFailure('JSON массиві қажет.');
    final response = await _call(
      'POST',
      '/api/leads/import',
      body: {'leads': rows},
    );
    await _invalidate();
    return response['count'] as int;
  }

  String _path(String id) => '/api/leads/${Uri.encodeComponent(id)}';
  @override
  Future<void> claim(String id, int hunterId) async {
    _checkUser(hunterId);
    await _call('POST', '${_path(id)}/claim');
    await _invalidate();
  }

  @override
  Future<void> edit(
    Lead lead,
    int hunterId,
    Map<String, dynamic> input,
    String notes,
  ) async {
    _checkUser(hunterId);
    await _call('PATCH', _path(lead.id), body: {...input, 'notes': notes});
    await _invalidate();
  }

  @override
  Future<void> transition(Lead lead, int hunterId, String target) async {
    _checkUser(hunterId);
    await _call(
      'POST',
      '${_path(lead.id)}/transition',
      body: {'target': target},
    );
    await _invalidate();
  }

  @override
  Future<void> delete(Lead lead, int hunterId) async {
    _checkUser(hunterId);
    await _call('DELETE', _path(lead.id));
    await _invalidate();
  }
}
