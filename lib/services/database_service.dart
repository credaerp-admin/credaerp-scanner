// lib/services/database_service.dart
// SQLite offline database for product cache and pending scan queue

import 'dart:async';
import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart';
import '../models/product.dart';
import '../models/pending_scan.dart';

class DatabaseService {
  static final DatabaseService _instance = DatabaseService._internal();
  factory DatabaseService() => _instance;
  DatabaseService._internal();

  static Database? _db;

  static const int _dbVersion = 2;
  static const String _dbName = 'pos_scanner.db';

  Future<Database> get db async {
    _db ??= await _initDb();
    return _db!;
  }

  Future<Database> _initDb() async {
    final dbPath = await getDatabasesPath();
    final path = join(dbPath, _dbName);

    return openDatabase(
      path,
      version: _dbVersion,
      onCreate: _onCreate,
      onUpgrade: _onUpgrade,
    );
  }

  Future<void> _onCreate(Database db, int version) async {
    // Cached product catalog from desktop
    await db.execute('''
      CREATE TABLE cached_products (
        barcode     TEXT PRIMARY KEY,
        name        TEXT NOT NULL,
        mrp         REAL NOT NULL DEFAULT 0.0,
        tax_percent REAL NOT NULL DEFAULT 0.0,
        unit_code   TEXT DEFAULT '',
        category    TEXT DEFAULT '',
        available_net_qty INTEGER NOT NULL DEFAULT 0,
        synced_at   TEXT NOT NULL
      )
    ''');

    // Offline scan queue — scans made when disconnected
    await db.execute('''
      CREATE TABLE pending_scans (
        id        INTEGER PRIMARY KEY AUTOINCREMENT,
        barcode   TEXT NOT NULL,
        qty       INTEGER NOT NULL DEFAULT 1,
        timestamp TEXT NOT NULL,
        synced    INTEGER NOT NULL DEFAULT 0
      )
    ''');

    await db.execute(
        'CREATE INDEX idx_pending_scans_synced ON pending_scans(synced)');
  }

  Future<void> _onUpgrade(Database db, int oldVersion, int newVersion) async {
    if (oldVersion < 2) {
      await db.execute('ALTER TABLE cached_products ADD COLUMN available_net_qty INTEGER NOT NULL DEFAULT 0');
    }
  }

  // ── Product Catalog ─────────────────────────────────────────────────────

  /// Returns a product from the local cache, or null if not found.
  Future<Product?> getProductByBarcode(String barcode) async {
    final d = await db;
    final rows = await d.query(
      'cached_products',
      where: 'barcode = ?',
      whereArgs: [barcode],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return Product.fromDb(rows.first);
  }

  /// Replaces the entire product catalog cache (bulk replace on sync).
  Future<void> cacheProducts(List<Product> products) async {
    final d = await db;
    final batch = d.batch();
    batch.delete('cached_products');
    for (final p in products) {
      batch.insert('cached_products', p.toDbMap(),
          conflictAlgorithm: ConflictAlgorithm.replace);
    }
    await batch.commit(noResult: true);
  }

  /// Returns all cached products (for catalog browsing screen).
  Future<List<Product>> getAllCachedProducts() async {
    final d = await db;
    final rows = await d.query('cached_products', orderBy: 'name ASC');
    return rows.map(Product.fromDb).toList();
  }

  /// Search cached products by name or barcode.
  Future<List<Product>> searchProducts(String query) async {
    final d = await db;
    final like = '%${query.toLowerCase()}%';
    final rows = await d.query(
      'cached_products',
      where: 'lower(name) LIKE ? OR barcode LIKE ?',
      whereArgs: [like, like],
      orderBy: 'name ASC',
      limit: 50,
    );
    return rows.map(Product.fromDb).toList();
  }

  /// Returns how many products are cached.
  Future<int> getCachedProductCount() async {
    final d = await db;
    final result =
        await d.rawQuery('SELECT COUNT(*) as cnt FROM cached_products');
    return (result.first['cnt'] as int?) ?? 0;
  }

  // ── Pending Scan Queue ───────────────────────────────────────────────────

  /// Enqueues a scan for later sync when connected.
  Future<int> queueScan(String barcode, int qty) async {
    final d = await db;
    return d.insert('pending_scans', {
      'barcode': barcode,
      'qty': qty,
      'timestamp': DateTime.now().toIso8601String(),
      'synced': 0,
    });
  }

  /// Returns all unsynced pending scans, oldest first.
  Future<List<PendingScan>> getPendingScans() async {
    final d = await db;
    final rows = await d.query(
      'pending_scans',
      where: 'synced = 0',
      orderBy: 'id ASC',
    );
    return rows.map(PendingScan.fromDb).toList();
  }

  /// Marks a scan as synced by its id.
  Future<void> markScanSynced(int id) async {
    final d = await db;
    await d.update(
      'pending_scans',
      {'synced': 1},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  /// Returns count of unsynced pending scans.
  Future<int> getPendingScanCount() async {
    final d = await db;
    final result = await d.rawQuery(
        'SELECT COUNT(*) as cnt FROM pending_scans WHERE synced = 0');
    return (result.first['cnt'] as int?) ?? 0;
  }

  /// Bulk-inserts raw product maps received from the server CATALOG_SYNC message.
  /// Each map must have: barcode (String), name, mrp, taxPercent, unitCode, category.
  Future<void> bulkInsertProducts(List<Map<String, Object?>> products) async {
    final d = await db;
    final batch = d.batch();
    // CATALOG_SYNC is a complete snapshot from the desktop POS. Delete the
    // old snapshot first so archived/deleted desktop items cannot remain in
    // the mobile catalog.
    batch.delete('cached_products');
    final now = DateTime.now().toIso8601String();
    for (final p in products) {
      batch.insert(
        'cached_products',
        {
          'barcode':     p['barcode'] as String,
          'name':        p['name'] as String? ?? '',
          'mrp':         (p['mrp'] as num?)?.toDouble() ?? 0.0,
          'tax_percent': (p['taxPercent'] as num?)?.toDouble() ?? 0.0,
          'unit_code':   p['unitCode'] as String? ?? '',
          'category':    p['category'] as String? ?? '',
          'available_net_qty': int.tryParse(
                  (p['availableNetQty'] ?? p['currentStock'] ?? 0).toString()) ??
              0,
          'synced_at':   now,
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
    await batch.commit(noResult: true);
  }

  Future<void> close() async {
    final d = _db;
    if (d != null) {
      await d.close();
      _db = null;
    }
  }
}
