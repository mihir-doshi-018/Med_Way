import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';
import 'supabase_service.dart';

/// Timestamp compatibility wrapper for Supabase migration
class Timestamp implements Comparable<Timestamp> {
  final int seconds;
  final int nanoseconds;

  const Timestamp(this.seconds, this.nanoseconds);

  factory Timestamp.now() => Timestamp.fromDate(DateTime.now());

  factory Timestamp.fromDate(DateTime date) {
    return Timestamp(
      date.millisecondsSinceEpoch ~/ 1000,
      (date.microsecondsSinceEpoch % 1000000) * 1000,
    );
  }

  factory Timestamp.fromMillisecondsSinceEpoch(int milliseconds) {
    return Timestamp(
      milliseconds ~/ 1000,
      (milliseconds % 1000) * 1000000,
    );
  }

  DateTime toDate() => DateTime.fromMillisecondsSinceEpoch(seconds * 1000 + nanoseconds ~/ 1000000);

  int get millisecondsSinceEpoch => seconds * 1000 + nanoseconds ~/ 1000000;

  @override
  int compareTo(Timestamp other) {
    if (seconds == other.seconds) {
      return nanoseconds.compareTo(other.nanoseconds);
    }
    return seconds.compareTo(other.seconds);
  }

  @override
  String toString() => toDate().toIso8601String();
}

/// FieldValue compatibility wrapper
class FieldValue {
  final String _type;
  const FieldValue._(this._type);

  static FieldValue serverTimestamp() => const FieldValue._('serverTimestamp');
  static FieldValue delete() => const FieldValue._('delete');

  dynamic toValue() {
    if (_type == 'serverTimestamp') return DateTime.now().toUtc().toIso8601String();
    return null;
  }
}

/// SetOptions compatibility wrapper
class SetOptions {
  final bool merge;
  const SetOptions({this.merge = false});
}

/// DocumentSnapshot compatibility wrapper
class DocumentSnapshot {
  final String id;
  final Map<String, dynamic>? _data;
  final bool exists;

  DocumentSnapshot(this.id, this._data, {this.exists = true});

  Map<String, dynamic> data() => _data != null ? Map<String, dynamic>.from(_data) : {};

  dynamic get(Object field) {
    if (_data == null) return null;
    return _data[field.toString()];
  }

  dynamic operator [](Object field) => get(field);
}

/// QuerySnapshot compatibility wrapper
class QuerySnapshot {
  final List<DocumentSnapshot> docs;
  QuerySnapshot(this.docs);

  int get size => docs.length;
}

/// Query and Collection Reference compatibility backed by Supabase
class CollectionReference {
  final String path;
  final Map<String, dynamic> _filters = {};
  int? _limit;
  String? _orderField;
  bool _orderDescending = false;

  CollectionReference(this.path);

  String get id => path.split('/').last;

  DocumentReference doc([String? docId]) {
    final resolvedId = docId ?? const Uuid().v4();
    return DocumentReference('$path/$resolvedId', id: resolvedId);
  }

  CollectionReference where(
    String field, {
    dynamic isEqualTo,
    dynamic isGreaterThan,
    dynamic isLessThan,
    dynamic isGreaterThanOrEqualTo,
    dynamic isLessThanOrEqualTo,
  }) {
    final query = CollectionReference(path);
    query._filters.addAll(_filters);
    if (isEqualTo != null) query._filters[field] = isEqualTo;
    if (isGreaterThan != null) query._filters['${field}__gt'] = isGreaterThan;
    if (isLessThan != null) query._filters['${field}__lt'] = isLessThan;
    if (isGreaterThanOrEqualTo != null) query._filters['${field}__gte'] = isGreaterThanOrEqualTo;
    if (isLessThanOrEqualTo != null) query._filters['${field}__lte'] = isLessThanOrEqualTo;
    query._limit = _limit;
    query._orderField = _orderField;
    query._orderDescending = _orderDescending;
    return query;
  }

