// lib/models/pending_scan.dart
// A scan recorded offline that needs to be synced when reconnected

class PendingScan {
  final int? id;
  final String barcode;
  final int qty;
  final String timestamp;
  final bool synced;

  const PendingScan({
    this.id,
    required this.barcode,
    required this.qty,
    required this.timestamp,
    this.synced = false,
  });

  factory PendingScan.fromDb(Map<String, dynamic> row) => PendingScan(
        id: row['id'] as int?,
        barcode: row['barcode'] as String,
        qty: (row['qty'] as num).toInt(),
        timestamp: row['timestamp'] as String,
        synced: (row['synced'] as int) == 1,
      );

  Map<String, dynamic> toDbMap() => {
        if (id != null) 'id': id,
        'barcode': barcode,
        'qty': qty,
        'timestamp': timestamp,
        'synced': synced ? 1 : 0,
      };
}
