import 'dart:async';
import 'dart:math';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:team_sync/core/services/database_provider.dart';
import 'package:team_sync/core/services/rtdb_query_helpers.dart';
import 'package:team_sync/features/database_sharing/services/database_sharing_service.dart';

export 'package:team_sync/core/services/database_provider.dart';

/// Core tables kept synced locally on mobile/desktop for fast offline access.
const List<String> _coreOfflineTables = ['Teams', 'Players', 'Games', 'Seasons'];

/// Realtime Database provider using `firebase_database`.
class FirebaseDBProvider implements DatabaseProvider {
  final FirebaseDatabase _database;
  final void Function(bool connected)? _onConnectionStateChanged;
  final VoidCallback? _onReconnect;

  // Emits a DateTime when the currently-open database's `lastUpdated` changes.
  final StreamController<DateTime?> _updateController =
      StreamController<DateTime?>.broadcast();
  Stream<DateTime?> get updateStream => _updateController.stream;

  StreamSubscription<DatabaseEvent>? _dbValueSub;
  StreamSubscription<DatabaseEvent>? _connectionSub;

  FirebaseDBProvider({
    FirebaseDatabase? database,
    void Function(bool connected)? onConnectionStateChanged,
    VoidCallback? onReconnect,
  })  : _database = database ?? FirebaseDatabase.instance,
        _onConnectionStateChanged = onConnectionStateChanged,
        _onReconnect = onReconnect {
    if (DatabaseService.isTest) return;

    // Listen to connection state from RTDB special location
    try {
      if (!kIsWeb && !DatabaseService.isTest) {
        _connectionSub =
            _database.ref('.info/connected').onValue.listen((event) {
          final connected = (event.snapshot.value == true);
          _onConnectionStateChanged?.call(connected);
          if (connected) _onReconnect?.call();
        }, onError: (Object e) {
          debugPrint('Connection state stream error: $e');
        });
      }
    } catch (e) {
      debugPrint('Could not subscribe to connection state: $e');
    }
  }

  String _subscriptionId = '';
  String _path = '';
  DatabaseEvent? _dbEvent;
  DataSnapshot? get dbSnapshot => _dbEvent?.snapshot;
  DataSnapshot? get dbDocumentSnapshot => dbSnapshot;

  String? _cachedPublicShareId;

  String? get publicShareId {
    if (_cachedPublicShareId != null) return _cachedPublicShareId;

    final snap = dbDocumentSnapshot;
    if (snap == null || !snap.exists) return null;
    final data = snap.value as Map<dynamic, dynamic>?;
    if (data != null && data.containsKey('publicShareId')) {
      final id = data['publicShareId'];
      return id?.toString();
    }
    return null;
  }

  void _enableCoreKeepSynced(DatabaseReference dbRef) {
    if (kIsWeb || DatabaseService.isTest) return;
    for (final table in _coreOfflineTables) {
      try {
        unawaited(dbRef.child(table).keepSynced(true));
      } catch (e) {
        debugPrint('keepSynced failed for $table: $e');
      }
    }
  }

  Future<void> _subscribeToLastUpdated(DatabaseReference dbRef) async {
    try {
      await _dbValueSub?.cancel();
      // Listen ONLY to `lastUpdated` instead of the entire database root
      // to avoid downloading the full dataset on every row write.
      _dbValueSub = dbRef.child('lastUpdated').onValue.listen((ev) {
        final lu = ev.snapshot.value;
        if (lu is int) {
          _updateController
              .add(DateTime.fromMillisecondsSinceEpoch(lu, isUtc: true));
          return;
        }
        _updateController.add(DateTime.now().toUtc());
      }, onError: (Object e) {
        debugPrint('lastUpdated stream error: $e');
      });
    } catch (e) {
      debugPrint('Failed to subscribe to lastUpdated events: $e');
    }
  }

  @override
  Future<bool> get isImporting async {
    try {
      final snap = dbDocumentSnapshot;
      if (snap == null || !snap.exists) return false;
      final data = snap.value as Map<dynamic, dynamic>?;
      return (data?['isImporting'] == true);
    } catch (_) {
      return false;
    }
  }

  Future<void> set(Map<String, dynamic> map) async {
    final snap = dbDocumentSnapshot;
    if (snap == null || !snap.exists) return;
    final ref = _database.ref(snap.ref.path);
    await ref.update(map);
  }

