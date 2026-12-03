/// Local SQLite cache: projects, active jobs, history — so the app renders
/// instantly and preserves job state across restarts (Phase 14/15).
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

class LocalDb {
  static final LocalDb instance = LocalDb._();
  LocalDb._();

  Database? _db;

  Future<Database> get db async {
    _db ??= await _open();
    return _db!;
  }

  Future<Database> _open() async {
    final dir = await getDatabasesPath();
    return openDatabase(
      p.join(dir, 'kiksma.db'),
      version: 1,
      onConfigure: (d) => d.execute('PRAGMA journal_mode=WAL'),
      onCreate: (d, v) async {
        await d.execute('''
          CREATE TABLE projects_cache(
            id INTEGER PRIMARY KEY,
            payload TEXT NOT NULL,
            updated_at TEXT
          )''');
        await d.execute('''
          CREATE TABLE jobs_cache(
            id INTEGER PRIMARY KEY,
            project_id INTEGER,
            type TEXT,
            status TEXT,
            stage TEXT,
            progress REAL,
            payload TEXT NOT NULL,
            updated_at TEXT
          )''');
        await d.execute('''
          CREATE TABLE history_cache(
            id INTEGER PRIMARY KEY,
            event TEXT, payload TEXT, created_at TEXT
          )''');
        await d.execute('''
          CREATE TABLE pending_uploads(
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            project_id INTEGER, path TEXT, total_bytes INTEGER,
            sent_bytes INTEGER DEFAULT 0, status TEXT DEFAULT 'pending',
            created_at TEXT
          )''');
      },
    );
  }

  // ---- projects ----
  Future<void> saveProjects(List<Map<String, dynamic>> projects) async {
    final d = await db;
    final batch = d.batch();
    await d.delete('projects_cache');
    for (final pj in projects) {
      batch.insert('projects_cache', {
        'id': pj['id'],
        'payload': pj['payload'],
        'updated_at': pj['updated_at'],
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    }
    await batch.commit();
  }

  Future<List<String>> loadProjects() async {
    final d = await db;
    final rows = await d.query('projects_cache', orderBy: 'updated_at DESC');
    return rows.map((r) => r['payload'] as String).toList();
  }

  // ---- jobs ----
  Future<void> upsertJob(Map<String, dynamic> j) async {
    final d = await db;
    await d.insert('jobs_cache', {
      'id': j['id'],
      'project_id': j['project_id'],
      'type': j['type'],
      'status': j['status'],
      'stage': j['stage'],
      'progress': j['progress'],
      'payload': j['payload'],
      'updated_at': DateTime.now().toIso8601String(),
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<List<String>> loadJobs({int? projectId}) async {
    final d = await db;
    final rows = await d.query('jobs_cache',
        where: projectId != null ? 'project_id = ?' : null,
        whereArgs: projectId != null ? [projectId] : null,
        orderBy: 'id DESC', limit: 100);
    return rows.map((r) => r['payload'] as String).toList();
  }

  // ---- pending uploads (recover after app restart) ----
  Future<int> addPendingUpload(int projectId, String path, int totalBytes) async {
    final d = await db;
    return d.insert('pending_uploads', {
      'project_id': projectId,
      'path': path,
      'total_bytes': totalBytes,
      'created_at': DateTime.now().toIso8601String(),
    });
  }

  Future<void> markUpload(int id, String status, {int? sentBytes}) async {
    final d = await db;
    await d.update('pending_uploads', {
      'status': status,
      if (sentBytes != null) 'sent_bytes': sentBytes,
    }, where: 'id = ?', whereArgs: [id]);
  }

  Future<List<Map<String, dynamic>>> pendingUploads() async {
    final d = await db;
    return d.query('pending_uploads', where: "status IN ('pending','failed')");
  }

  // ---- history ----
  Future<void> saveHistory(List<String> payloads) async {
    final d = await db;
    await d.delete('history_cache');
    final batch = d.batch();
    for (final pj in payloads) {
      batch.insert('history_cache', {
        'event': 'item',
        'payload': pj,
        'created_at': DateTime.now().toIso8601String(),
      });
    }
    await batch.commit();
  }

  Future<List<String>> loadHistory() async {
    final d = await db;
    final rows = await d.query('history_cache', limit: 100);
    return rows.map((r) => r['payload'] as String).toList();
  }
}