  CollectionReference orderBy(String field, {bool descending = false}) {
    final query = CollectionReference(path);
    query._filters.addAll(_filters);
    query._limit = _limit;
    query._orderField = field;
    query._orderDescending = descending;
    return query;
  }

  CollectionReference limit(int n) {
    final query = CollectionReference(path);
    query._filters.addAll(_filters);
    query._limit = n;
    query._orderField = _orderField;
    query._orderDescending = _orderDescending;
    return query;
  }

  Future<DocumentReference> add(Map<String, dynamic> data) async {
    final c = supabaseService.client;
    final rowId = data['id']?.toString() ?? const Uuid().v4();
    final sanitizedData = _sanitizeData(data);
    sanitizedData['id'] = rowId;

    if (c != null) {
      try {
        final table = _mapCollectionToTable(path);
        await c.from(table).insert(sanitizedData);
      } catch (e) {
        debugPrint('[SupabaseCompat] Insert notice into $path: $e');
      }
    }
    return DocumentReference('$path/$rowId', id: rowId);
  }

  Future<QuerySnapshot> get() async {
    final c = supabaseService.client;
    if (c == null) {
      return QuerySnapshot([]);
    }

    try {
      final table = _mapCollectionToTable(path);
      dynamic q = c.from(table).select();

      for (final entry in _filters.entries) {
        final key = entry.key;
        if (key.endsWith('__gt')) {
          final col = _mapFieldToColumn(key.substring(0, key.length - 4));
          q = q.gt(col, entry.value);
        } else if (key.endsWith('__lt')) {
          final col = _mapFieldToColumn(key.substring(0, key.length - 4));
          q = q.lt(col, entry.value);
        } else if (key.endsWith('__gte')) {
          final col = _mapFieldToColumn(key.substring(0, key.length - 5));
          q = q.gte(col, entry.value);
        } else if (key.endsWith('__lte')) {
          final col = _mapFieldToColumn(key.substring(0, key.length - 5));
          q = q.lte(col, entry.value);
        } else {
          final col = _mapFieldToColumn(key);
          q = q.eq(col, entry.value);
        }
      }

      if (_orderField != null) {
        final col = _mapFieldToColumn(_orderField!);
        q = q.order(col, ascending: !_orderDescending);
      }

      if (_limit != null) {
        q = q.limit(_limit!);
      }

      final List<dynamic> rows = await q;
      final docs = rows.map((r) {
        final map = Map<String, dynamic>.from(r as Map);
        final docId = map['id']?.toString() ?? const Uuid().v4();
        return DocumentSnapshot(docId, map, exists: true);
      }).toList();

      return QuerySnapshot(docs);
    } catch (e) {
      debugPrint('[SupabaseCompat] Error querying $path: $e');
      return QuerySnapshot([]);
    }
  }

  Stream<QuerySnapshot> snapshots() {
    // Return periodic stream backed by get()
    return Stream.periodic(const Duration(seconds: 4))
        .asyncMap((_) => get())
        .asBroadcastStream();
  }

  static String _mapCollectionToTable(String col) {
    final parts = col.split('/');
    final name = parts.last.toLowerCase();
    if (name == 'users') return 'users';
    if (name == 'doctors') return 'doctors';
    if (name == 'pharmacies') return 'pharmacies';
    if (name == 'appointments') return 'appointments';
    if (name == 'medicines') return 'pharmacies';
    if (name == 'orders') return 'orders';
    if (name == 'patients') return 'users';
    if (name == 'reminders') return 'medicine_reminders';
    if (name == 'medical_records') return 'medical_records';
    return name;
  }

  static String _mapFieldToColumn(String field) {
    if (field == 'name') return 'full_name';
    return field;
  }