  Future<void> _getSubscriptionId() async {
    if (_subscriptionId.isNotEmpty) return;

    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) {
        debugPrint('User must be signed in before accessing cloud database');
        return;
      }

      if (user.uid.isNotEmpty) {
        _subscriptionId = user.uid;
        debugPrint('Subscription ID set to: $_subscriptionId');

        if (user.email != null && !kIsWeb) {
          try {
            await DatabaseSharingService.instance.registerUserInLookup();
          } catch (e) {
            debugPrint('Failed to register user for sharing: $e');
          }
        }
      } else {
        debugPrint('Failed to get subscription ID - no user authenticated');
      }
    } catch (e, stackTrace) {
      debugPrint('Error getting subscription ID: $e');
      debugPrint('Stack trace: $stackTrace');
    }
  }

  @override
  Future<List<String>> getAvailableDatabases({String? sportFilter}) async {
    await _getSubscriptionId();

    if (_subscriptionId.isEmpty) {
      debugPrint('getAvailableDatabases: No subscription ID available');
      return [];
    }

    final dbPath = 'subscriptionIds/$_subscriptionId/databases';
    if (!isValidFirebasePath(dbPath)) {
      debugPrint('getAvailableDatabases: Invalid path: $dbPath');
      return [];
    }

    final ref = _database.ref(dbPath);
    final snapshot = await ref.get();
    final ownDatabases = <String>[];
    if (snapshot.exists && snapshot.value != null) {
      final data = snapshot.value as Map<dynamic, dynamic>;
      data.forEach((key, value) {
        bool include = true;
        if (sportFilter != null && value is Map) {
          final dbSportId = value['sportId'] ?? 'soccer';
          if (dbSportId != sportFilter) {
            include = false;
          }
        }
        if (include) {
          ownDatabases.add(key.toString());
        }
      });
    }

    final sharedDatabases = <String>[];
    try {
      final shared = await DatabaseSharingService.instance.getSharedDatabases();
      for (final sharedDb in shared) {
        final displayName =
            '${sharedDb['ownerEmail']} - ${sharedDb['databaseName']}';
        sharedDatabases.add(displayName);
      }
    } catch (e) {
      debugPrint('getAvailableDatabases: Error getting shared databases: $e');
    }

    return [...ownDatabases, ...sharedDatabases];
  }

  @override
  Future<bool> open(String path, {String? createWithSportId}) async {
    await _getSubscriptionId();

    if (_subscriptionId.isEmpty) {
      debugPrint('open: No subscription ID available for path: $path');
      return false;
    }

    final dbPath = 'subscriptionIds/$_subscriptionId/databases/$path';
    _path = dbPath;

    if (!isValidFirebasePath(dbPath)) {
      debugPrint('open: Invalid Firebase path: $dbPath');
      return false;
    }

    final ref = _database.ref(dbPath);
    _dbEvent = await ref.once();
    if (_dbEvent?.snapshot.exists == false) {
      final initData = <String, dynamic>{'version': 1};
      if (createWithSportId != null) {
        initData['sportId'] = createWithSportId;
      }
      await ref.set(initData);
      _dbEvent = await ref.once();
    }

    // Public sharing is opt-in: only cache an existing publicShareId.
    // Users must explicitly call shareDatabase() to make a database public.
    _cachedPublicShareId = publicShareId;

    _enableCoreKeepSynced(ref);
    await _subscribeToLastUpdated(ref);

    return !(await isImporting);
  }

  @override
  Future<bool> openFromPath(String path) async {
    if (path.isEmpty || path.contains('//')) {
      debugPrint('openFromPath: Invalid path: $path');
      return false;
    }

    final parts = path.split('/');
    _path = path;
    _cachedPublicShareId = null;

    if (parts.length > 1 && parts[0] == 'subscriptionIds') {
      _subscriptionId = parts[1];
    }

    if (_subscriptionId.isEmpty &&
        parts.isNotEmpty &&
        parts[0] == 'subscriptionIds') {
      debugPrint(
          'openFromPath: Invalid subscription path - missing subscription ID: $path');
    }

    try {
      final ref = _database.ref(path);

      try {
        debugPrint(
            '[DatabaseService] Checking publicShareId at $path/publicShareId');
        final publicShareSnap = await ref.child('publicShareId').get();
        if (publicShareSnap.exists) {
          debugPrint('openFromPath: Valid public share ID found at $path');
          _cachedPublicShareId = publicShareSnap.value?.toString();
        } else {
          debugPrint('[DatabaseService] publicShareId not found at $path');
          _dbEvent = await ref.once();
          if (_dbEvent?.snapshot.exists == false) {
            debugPrint('openFromPath: Database not found at path: $path');
            return false;
          }
          // Do NOT auto-generate publicShareId; sharing is opt-in.
        }
      } catch (e) {
        if (e is FirebaseException && e.code == 'permission-denied') {
          debugPrint(
              'openFromPath: Permission denied reading publicShareId. Proceeding in case rules allow granular child access. Error: ${e.message}');
        } else {
          debugPrint('openFromPath: Error checking database existence: $e');
          return false;
        }
      }

      _enableCoreKeepSynced(ref);
      await _subscribeToLastUpdated(ref);
    } catch (e, stackTrace) {
      debugPrint('openFromPath: Error accessing path: $e');
      debugPrint('Stack trace: $stackTrace');
      return false;
    }

    return !(await isImporting);
  }

  @override
  String get path => _path;

  String get subscriptionId => _subscriptionId;

  @override
  Future<void> close() async {
    await _dbValueSub?.cancel();
    _dbValueSub = null;
    await _connectionSub?.cancel();
    _connectionSub = null;
  }

  String? _resolveNodePath(String table, String? path) {
    if (path != null && path.isNotEmpty) return path;
    if (_path.isNotEmpty) return '$_path/$table';
    final snap = dbDocumentSnapshot;
    if (snap != null && snap.exists) return '${snap.ref.path}/$table';
    return null;
  }

  @override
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
  }) async {
    final nodePath = _resolveNodePath(table, path);
    if (nodePath == null) return [];

    final ref = _database.ref(nodePath);

    Query? q;
    if (orderByChild != null) {
      q = ref.orderByChild(orderByChild);
    } else if (orderBy != null && orderBy.trim().isNotEmpty) {
      final parts = orderBy.trim().split(RegExp(r'\s+'));
      q = ref.orderByChild(parts[0]);
    }

    if (q != null) {
      if (equalTo != null) q = q.equalTo(equalTo);
      if (startAt != null) q = q.startAt(startAt);
      if (endAt != null) q = q.endAt(endAt);
      if (limitToFirst != null) q = q.limitToFirst(limitToFirst);
      if (limitToLast != null) q = q.limitToLast(limitToLast);

      try {
        final qsnap = await q.get();
        if (!qsnap.exists || qsnap.value == null) return [];
        final rows = normalizeRtdbRows(qsnap.value);
        applyOrderBySort(rows, orderBy);
        return rows;
      } catch (e, st) {
        debugPrint(
            'RTDB native query failed for $nodePath, falling back to full read: $e\n$st');
      }
    }

    // Full-read fallback: fetch entire node and apply SQL-style filters locally
    final snapshot = await ref.get();
    if (!snapshot.exists || snapshot.value == null) return [];

    final rows = normalizeRtdbRows(snapshot.value);
    applyWhereFilter(rows, where, whereArgs);
    applyOrderBySort(rows, orderBy);
    return rows;
  }

  @override
  Future<String?> insert(
    String table,
    Map<String, dynamic> data, {
    String? key,
    String? path,
  }) async {
    final snap = dbDocumentSnapshot;
    if (snap == null || !snap.exists) return null;

    final nodePath = (path != null && path.isNotEmpty)
        ? path
        : '${snap.ref.path}/$table';
    final collectionRef = _database.ref(nodePath);
    if (key != null && key.isNotEmpty) {
      await collectionRef.child(key).set(data);
      return key;
    }
    final newRef = collectionRef.push();
    await newRef.set(data);
    return newRef.key;
  }

  @override
  Future<void> update(
    String table,
    Map<String, dynamic> data, {
    String? path,
    String? key,
    String? where,
    List<dynamic>? whereArgs,
    String? orderByChild,
    dynamic equalTo,
  }) async {
    final snap = dbDocumentSnapshot;
    if (snap == null || !snap.exists) return;

    final nodePath = (path != null && path.isNotEmpty)
        ? path
        : '${snap.ref.path}/$table';
    final collectionRef = _database.ref(nodePath);

    if (key != null && key.isNotEmpty) {
      try {
        final childSnap = await collectionRef.child(key).get();
        if (childSnap.exists) {
          await collectionRef
              .child(key)
              .update(Map<String, dynamic>.from(data));
          return;
        }
      } catch (_) {
        // Continue to id-field fallback below
      }

      final parsedKey = int.tryParse(key) ?? key;
      try {
        final q = collectionRef.orderByChild('id').equalTo(parsedKey);
        final idSnap = await q.get();
        if (idSnap.exists && idSnap.value != null) {
          final map = idSnap.value as Map<dynamic, dynamic>;
          for (final entry in map.entries) {
            await collectionRef
                .child(entry.key.toString())
                .update(Map<String, dynamic>.from(data));
          }
        }
      } catch (_) {
        // ignore fallback failures
      }
      return;
    }

    if (orderByChild != null && equalTo != null) {
      final q = collectionRef.orderByChild(orderByChild).equalTo(equalTo);
      final snapshot = await q.get();
      if (!snapshot.exists || snapshot.value == null) return;
      final map = snapshot.value as Map<dynamic, dynamic>;
      for (final entry in map.entries) {
        await collectionRef
            .child(entry.key.toString())
            .update(Map<String, dynamic>.from(data));
      }
      return;
    }

    final items = await collectionRef.get();
    if (!items.exists || items.value == null) return;
    final map = items.value as Map<dynamic, dynamic>;
    for (final entry in map.entries) {
      final itemMap = entry.value as Map<dynamic, dynamic>;
      if (rowMatchesWhere(itemMap, where, whereArgs)) {
        await collectionRef
            .child(entry.key.toString())
            .update(Map<String, dynamic>.from(data));
      }
    }
  }

  @override
  Future<void> delete(
    String table, {
    String? path,
    String? key,
    String? where,
    List<dynamic>? whereArgs,
    String? orderByChild,
    dynamic equalTo,
  }) async {
    final snap = dbDocumentSnapshot;
    if (snap == null || !snap.exists) return;

    final nodePath = (path != null && path.isNotEmpty)
        ? path
        : '${snap.ref.path}/$table';
    final collectionRef = _database.ref(nodePath);

    if (key != null && key.isNotEmpty) {
      try {
        final childSnap = await collectionRef.child(key).get();
        if (childSnap.exists) {
          await collectionRef.child(key).remove();
          return;
        }
      } catch (_) {
        // Continue to id-field fallback below
      }

      final parsedKey = int.tryParse(key) ?? key;
      try {
        final q = collectionRef.orderByChild('id').equalTo(parsedKey);
        final idSnap = await q.get();
        if (idSnap.exists && idSnap.value != null) {
          final map = idSnap.value as Map<dynamic, dynamic>;
          for (final entry in map.entries) {
            await collectionRef.child(entry.key.toString()).remove();
          }
        }
      } catch (_) {
        // ignore fallback failures
      }
      return;
    }

    if (orderByChild != null && equalTo != null) {
      final q = collectionRef.orderByChild(orderByChild).equalTo(equalTo);
      final snapshot = await q.get();
      if (!snapshot.exists || snapshot.value == null) return;
      final map = snapshot.value as Map<dynamic, dynamic>;
      for (final entry in map.entries) {
        await collectionRef.child(entry.key.toString()).remove();
      }
      return;
    }

    final items = await collectionRef.get();
    if (!items.exists || items.value == null) return;
    final map = items.value as Map<dynamic, dynamic>;
    for (final entry in map.entries) {
      final itemMap = entry.value as Map<dynamic, dynamic>;
      if (rowMatchesWhere(itemMap, where, whereArgs)) {
        await collectionRef.child(entry.key.toString()).remove();
      }
    }
  }

  /// Create or return a public share ID for this database.
  Future<String?> shareDatabase() async {
    final doc = dbDocumentSnapshot;
    if (doc == null) return null;

    final data = doc.value as Map<dynamic, dynamic>?;
    if (data != null && data.containsKey('publicShareId')) {
      final id = data['publicShareId'];
      return id?.toString();
    }

    final random = Random.secure();
    final rt = FirebaseDatabase.instance;
    String publicId = '';
    const int maxAttempts = 10;
    for (int attempt = 0; attempt < maxAttempts; attempt++) {
      publicId = (100000 + random.nextInt(900000)).toString();
      try {
        final mapSnap = await rt.ref('shared_databases/$publicId').get();
        if (!mapSnap.exists) {
          break;
        }
      } catch (e) {
        debugPrint('shareDatabase: failed to check mapping for $publicId: $e');
        break;
      }
      publicId = '';
    }

    if (publicId.isEmpty) {
      publicId = DateTime.now().toUtc().millisecondsSinceEpoch.toString();
    }

    final databasePath = _path;
    const int verifyAttempts = 5;
    for (int verify = 0; verify < verifyAttempts; verify++) {
      try {
        await _database.ref(databasePath).update({'publicShareId': publicId});
        await Future<void>.delayed(const Duration(milliseconds: 300));

        final mapSnap = await rt.ref('shared_databases/$publicId').get();
        if (!mapSnap.exists || mapSnap.value == null) {
          await Future<void>.delayed(const Duration(milliseconds: 200));
          continue;
        }

        final mapVal = mapSnap.value;
        if (mapVal is Map && mapVal['databasePath'] == databasePath) {
          return _cachedPublicShareId = publicId;
        }

        try {
          await _database.ref(databasePath).update({'publicShareId': null});
        } catch (e) {
          debugPrint(
              'shareDatabase: failed to clear collided publicShareId: $e');
        }
        publicId = '';
        break;
      } catch (e) {
        debugPrint(
            'shareDatabase: verification attempt failed for $publicId: $e');
      }
    }

    if (publicId.isEmpty) {
      debugPrint('shareDatabase: could not obtain a unique publicShareId');
      return null;
    }
    return _cachedPublicShareId = publicId;
  }

  /// Open a database by a public share id via `/shared_databases/<id>`.
  Future<bool> openFromId(String id) async {
    final rt = FirebaseDatabase.instance;

    try {
      final currentUser = FirebaseAuth.instance.currentUser;
      debugPrint(
          '[DatabaseService] openFromId: $id. User: ${currentUser?.uid}, IsAnon: ${currentUser?.isAnonymous}');

      final mapSnap = await rt.ref('shared_databases/$id').get();
      if (mapSnap.exists && mapSnap.value != null) {
        final mapVal = mapSnap.value;
        if (mapVal is Map && mapVal['databasePath'] != null) {
          final resolvedPath = mapVal['databasePath'].toString();
          debugPrint('openFromId: resolved publicId $id to path $resolvedPath');
          return await openFromPath(resolvedPath);
        }
      }
    } catch (e) {
      debugPrint('openFromId: failed to read shared_databases/$id: $e');
    }

    return false;
  }
}

