/// Synchronisation : envoie les modifications locales, puis récupère celles des
/// autres appareils. Fonctionne sans Internet (tout est gardé en attente).
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'firestore.dart';
import 'store.dart';

enum SyncState { localOnly, idle, syncing, offline, denied, error }

class SyncEngine extends ChangeNotifier {
  SyncEngine(this.store, this.remote);

  final ShopStore store;
  final RemoteStore? remote;

  SyncState state = SyncState.idle;
  DateTime? lastSuccess;
  String? lastError;

  Timer? _timer;
  Timer? _debounce;
  bool _running = false;
  bool _again = false;

  /// Marge de recouvrement pour ne rien manquer (les doublons sont sans effet).
  static const overlap = Duration(seconds: 10);

  bool get hasPending => store.outbox.isNotEmpty;

  void start({Duration every = const Duration(seconds: 20)}) {
    if (remote == null) {
      state = SyncState.localOnly;
      store.ensureDefaultSections();
      notifyListeners();
      return;
    }
    store.onLocalWrite = () {
      _debounce?.cancel();
      _debounce = Timer(const Duration(milliseconds: 1200), syncNow);
      notifyListeners();
    };
    _timer?.cancel();
    _timer = Timer.periodic(every, (_) => syncNow());
    syncNow();
  }

  void stop() {
    _timer?.cancel();
    _debounce?.cancel();
    store.onLocalWrite = null;
  }

  Future<void> syncNow() async {
    final r = remote;
    if (r == null) return;
    if (_running) {
      _again = true;
      return;
    }
    _running = true;
    try {
      do {
        _again = false;
        state = SyncState.syncing;
        notifyListeners();
        await _once(r);
        state = SyncState.idle;
        lastSuccess = DateTime.now();
        lastError = null;
      } while (_again);
    } on FirestoreError catch (e) {
      state = e.isDenied ? SyncState.denied : SyncState.error;
      lastError = e.message;
    } on SocketException {
      state = SyncState.offline;
    } on http.ClientException {
      state = SyncState.offline;
    } on TimeoutException {
      state = SyncState.offline;
    } catch (e) {
      state = SyncState.error;
      lastError = e.toString();
    } finally {
      _running = false;
      store.afterSync();
      notifyListeners();
    }
  }

  Future<void> _once(RemoteStore r) async {
    // 1. Envoyer ce qui attend
    if (store.outbox.isNotEmpty) {
      final sent = Map<String, Map<String, dynamic>>.from(
          store.outbox.map((k, v) => MapEntry(k, Map<String, dynamic>.from(v))));
      await r.commit(sent);
      store.acknowledge(sent);
    }
    // 2. Récupérer les changements des autres appareils
    for (final col in collections) {
      final since = store.cursors[col];
      String? sinceIso;
      if (since != null) {
        sinceIso = DateTime.parse(since).subtract(overlap).toUtc().toIso8601String();
      }
      final docs = await r.changedSince(col, sinceIso);
      DateTime? maxSeen = since == null ? null : DateTime.parse(since);
      for (final d in docs) {
        store.applyRemote(col, d.id, d.fields);
        final u = d.updatedAt == null ? null : DateTime.tryParse(d.updatedAt!);
        if (u != null && (maxSeen == null || u.isAfter(maxSeen))) maxSeen = u;
      }
      if (maxSeen != null) store.cursors[col] = maxSeen.toUtc().toIso8601String();
    }
    // 3. Premier démarrage : sections par défaut si aucun appareil ne les a encore créées.
    //    Seulement après avoir reçu les données du serveur (pas de doublon, pas de
    //    section supprimée ailleurs recréée). Les catégories du budget ne sont jamais
    //    créées par cette application.
    store.initialSyncDone = true;
    if (!store.hasSectionDocs && store.ensureDefaultSections()) {
      final sent = Map<String, Map<String, dynamic>>.from(store.outbox);
      await r.commit(sent);
      store.acknowledge(sent);
    }
  }

  @override
  void dispose() {
    stop();
    super.dispose();
  }
}