  static Map<String, dynamic> _sanitizeData(Map<String, dynamic> data) {
    final copy = <String, dynamic>{};
    data.forEach((k, v) {
      if (v is FieldValue) {
        copy[k] = v.toValue();
      } else if (v is Timestamp) {
        copy[k] = v.toDate().toUtc().toIso8601String();
      } else {
        copy[k] = v;
      }
    });
    return copy;
  }
}

/// DocumentReference compatibility backed by Supabase
class DocumentReference {
  final String path;
  final String id;

  DocumentReference(this.path, {String? id}) : id = id ?? path.split('/').last;

  CollectionReference collection(String subCollection) {
    return CollectionReference('$path/$subCollection');
  }

  Stream<DocumentSnapshot> snapshots() {
    return Stream.periodic(const Duration(seconds: 4))
        .asyncMap((_) => get())
        .asBroadcastStream();
  }

  Future<DocumentSnapshot> get() async {
    final c = supabaseService.client;
    if (c == null) {
      return DocumentSnapshot(id, null, exists: false);
    }

    try {
      final parts = path.split('/');
      final tableName = CollectionReference._mapCollectionToTable(parts[0]);
      final row = await c.from(tableName).select().eq('id', id).maybeSingle();
      if (row != null) {
        return DocumentSnapshot(id, Map<String, dynamic>.from(row), exists: true);
      }
      return DocumentSnapshot(id, null, exists: false);
    } catch (e) {
      debugPrint('[SupabaseCompat] Error fetching doc $path: $e');
      return DocumentSnapshot(id, null, exists: false);
    }
  }

  Future<void> set(Map<String, dynamic> data, [SetOptions? options]) async {
    final c = supabaseService.client;
    if (c == null) return;
    try {
      final parts = path.split('/');
      final tableName = CollectionReference._mapCollectionToTable(parts[0]);
      final clean = CollectionReference._sanitizeData(data);
      clean['id'] = id;
      clean['updated_at'] = DateTime.now().toUtc().toIso8601String();

      await c.from(tableName).upsert(clean);
    } catch (e) {
      debugPrint('[SupabaseCompat] Error setting doc $path: $e');
    }
  }

  Future<void> update(Map<String, dynamic> data) async {
    final c = supabaseService.client;
    if (c == null) return;
    try {
      final parts = path.split('/');
      final tableName = CollectionReference._mapCollectionToTable(parts[0]);
      final clean = CollectionReference._sanitizeData(data);
      clean['updated_at'] = DateTime.now().toUtc().toIso8601String();

      await c.from(tableName).update(clean).eq('id', id);
    } catch (e) {
      debugPrint('[SupabaseCompat] Error updating doc $path: $e');
    }
  }

  Future<void> delete() async {
    final c = supabaseService.client;
    if (c == null) return;
    try {
      final parts = path.split('/');
      final tableName = CollectionReference._mapCollectionToTable(parts[0]);
      await c.from(tableName).delete().eq('id', id);
    } catch (e) {
      debugPrint('[SupabaseCompat] Error deleting doc $path: $e');
    }
  }
}

/// FirebaseFirestore drop-in replacement backed by Supabase
class FirebaseFirestore {
  static final FirebaseFirestore _instance = FirebaseFirestore._();
  FirebaseFirestore._();

  static FirebaseFirestore get instance => _instance;

  CollectionReference collection(String collectionPath) {
    return CollectionReference(collectionPath);
  }

  CollectionReference collectionGroup(String collectionPath) {
    return CollectionReference(collectionPath);
  }
}

/// Storage Reference compatibility backed by Supabase Storage
class Reference {
  final String path;
  final String bucket;

  Reference({required this.bucket, required this.path});

  Reference child(String subPath) {
    final cleanSub = subPath.startsWith('/') ? subPath.substring(1) : subPath;
    final newPath = path.isEmpty ? cleanSub : '$path/$cleanSub';
    return Reference(bucket: bucket, path: newPath);
  }

  UploadTask putFile(File file) {
    return UploadTask(file.readAsBytes().then((bytes) => _upload(bytes)), this);
  }

