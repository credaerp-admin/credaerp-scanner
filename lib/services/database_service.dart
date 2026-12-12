// lib/services/database_service.dart
// SQLite database for the cached product catalog.

import 'dart:async';
import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart';
import '../models/product.dart';

class DatabaseService {
  static final DatabaseService _instance = DatabaseService._internal();
  factory DatabaseService() => _instance;
  DatabaseService._internal();

  static Database? _db;

  static const int _dbVersion = 7;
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
        barcode           TEXT PRIMARY KEY,
        name              TEXT NOT NULL,
        mrp               REAL NOT NULL DEFAULT 0.0,
        selling_rate      REAL NOT NULL DEFAULT 0.0,
        wholesale_rate    REAL,
        tax_percent       REAL NOT NULL DEFAULT 0.0,
        unit_code         TEXT DEFAULT '',
        category          TEXT DEFAULT '',
        available_net_qty INTEGER NOT NULL DEFAULT 0,
        pack_size         INTEGER NOT NULL DEFAULT 0,
        allow_loose_sale  INTEGER NOT NULL DEFAULT 0,
        packing_display   TEXT DEFAULT '',
        synced_at         TEXT NOT NULL
      )
    ''');
    await _ensureSearchIndexes(db);
  }

  Future<void> _ensureSearchIndexes(Database db) async {
    await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_cached_products_name ON cached_products(name)');
    try {
      await db.execute(
          'CREATE VIRTUAL TABLE IF NOT EXISTS cached_products_fts USING fts4(barcode, name, category)');
    } catch (_) {
      // Fallback gracefully if platform SQLite build omits FTS4
    }
  }

  Future<void> _rebuildFtsIndex(Database db) async {
    try {
      await db.execute('DELETE FROM cached_products_fts');
      await db.execute(
          'INSERT INTO cached_products_fts (barcode, name, category) SELECT barcode, name, category FROM cached_products');
    } catch (_) {}
  }

  Future<void> _onUpgrade(Database db, int oldVersion, int newVersion) async {
    if (oldVersion < 2) {
      await db.execute('ALTER TABLE cached_products ADD COLUMN available_net_qty INTEGER NOT NULL DEFAULT 0');
    }
    if (oldVersion < 3) {
      await db.execute('UPDATE pending_scans SET synced = 1');
    }
    if (oldVersion < 4) {
      try {
        await db.execute('ALTER TABLE cached_products ADD COLUMN pack_size INTEGER NOT NULL DEFAULT 0');
      } catch (_) {}
      try {
        await db.execute('ALTER TABLE cached_products ADD COLUMN allow_loose_sale INTEGER NOT NULL DEFAULT 0');
      } catch (_) {}
      try {
        await db.execute('ALTER TABLE cached_products ADD COLUMN packing_display TEXT DEFAULT ""');
      } catch (_) {}
    }
    if (oldVersion < 5) {
      try {
        await db.execute('ALTER TABLE cached_products ADD COLUMN selling_rate REAL NOT NULL DEFAULT 0.0');
      } catch (_) {}
    }
    if (oldVersion < 6) {
      try {
        // wholesale_rate is nullable — no default needed
        await db.execute('ALTER TABLE cached_products ADD COLUMN wholesale_rate REAL');
      } catch (_) {}
    }
    if (oldVersion < 7) {
      await _ensureSearchIndexes(db);
      await _rebuildFtsIndex(db);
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
    await _rebuildFtsIndex(d);
  }

  /// Returns all cached products (for catalog browsing screen).
  Future<List<Product>> getAllCachedProducts() async {
    final d = await db;
    final rows = await d.query('cached_products', orderBy: 'name ASC');
    return rows.map(Product.fromDb).toList();
  }

  /// Search cached products by name or barcode (uses FTS4 index when available, with LIKE fallback).
  Future<List<Product>> searchProducts(String query) async {
    final d = await db;
    final trimmed = query.trim();
    if (trimmed.isEmpty) {
      return getAllCachedProducts();
    }

    // Sanitize tokens for FTS4 prefix query (alphanumeric tokens only)
    final tokens = trimmed
        .split(RegExp(r'\s+'))
        .map((t) => t.replaceAll(RegExp(r'[^a-zA-Z0-9]'), ''))
        .where((t) => t.isNotEmpty)
        .toList();

    if (tokens.isNotEmpty) {
      try {
        final matchExpr = tokens.map((t) => '$t*').join(' ');
        final ftsRows = await d.rawQuery(
          '''
          SELECT p.* FROM cached_products p
          JOIN cached_products_fts f ON p.barcode = f.barcode
          WHERE cached_products_fts MATCH ?
          ORDER BY p.name ASC
          LIMIT 50
          ''',
          [matchExpr],
        );
        if (ftsRows.isNotEmpty) {
          return ftsRows.map(Product.fromDb).toList();
        }
      } catch (_) {
        // Fallback to LIKE below if FTS4 is unavailable
      }
    }

    final like = '%${trimmed.toLowerCase()}%';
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
      final prod = Product.fromJson(p);
      batch.insert(
        'cached_products',
        {
          'barcode': prod.barcode,
          'name': prod.name,
          'mrp': prod.mrp,
          'selling_rate': prod.sellingRate,
          'wholesale_rate': prod.wholesaleRate,
          'tax_percent': prod.taxPercent,
          'unit_code': prod.unitCode,
          'category': prod.category,
          'available_net_qty': prod.availableNetQty,
          'pack_size': prod.packSize,
          'allow_loose_sale': prod.allowLooseSale ? 1 : 0,
          'packing_display': prod.packagingDisplay,
          'synced_at': now,
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
    await batch.commit(noResult: true);
    await _rebuildFtsIndex(d);
  }

  Future<void> close() async {
    final d = _db;
    if (d != null) {
      await d.close();
      _db = null;
    }
  }
}
