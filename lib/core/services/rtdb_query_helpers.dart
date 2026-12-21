/// Pure helper functions for validating Firebase RTDB paths and
/// normalizing/filtering/sorting snapshot values.

/// Validate that a path is safe for Firebase Realtime Database.
/// Firebase paths cannot contain: . $ # [ ] or have empty components.
bool isValidFirebasePath(String path) {
  if (path.isEmpty) return false;
  if (path.contains('//')) return false;
  if (path.contains('.')) return false;
  if (path.contains(r'$')) return false;
  if (path.contains('#')) return false;
  if (path.contains('[')) return false;
  if (path.contains(']')) return false;
  return true;
}

/// Convert a raw Firebase RTDB snapshot value (List or Map) into a list of maps.
List<Map<String, dynamic>> normalizeRtdbRows(dynamic value) {
  final List<Map<String, dynamic>> rows = [];
  if (value is List) {
    for (final e in value) {
      if (e is Map) {
        final m = <String, dynamic>{};
        e.forEach((key, v) {
          m[key.toString()] = v;
        });
        rows.add(m);
      }
    }
  } else if (value is Map) {
    for (final entry in value.entries) {
      final v = entry.value;
      if (v is Map) {
        final m = <String, dynamic>{};
        v.forEach((key, val) {
          m[key.toString()] = val;
        });
        m['_key'] = entry.key.toString();
        rows.add(m);
      }
    }
  }
  return rows;
}

/// Apply simple SQL-style WHERE filtering (e.g. 'field1=? AND field2=?').
void applyWhereFilter(
  List<Map<String, dynamic>> rows,
  String? where,
  List<dynamic>? whereArgs,
) {
  if (where == null ||
      where.trim().isEmpty ||
      whereArgs == null ||
      whereArgs.isEmpty) {
    return;
  }

  final fields = where.split(RegExp(r'\s+AND\s+', caseSensitive: false));
  final parsedFields = fields
      .map((f) => f.trim().replaceAll(RegExp(r'=\s*\?'), '').trim())
      .toList(growable: false);

  rows.retainWhere((row) {
    for (var i = 0; i < parsedFields.length; i++) {
      final field = parsedFields[i];
      final expected = (i < whereArgs.length) ? whereArgs[i] : null;
      final actual = row.containsKey(field) ? row[field] : null;
      if (expected == null) {
        if (actual != null) return false;
      } else {
        if (actual != expected) return false;
      }
    }
    return true;
  });
}

/// Apply SQL-style ORDER BY sorting (supports 'field', 'field ASC', 'field DESC').
void applyOrderBySort(List<Map<String, dynamic>> rows, String? orderBy) {
  if (orderBy == null || orderBy.trim().isEmpty) return;

  final parts = orderBy.trim().split(RegExp(r'\s+'));
  final orderField = parts[0];
  final desc = parts.length > 1 && parts[1].toUpperCase() == 'DESC';

  rows.sort((a, b) {
    final av = a[orderField];
    final bv = b[orderField];
    if (av == null && bv == null) return 0;
    if (av == null) return desc ? 1 : -1;
    if (bv == null) return desc ? -1 : 1;
    if (av is num && bv is num) {
      return desc ? bv.compareTo(av) : av.compareTo(bv);
    }
    final as = av.toString();
    final bs = bv.toString();
    return desc ? bs.compareTo(as) : as.compareTo(bs);
  });
}

/// Check whether a raw RTDB child map matches a simple AND-joined where clause.
bool rowMatchesWhere(
  Map<dynamic, dynamic> itemMap,
  String? where,
  List<dynamic>? whereArgs,
) {
  if (where == null || whereArgs == null || whereArgs.isEmpty) {
    return true;
  }

  final fields = where.split(RegExp(r'\s+AND\s+', caseSensitive: false));
  int index = 0;
  for (final f in fields) {
    final field = f.replaceAll(RegExp(r'=\s*\?'), '').trim();
    if (index >= whereArgs.length) break;
    final expected = whereArgs[index++];
    if (itemMap[field] != expected) {
      return false;
    }
  }
  return true;
}