  UploadTask putData(Uint8List bytes) {
    return UploadTask(_upload(bytes), this);
  }

  Future<TaskSnapshot> _upload(Uint8List bytes) async {
    final url = await supabaseService.uploadImageBytes(
      bucket: bucket,
      path: path,
      bytes: bytes,
    );
    return TaskSnapshot(this, url ?? '');
  }

  Future<String> getDownloadURL() async {
    final c = supabaseService.client;
    if (c == null) return 'https://placeholder.medway.app/$path';
    return c.storage.from(bucket).getPublicUrl(path);
  }

  Future<void> delete() async {
    final c = supabaseService.client;
    if (c == null) return;
    try {
      await c.storage.from(bucket).remove([path]);
    } catch (e) {
      debugPrint('[SupabaseCompat] Error deleting storage item $path: $e');
    }
  }

  Future<ListResult> listAll() async {
    final c = supabaseService.client;
    if (c == null) return ListResult([]);
    try {
      final files = await c.storage.from(bucket).list(path: path);
      final refs = files.map((f) => Reference(bucket: bucket, path: '$path/${f.name}')).toList();
      return ListResult(refs);
    } catch (e) {
      return ListResult([]);
    }
  }
}

class UploadTask implements Future<TaskSnapshot> {
  final Future<TaskSnapshot> _future;
  final Reference ref;
  UploadTask(this._future, this.ref);

  Future<TaskSnapshot> get snapshot => _future;

  @override
  Stream<TaskSnapshot> asStream() => _future.asStream();

  @override
  Future<TaskSnapshot> catchError(Function onError, {bool Function(Object error)? test}) =>
      _future.catchError(onError, test: test);

  @override
  Future<R> then<R>(FutureOr<R> Function(TaskSnapshot value) onValue, {Function? onError}) =>
      _future.then(onValue, onError: onError);

  @override
  Future<TaskSnapshot> timeout(Duration timeLimit, {FutureOr<TaskSnapshot> Function()? onTimeout}) =>
      _future.timeout(timeLimit, onTimeout: onTimeout);

  @override
  Future<TaskSnapshot> whenComplete(FutureOr<void> Function() action) =>
      _future.whenComplete(action);
}

class TaskSnapshot {
  final Reference ref;
  final String downloadUrl;
  TaskSnapshot(this.ref, this.downloadUrl);
}

class ListResult {
  final List<Reference> items;
  ListResult(this.items);
}

/// FirebaseStorage drop-in replacement backed by Supabase Storage
class FirebaseStorage {
  static final FirebaseStorage _instance = FirebaseStorage._();
  FirebaseStorage._();

  static FirebaseStorage get instance => _instance;

  Reference ref([String? initialPath]) {
    final p = initialPath ?? '';
    final bucket = p.startsWith('profile') ? 'profiles' : 'images';
    return Reference(bucket: bucket, path: p);
  }

  Reference refFromURL(String url) {
    return Reference(bucket: 'images', path: url.split('/').last);
  }
}

/// FirebaseAuth drop-in replacement backed by Supabase Auth
class FirebaseAuth {
  static final FirebaseAuth _instance = FirebaseAuth._();
  FirebaseAuth._();

  static FirebaseAuth get instance => _instance;

  User? get currentUser {
    final supaUser = supabaseService.currentUser;
    if (supaUser == null) return null;
    return User(
      uid: supaUser.id,
      email: supaUser.email,
      displayName: supaUser.userMetadata?['full_name'] as String?,
    );
  }

  Future<void> signOut() => supabaseService.signOut();

  Future<void> sendPasswordResetEmail({required String email}) =>
      supabaseService.resetPasswordForEmail(email);
}

/// User drop-in compatibility wrapper
class User {
  final String uid;
  final String? email;
  final String? displayName;
  final String? photoURL;

  User({required this.uid, this.email, this.displayName, this.photoURL});
}
