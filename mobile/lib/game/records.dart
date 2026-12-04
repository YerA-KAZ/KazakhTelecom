import 'package:sqflite/sqflite.dart';

class GameRecords {
  final Database db;
  final String ownerKey;
  Future<void>? _ready;
  GameRecords(this.db, this.ownerKey);
  Future<void> ensure() =>
      _ready ??= db.execute('''CREATE TABLE IF NOT EXISTS game_runs (
    id INTEGER PRIMARY KEY AUTOINCREMENT, owner_key TEXT NOT NULL,
    duration_ms INTEGER NOT NULL CHECK(duration_ms >= 0),
    finished_at TEXT NOT NULL)''');
  Future<void> save(Duration elapsed) async {
    await ensure();
    await db.insert('game_runs', {
      'owner_key': ownerKey,
      'duration_ms': elapsed.inMilliseconds,
      'finished_at': DateTime.now().toUtc().toIso8601String(),
    });
  }

  Future<Duration?> best() async {
    await ensure();
    final rows = await db.rawQuery(
      'SELECT MIN(duration_ms) AS best FROM game_runs WHERE owner_key = ?',
      [ownerKey],
    );
    final value = rows.single['best'] as int?;
    return value == null ? null : Duration(milliseconds: value);
  }
}
