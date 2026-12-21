/// Progress event emitted during data import operations.
class ImportProgress {
  final String table; // table name (Teams, Players, ...)
  final int processed; // number processed so far
  final int total; // total to process (if known)
  final String stage; // 'reading', 'writing', 'done', 'error', 'cancelled'
  final String? message; // optional message or error

  ImportProgress({
    required this.table,
    required this.processed,
    required this.total,
    required this.stage,
    this.message,
  });
}

/// An abstract class that defines the interface for database operations.
abstract class DatabaseProvider {
  Future<bool> open(String path, {String? createWithSportId});
  Future<bool> openFromPath(String path);
  String get path;
  Future<bool> get isImporting;
  Future<void> close();
  Future<List<String>> getAvailableDatabases({String? sportFilter});

  /// Query rows under a path or table.
  ///
  /// Backwards-compatible: callers can still pass [table] + [where]/[whereArgs]/[orderBy]
  /// which will be handled with a client-side filter when native queries aren't possible.
  /// Preferred RTDB-style parameters: provide [path] (full RTDB path) and any of
  /// [orderByChild], [equalTo], [startAt], [endAt], [limitToFirst], [limitToLast].
  Future<List<Map<String, dynamic>>> query(
    String table, {
    String? path,
    String? where,
    List<dynamic>? whereArgs,
    String? orderBy,
    String? orderByChild,
    dynamic equalTo,
    dynamic startAt,
    dynamic endAt,
    int? limitToFirst,
    int? limitToLast,
  });

  Future<String?> insert(
    String table,
    Map<String, dynamic> data, {
    String? key,
    String? path,
  });

  /// Update rows under a table or path. If [key] is provided, only that child is updated.
  /// If [orderByChild] + [equalTo] are provided, they will be used as a native RTDB query
  /// to locate children to update. Otherwise [where]/[whereArgs] fallback is used.
  Future<void> update(
    String table,
    Map<String, dynamic> data, {
    String? path,
    String? key,
    String? where,
    List<dynamic>? whereArgs,
    String? orderByChild,
    dynamic equalTo,
  });

  /// Delete rows under a table or path. Accepts the same targeting options as [update].
  Future<void> delete(
    String table, {
    String? path,
    String? key,
    String? where,
    List<dynamic>? whereArgs,
    String? orderByChild,
    dynamic equalTo,
  });
}