/// Singleton service that delegates to a [DatabaseProvider].
class DatabaseService {
  static bool isTest = false;
  static DatabaseService? _instance;
  static DatabaseService get instance =>
      _instance ??= DatabaseService._internal();
  late DatabaseProvider _provider;

  final StreamController<bool> _connectionController =
      StreamController<bool>.broadcast();
  Stream<bool> get connectionState => _connectionController.stream;

  int _pendingWrites = 0;
  final StreamController<int> _pendingController =
      StreamController<int>.broadcast();
  Stream<int> get pendingWrites => _pendingController.stream;

  DateTime? _lastSyncTime;
  final StreamController<DateTime?> _lastSyncController =
      StreamController<DateTime?>.broadcast();
  Stream<DateTime?> get lastSync => _lastSyncController.stream;

  Stream<DateTime?> get databaseUpdates {
    if (_provider is FirebaseDBProvider) {
      return (_provider as FirebaseDBProvider).updateStream;
    }
    return _lastSyncController.stream;
  }

  static const String _prefsLastSyncKey = 'last_sync_time';

  Future<void> _loadLastSyncFromPrefs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final s = prefs.getString(_prefsLastSyncKey);
      if (s != null) {
        final dt = DateTime.tryParse(s);
        if (dt != null) {
          _lastSyncTime = dt;
          _emitLastSync(_lastSyncTime);
        }
      }
    } catch (e) {
      debugPrint('Failed to load last sync from prefs: $e');
    }
  }

  Future<void> _setLastSync(DateTime? t) async {
    _lastSyncTime = t;
    _emitLastSync(_lastSyncTime);
    try {
      final prefs = await SharedPreferences.getInstance();
      if (t == null) {
        await prefs.remove(_prefsLastSyncKey);
      } else {
        await prefs.setString(_prefsLastSyncKey, t.toIso8601String());
      }
    } catch (e) {
      debugPrint('Failed to persist last sync to prefs: $e');
    }
  }

  bool _connected = false;

  void _handleConnectionStateChanged(bool v) {
    _connected = v;
    _connectionController.add(v);
    if (v) {
      unawaited(_setLastSync(DateTime.now()));
    }
  }

  void _emitLastSync(DateTime? t) => _lastSyncController.add(t);
  void _emitPending() => _pendingController.add(_pendingWrites);
  void _incrementPending() {
    _pendingWrites++;
    _emitPending();
  }

  void _decrementPending() {
    if (_pendingWrites > 0) _pendingWrites--;
    _emitPending();
    if (_pendingWrites == 0 && _connected) {
      unawaited(_setLastSync(DateTime.now()));
    }
  }

  void _clearPendingOnReconnect() {
    _pendingWrites = 0;
    _emitPending();
    unawaited(_setLastSync(DateTime.now()));
  }

  FirebaseDBProvider _createFirebaseProvider() {
    return FirebaseDBProvider(
      onConnectionStateChanged: _handleConnectionStateChanged,
      onReconnect: _clearPendingOnReconnect,
    );
  }

  String? get publicShareId {
    if (_provider is FirebaseDBProvider) {
      return (_provider as FirebaseDBProvider).publicShareId;
    }
    return DatabaseService.isTest && _provider.path.isNotEmpty
        ? _provider.path
        : null;
  }

  DatabaseService._internal() {
    _provider = _createFirebaseProvider();
    unawaited(_loadLastSyncFromPrefs());
  }

  void setProvider(DatabaseProvider provider) {
    _provider = provider;
  }

  Future<bool> get isImporting async => await _provider.isImporting;

  Future<void> importToCloud() async {
    if (_provider is FirebaseDBProvider || await isImporting) return;

    final cloudProvider = _createFirebaseProvider();
    final cloudDbName = _provider.path.split('/').last;
    await cloudProvider.open(cloudDbName);

    const tablesToMigrate = ['Teams', 'Seasons', 'Players', 'Games', 'Events'];
    await cloudProvider.set({'isImporting': true});

    for (final table in tablesToMigrate) {
      debugPrint('Querying table: $table');
      final dataToMigrate = await _provider.query(table);

      debugPrint('Migrating table: $table - ${dataToMigrate.length} rows');
      await Future.wait(
        dataToMigrate.map((row) => cloudProvider.insert(table, row)),
      );
    }

    await cloudProvider.set({'isImporting': false});
    await _provider.close();
    setProvider(cloudProvider);

    debugPrint('Importing complete');
  }

  Future<bool> open(String path, {String? createWithSportId}) async =>
      await _provider.open(path, createWithSportId: createWithSportId);

  Future<bool> openFromPath(String path) async {
    if (_provider is! FirebaseDBProvider && !DatabaseService.isTest) {
      setProvider(_createFirebaseProvider());
    }
    return await _provider.openFromPath(path);
  }

  String get path => _provider.path;

  String get subscriptionId {
    if (_provider is FirebaseDBProvider) {
      return (_provider as FirebaseDBProvider).subscriptionId;
    }
    return '';
  }

  String get fullDatabasePath {
    if (_provider is! FirebaseDBProvider) return '';
    final subId = subscriptionId;
    final dbPath = path;
    if (subId.isEmpty || dbPath.isEmpty) return '';
    return 'subscriptionIds/$subId/databases/$dbPath';
  }

  Future<void> close() async => await _provider.close();

  Future<List<String>> getAvailableDatabases({String? sportFilter}) async =>
      await _provider.getAvailableDatabases(sportFilter: sportFilter);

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
  }) async =>
      await _provider.query(
        table,
        path: path,
        where: where,
        whereArgs: whereArgs,
        orderBy: orderBy,
        orderByChild: orderByChild,
        equalTo: equalTo,
        startAt: startAt,
        endAt: endAt,
        limitToFirst: limitToFirst,
        limitToLast: limitToLast,
      );

  Future<String?> insert(
    String table,
    Map<String, dynamic> data, {
    String? key,
    String? path,
  }) async {
    _incrementPending();
    try {
      return await _provider.insert(table, data, key: key, path: path);
    } finally {
      _decrementPending();
    }
  }

  Future<void> update(
    String table,
    Map<String, dynamic> data, {
    String? path,
    String? key,
    String? where,
    List<dynamic>? whereArgs,
    String? orderByChild,
    dynamic equalTo,
  }) async {
    _incrementPending();
    try {
      await _provider.update(
        table,
        data,
        path: path,
        key: key,
        where: where,
        whereArgs: whereArgs,
        orderByChild: orderByChild,
        equalTo: equalTo,
      );
    } finally {
      _decrementPending();
    }
  }

  Future<void> delete(
    String table, {
    String? path,
    String? key,
    String? where,
    List<dynamic>? whereArgs,
    String? orderByChild,
    dynamic equalTo,
  }) async {
    _incrementPending();
    try {
      await _provider.delete(
        table,
        path: path,
        key: key,
        where: where,
        whereArgs: whereArgs,
        orderByChild: orderByChild,
        equalTo: equalTo,
      );
    } finally {
      _decrementPending();
    }
  }

  Future<String?> shareDatabase() async {
    if (_provider is! FirebaseDBProvider) {
      throw Exception('Can only share a cloud database.');
    }
    return await (_provider as FirebaseDBProvider).shareDatabase();
  }

  Future<bool> openFromId(String id) async {
    if (DatabaseService.isTest) {
      return await _provider.open(id);
    }
    if (_provider is! FirebaseDBProvider) {
      setProvider(_createFirebaseProvider());
    }
    return await (_provider as FirebaseDBProvider).openFromId(id);
  }

  Future<bool> openSharedDatabase(String ownerId, String databaseName) async {
    if (_provider is! FirebaseDBProvider) {
      setProvider(_createFirebaseProvider());
    }

    final accessLevel = await DatabaseSharingService.instance
        .checkDatabaseAccess(ownerId, databaseName);

    if (accessLevel == null) {
      debugPrint(
          'openSharedDatabase: No access to database $databaseName owned by $ownerId');
      return false;
    }

    final sharedDbPath = 'subscriptionIds/$ownerId/databases/$databaseName';
    final opened =
        await (_provider as FirebaseDBProvider).openFromPath(sharedDbPath);

    if (opened) {
      debugPrint(
          'openSharedDatabase: Opened shared database with $accessLevel access');
    }

    return opened;
  }

  Future<List<Map<String, dynamic>>> getSharedDatabasesInfo() async {
    return await DatabaseSharingService.instance.getSharedDatabases();
  }

  Future<bool> shareDatabaseWithUser(String userEmail,
      {String accessLevel = 'read'}) async {
    if (_provider is! FirebaseDBProvider) {
      debugPrint('shareDatabaseWithUser: Can only share cloud databases');
      return false;
    }

    final dbPath = _provider.path;
    if (dbPath.isEmpty) {
      debugPrint('shareDatabaseWithUser: No database currently open');
      return false;
    }

    final databaseName = dbPath.contains('/') ? dbPath.split('/').last : dbPath;
    return await DatabaseSharingService.instance.grantDatabaseAccess(
      databaseName,
      userEmail,
      accessLevel: accessLevel,
    );
  }

  Future<bool> unshareDatabaseFromUser(String userEmail) async {
    if (_provider is! FirebaseDBProvider) {
      debugPrint('unshareDatabaseFromUser: Can only manage cloud databases');
      return false;
    }

    final dbPath = _provider.path;
    if (dbPath.isEmpty) {
      debugPrint('unshareDatabaseFromUser: No database currently open');
      return false;
    }

    final databaseName = dbPath.contains('/') ? dbPath.split('/').last : dbPath;
    return await DatabaseSharingService.instance.revokeDatabaseAccess(
      databaseName,
      userEmail,
    );
  }

  Future<List<Map<String, dynamic>>> getDatabaseAccessList() async {
    if (_provider is! FirebaseDBProvider) {
      debugPrint('getDatabaseAccessList: Can only manage cloud databases');
      return [];
    }

    final dbPath = _provider.path;
    if (dbPath.isEmpty) {
      debugPrint('getDatabaseAccessList: No database currently open');
      return [];
    }

    final databaseName = dbPath.contains('/') ? dbPath.split('/').last : dbPath;
    return await DatabaseSharingService.instance
        .getDatabaseAccessList(databaseName);
  }

  Future<bool> exists(String dbName) async {
    final databases = await getAvailableDatabases();
    return databases.contains(dbName);
  }
}
