/// Accès à Cloud Firestore par son API REST (fonctionne de la même façon sur
/// Android et Windows, sans module natif).
library;

import 'dart:convert';

import 'package:http/http.dart' as http;

class FirestoreError implements Exception {
  final int status;
  final String code;
  final String message;
  FirestoreError(this.status, this.code, this.message);
  bool get isAuth => status == 401;
  bool get isDenied => status == 403 || code == 'PERMISSION_DENIED';
  @override
  String toString() => 'FirestoreError($status $code: $message)';
}

class RemoteDoc {
  final String collection;
  final String id;
  final Map<String, dynamic> fields;
  final String? updatedAt;
  RemoteDoc(this.collection, this.id, this.fields, this.updatedAt);
}

/// Interface (remplacée par une fausse base dans les tests).
abstract class RemoteStore {
  Future<void> commit(Map<String, Map<String, dynamic>> writes);
  Future<List<RemoteDoc>> changedSince(String collection, String? sinceIso);
}

// ------------------------------------------------------------- encodage
Map<String, dynamic> encodeValue(dynamic v) {
  if (v == null) return {'nullValue': null};
  if (v is bool) return {'booleanValue': v};
  if (v is int) return {'integerValue': v.toString()};
  if (v is double) return {'doubleValue': v};
  if (v is String) return {'stringValue': v};
  if (v is Map) {
    return {
      'mapValue': {'fields': v.map((k, x) => MapEntry(k.toString(), encodeValue(x)))}
    };
  }
  if (v is List) {
    return {
      'arrayValue': {'values': v.map(encodeValue).toList()}
    };
  }
  throw ArgumentError('type non pris en charge : ${v.runtimeType}');
}

dynamic decodeValue(Map<String, dynamic> v) {
  if (v.containsKey('nullValue')) return null;
  if (v.containsKey('booleanValue')) return v['booleanValue'] as bool;
  if (v.containsKey('integerValue')) return int.parse(v['integerValue'].toString());
  if (v.containsKey('doubleValue')) return (v['doubleValue'] as num).toDouble();
  if (v.containsKey('stringValue')) return v['stringValue'] as String;
  if (v.containsKey('timestampValue')) return v['timestampValue'] as String;
  if (v.containsKey('mapValue')) {
    final f = (v['mapValue'] as Map)['fields'] as Map? ?? {};
    return f.map((k, x) => MapEntry(k.toString(), decodeValue(Map<String, dynamic>.from(x as Map))));
  }
  if (v.containsKey('arrayValue')) {
    final vals = (v['arrayValue'] as Map)['values'] as List? ?? [];
    return vals.map((x) => decodeValue(Map<String, dynamic>.from(x as Map))).toList();
  }
  return null;
}

Map<String, dynamic> decodeFields(Map<String, dynamic>? fields) =>
    (fields ?? {}).map((k, v) => MapEntry(k, decodeValue(Map<String, dynamic>.from(v as Map))));

// ------------------------------------------------------------- client REST
class FirestoreRest implements RemoteStore {
  FirestoreRest({
    required this.projectId,
    required this.budgetId,
    required this.token,
    http.Client? client,
  }) : _http = client ?? http.Client();

  final String projectId;
  final String budgetId;
  final Future<String> Function({bool forceRefresh}) token;
  final http.Client _http;

  String get _root => 'projects/$projectId/databases/(default)/documents';
  String get _base => 'https://firestore.googleapis.com/v1/$_root';
  String _docName(String path) => '$_root/budgets/$budgetId/$path';

  Future<dynamic> _post(String url, Object body) async {
    for (var attempt = 0; attempt < 2; attempt++) {
      final tok = await token(forceRefresh: attempt > 0);
      final r = await _http
          .post(Uri.parse(url),
              headers: {'Authorization': 'Bearer $tok', 'Content-Type': 'application/json'},
              body: jsonEncode(body))
          .timeout(const Duration(seconds: 30));
      if (r.statusCode == 401 && attempt == 0) continue; // jeton expiré : on le renouvelle
      if (r.statusCode >= 200 && r.statusCode < 300) {
        return r.body.isEmpty ? null : jsonDecode(utf8.decode(r.bodyBytes));
      }
      var code = '', msg = r.body;
      try {
        final e = (jsonDecode(utf8.decode(r.bodyBytes)) as Map)['error'] as Map;
        code = (e['status'] ?? '').toString();
        msg = (e['message'] ?? '').toString();
      } catch (_) {}
      throw FirestoreError(r.statusCode, code, msg);
    }
    throw FirestoreError(401, 'UNAUTHENTICATED', 'jeton refusé');
  }

  /// Écrit les documents (chemin "collection/id" -> champs) ; la date de
  /// modification est posée par le serveur.
  @override
  Future<void> commit(Map<String, Map<String, dynamic>> writes) async {
    final entries = writes.entries.toList();
    for (var i = 0; i < entries.length; i += 400) {
      final chunk = entries.sublist(i, i + 400 > entries.length ? entries.length : i + 400);
      await _post('$_base:commit', {
        'writes': [
          for (final e in chunk)
            {
              'update': {
                'name': _docName(e.key),
                'fields': e.value.map((k, v) => MapEntry(k, encodeValue(v))),
              },
              'updateTransforms': [
                {'fieldPath': 'updatedAt', 'setToServerValue': 'REQUEST_TIME'}
              ],
            }
        ]
      });
    }
  }

  @override
  Future<List<RemoteDoc>> changedSince(String collection, String? sinceIso) async {
    final query = <String, dynamic>{
      'from': [
        {'collectionId': collection}
      ],
    };
    if (sinceIso != null) {
      query['where'] = {
        'fieldFilter': {
          'field': {'fieldPath': 'updatedAt'},
          'op': 'GREATER_THAN_OR_EQUAL',
          'value': {'timestampValue': sinceIso},
        }
      };
      query['orderBy'] = [
        {
          'field': {'fieldPath': 'updatedAt'},
          'direction': 'ASCENDING'
        }
      ];
    }
    final res = await _post('$_base/budgets/$budgetId:runQuery', {'structuredQuery': query});
    final out = <RemoteDoc>[];
    for (final row in (res as List? ?? [])) {
      final doc = (row as Map)['document'] as Map?;
      if (doc == null) continue;
      final name = doc['name'] as String;
      final id = name.substring(name.lastIndexOf('/') + 1);
      final fields = decodeFields(Map<String, dynamic>.from(doc['fields'] as Map? ?? {}));
      out.add(RemoteDoc(collection, id, fields, fields['updatedAt'] as String? ?? doc['updateTime'] as String?));
    }
    return out;
  }
}
