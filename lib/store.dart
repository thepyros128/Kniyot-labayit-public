/// Données de la liste de courses, conservées sur l'appareil et synchronisées.
///
/// Tout est rangé dans le budget partagé budgets/main (mêmes règles Firestore
/// que l'application de budget, aucun réglage à changer) :
///   settings/shop_sec_*  type='shop_section' : name, icon, order,
///                        budgetCat (null = « קניות » ; '' = pas d'envoi ; sinon id
///                        d'une catégorie du budget), deleted
///   settings/shop_p_*    type='shop_product' : name, sectionId, qty, note, store,
///                        agorot (prix total, ou null), status ('list'|'done'),
///                        createdAt, boughtAt ('AAAA-MM-JJ'), budgetItemId, imageId, deleted
///   settings/shop_img_*  type='shop_image' : data (photo JPEG en base64, petite), deleted
///   settings/shop_h_*    historique des achats, type='shop_history' : productId, name,
///                        sectionId, store, agorot, date, imageId, createdAt, deleted
///                        (gardé même si le produit est remis dans la liste ou supprimé)
///   settings/store_*     liste des magasins partagée avec le budget :
///                        type='shop_store', name, order, deleted
///   items/shop_<produit>_<n>  achat envoyé dans le מחשבון du budget (un par achat) :
///                        ym, categoryId, day, note, agorot, deleted, source='courses', store
///                        (catégorie au nom du magasin si elle existe, sinon celle de la section)
/// Contrat partagé avec l'application de budget : voir FORMAT_PARTAGE.md.
/// Dans settings, le budget lit les documents 'tab' et 'labels' (les siens), la
/// liste des magasins (type 'shop_store', écrite par les deux applications) et le
/// champ store des 'shop_product' ; il ignore les autres types des courses. Les
/// collections categories et entries du budget sont seulement lues (sauf la
/// reprise d'un montant déjà saisi, voir [_prepareBudget]). Toute modification
/// d'un document garde ses autres champs ({...ancien, changement}).
/// Une suppression est un document marqué deleted=true, pour que les autres
/// appareils l'apprennent. Chaque modification locale attend dans la « file
/// d'envoi » (outbox) jusqu'à ce que le serveur l'ait reçue.
library;

import 'dart:convert';
import 'dart:typed_data';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';

import 'texts.dart';

const collections = ['settings', 'categories', 'entries', 'items'];

typedef Doc = Map<String, dynamic>;

String newId() {
  const chars = 'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789';
  final r = Random.secure();
  return List.generate(20, (_) => chars[r.nextInt(chars.length)]).join();
}

String isoDate(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// 'AAAA-MM-JJ' -> 'JJ/MM/AAAA'
String showDate(String? iso) {
  if (iso == null || iso.length < 10) return '';
  return '${iso.substring(8, 10)}/${iso.substring(5, 7)}/${iso.substring(0, 4)}';
}

class Section {
  final String id;
  final String name;
  final String icon;
  final int order;
  /// null = catégorie « קניות » du budget ; '' = pas d'envoi au budget.
  final String? budgetCat;
  const Section(this.id, this.name, this.icon, this.order, this.budgetCat);
}

class Product {
  final String id;
  final String name;
  final String sectionId;
  final String qty;
  final String note;
  final String store;
  final int? agorot;
  /// Dans la section « נקנו » (acheté).
  final bool bought;
  final String createdAt;
  final String? boughtAt;
  final String? imageId;
  const Product(this.id, this.name, this.sectionId, this.qty, this.note, this.store, this.agorot, this.bought,
      this.createdAt, this.boughtAt, this.imageId);
}

/// Catégorie de dépense du budget (lecture seule).
/// Un achat de l'historique.
class Purchase {
  final String id;
  final String productId;
  final String name;
  final String sectionId;
  final String store;
  final int? agorot;
  final String date;
  final String? imageId;
  const Purchase(this.id, this.productId, this.name, this.sectionId, this.store, this.agorot, this.date, this.imageId);
}

class BudgetCategory {
  final String id;
  final String name;
  const BudgetCategory(this.id, this.name);
}

/// Ce qu'on sait d'un produit déjà acheté : pour remplir automatiquement.
class Memory {
  final String name;
  final String sectionId;
  final String store;
  final int? agorot;
  final String? imageId;
  const Memory(this.name, this.sectionId, this.store, this.agorot, this.imageId);
}

class ShopStore extends ChangeNotifier {
  ShopStore({this.file, DateTime Function()? clock}) : _clock = clock ?? DateTime.now;

  /// Fichier de sauvegarde locale (null = en mémoire, pour les tests).
  final File? file;
  final DateTime Function() _clock;

  final Map<String, Map<String, Doc>> docs = {for (final c in collections) c: {}};
  /// Écritures locales pas encore confirmées par le serveur : "collection/id" -> document.
  final Map<String, Doc> outbox = {};
  /// Dernière date de modification serveur vue, par collection (ISO 8601).
  final Map<String, String> cursors = {};
  bool initialSyncDone = false;

  /// Préférences propres à cet appareil (jamais synchronisées) : thème, sections repliées…
  final Map<String, dynamic> local = {};

  /// Appelé après chaque modification locale (la synchro s'en sert).
  VoidCallback? onLocalWrite;

  // ------------------------------------------------------------ persistance
  Future<void> load() async {
    final f = file;
    if (f == null || !await f.exists()) return;
    try {
      final data = jsonDecode(await f.readAsString()) as Map<String, dynamic>;
      final d = data['docs'] as Map<String, dynamic>? ?? {};
      for (final c in collections) {
        final m = d[c] as Map<String, dynamic>? ?? {};
        docs[c] = m.map((k, v) => MapEntry(k, Map<String, dynamic>.from(v as Map)));
      }
      final o = data['outbox'] as Map<String, dynamic>? ?? {};
      outbox
        ..clear()
        ..addAll(o.map((k, v) => MapEntry(k, Map<String, dynamic>.from(v as Map))));
      final cur = data['cursors'] as Map<String, dynamic>? ?? {};
      cursors
        ..clear()
        ..addAll(cur.map((k, v) => MapEntry(k, v as String)));
      initialSyncDone = data['initialSyncDone'] as bool? ?? false;
      final loc = data['local'] as Map<String, dynamic>? ?? {};
      local
        ..clear()
        ..addAll(loc);
    } catch (_) {
      // Fichier illisible : on le garde de côté et on repart des données du serveur.
      try {
        await f.rename('${f.path}.illisible-${DateTime.now().millisecondsSinceEpoch}');
      } catch (_) {}
    }
    notifyListeners();
  }

  Future<void>? _saving;
  bool _saveAgain = false;

  Future<void> save() async {
    final f = file;
    if (f == null) return;
    if (_saving != null) {
      _saveAgain = true;
      return _saving;
    }
    _saving = () async {
      do {
        _saveAgain = false;
        final data = jsonEncode({
          'version': 1,
          'docs': docs,
          'outbox': outbox,
          'cursors': cursors,
          'initialSyncDone': initialSyncDone,
          'local': local,
        });
        await f.parent.create(recursive: true);
        final tmp = File('${f.path}.tmp');
        await tmp.writeAsString(data, flush: true);
        await tmp.rename(f.path);
      } while (_saveAgain);
    }();
    try {
      await _saving;
    } finally {
      _saving = null;
    }
  }

  /// Préférence locale (ex. thème) : enregistrée sur l'appareil seulement.
  void setLocal(String key, Object? value) {
    if (value == null) {
      local.remove(key);
    } else {
      local[key] = value;
    }
    notifyListeners();
    save();
  }

  // ------------------------------------------------------- écritures de base
  void _put(String col, String id, Doc fields, {bool notify = true}) {
    final doc = Map<String, dynamic>.from(fields)..remove('updatedAt');
    final previous = docs[col]![id];
    if (previous != null && previous['updatedAt'] != null) doc['updatedAt'] = previous['updatedAt'];
    docs[col]![id] = doc;
    final out = Map<String, dynamic>.from(fields)..remove('updatedAt');
    outbox['$col/$id'] = out;
    if (notify) _changed();
  }

  void _changed() {
    notifyListeners();
    save();
    onLocalWrite?.call();
  }

  /// Document reçu du serveur. Ignoré si une modification locale est en attente.
  void applyRemote(String col, String id, Doc fields) {
    if (outbox.containsKey('$col/$id')) return;
    docs[col]![id] = Map<String, dynamic>.from(fields);
  }

  /// Le serveur a reçu ces écritures : on les retire de la file, sauf si elles
  /// ont encore changé entre-temps.
  void acknowledge(Map<String, Doc> sent) {
    sent.forEach((path, doc) {
      if (mapEquals(outbox[path], doc)) outbox.remove(path);
    });
  }

  void afterSync() {
    notifyListeners();
    save();
  }

  Iterable<MapEntry<String, Doc>> _live(String col) =>
      docs[col]!.entries.where((e) => e.value['deleted'] != true);

  Iterable<MapEntry<String, Doc>> _settingsOfType(String type, {bool includeDeleted = false}) =>
      docs['settings']!.entries.where((e) => e.value['type'] == type && (includeDeleted || e.value['deleted'] != true));

  String _now() => _clock().toUtc().toIso8601String();

  // --------------------------------------------------------------- sections
  bool get hasSectionDocs => _settingsOfType('shop_section', includeDeleted: true).isNotEmpty;

  /// Sections de départ, seulement si aucun appareil n'en a jamais créé.
  bool ensureDefaultSections() {
    if (hasSectionDocs) return false;
    var i = 0;
    for (final (id, name, icon) in defaultSections) {
      _put('settings', id,
          {'type': 'shop_section', 'name': name, 'icon': icon, 'order': i++, 'budgetCat': null, 'deleted': false},
          notify: false);
    }
    _changed();
    return true;
  }

  List<Section> sections() {
    final list = [
      for (final e in _settingsOfType('shop_section'))
        Section(e.key, (e.value['name'] ?? '') as String, (e.value['icon'] ?? 'other') as String,
            (e.value['order'] as num?)?.toInt() ?? 0, e.value['budgetCat'] as String?)
    ];
    list.sort((a, b) {
      final c = a.order.compareTo(b.order);
      return c != 0 ? c : a.id.compareTo(b.id);
    });
    return list;
  }

  Section? sectionById(String id) {
    for (final s in sections()) {
      if (s.id == id) return s;
    }
    return null;
  }

  bool sectionNameExists(String name, {String? exceptId}) =>
      sections().any((s) => s.name == name.trim() && s.id != exceptId);

  String addSection(String name, {String icon = 'other'}) {
    final all = sections();
    final order = all.isEmpty ? 0 : all.map((s) => s.order).reduce(max) + 1;
    final id = 'shop_sec_${newId()}';
    _put('settings', id,
        {'type': 'shop_section', 'name': name.trim(), 'icon': icon, 'order': order, 'budgetCat': null, 'deleted': false});
    return id;
  }

  void _updateSettings(String id, Doc changes, {bool notify = true}) {
    final d = Map<String, dynamic>.from(docs['settings']![id] ?? {});
    d.addAll(changes);
    _put('settings', id, d, notify: notify);
  }

  void renameSection(String id, String name) => _updateSettings(id, {'name': name.trim()});
  void setSectionIcon(String id, String icon) => _updateSettings(id, {'icon': icon});

  /// null = « קניות » (par défaut), '' = pas d'envoi au budget, sinon id de catégorie.
  void setSectionBudgetCat(String id, String? categoryId) => _updateSettings(id, {'budgetCat': categoryId});

  /// Glisser-déposer : de la position [from] à [to].
  void reorderSection(int from, int to) {
    final list = sections();
    if (from < 0 || from >= list.length) return;
    to = to.clamp(0, list.length - 1);
    if (from == to) return;
    final ids = list.map((s) => s.id).toList();
    ids.insert(to, ids.removeAt(from));
    for (var k = 0; k < ids.length; k++) {
      if (list.firstWhere((s) => s.id == ids[k]).order != k) _updateSettings(ids[k], {'order': k}, notify: false);
    }
    _changed();
  }

  /// Supprime une section. Ses produits (liste et poubelle) vont dans [moveTo],
  /// ou sont supprimés si [moveTo] est null.
  void deleteSection(String id, {String? moveTo}) {
    for (final e in _settingsOfType('shop_product').toList()) {
      if (e.value['sectionId'] != id) continue;
      if (moveTo != null) {
        _updateSettings(e.key, {'sectionId': moveTo}, notify: false);
      } else {
        _updateSettings(e.key, {'deleted': true}, notify: false);
      }
    }
    _updateSettings(id, {'deleted': true}, notify: false);
    _changed();
  }

  int sectionCount(String sectionId) => products(sectionId).length;

  // --------------------------------------------------------------- produits
  Product _product(String id, Doc d) => Product(
        id,
        (d['name'] ?? '') as String,
        (d['sectionId'] ?? '') as String,
        (d['qty'] ?? '') as String,
        (d['note'] ?? '') as String,
        (d['store'] ?? '') as String,
        (d['agorot'] as num?)?.toInt(),
        d['status'] == 'done',
        (d['createdAt'] ?? '') as String,
        d['boughtAt'] as String?,
        d['imageId'] as String?,
      );

  Product? productById(String id) {
    final d = docs['settings']![id];
    if (d == null || d['type'] != 'shop_product' || d['deleted'] == true) return null;
    return _product(id, d);
  }

  /// Produits à acheter. Sans [sectionId] : toutes sections confondues.
  /// Un produit dont la section n'existe plus apparaît dans la première section.
  List<Product> products([String? sectionId]) {
    final secs = sections();
    final known = secs.map((s) => s.id).toSet();
    final first = secs.isEmpty ? null : secs.first.id;
    final list = <Product>[];
    for (final e in _settingsOfType('shop_product')) {
      if (e.value['status'] == 'done') continue;
      final p = _product(e.key, e.value);
      final sec = known.contains(p.sectionId) ? p.sectionId : first;
      if (sectionId == null || sec == sectionId) list.add(p);
    }
    list.sort((a, b) {
      final c = a.createdAt.compareTo(b.createdAt);
      return c != 0 ? c : a.id.compareTo(b.id);
    });
    return list;
  }

  int get toBuyCount => products().length;

  /// Section « נקנו » : produits achetés, les plus récents d'abord.
  List<Product> bought() {
    final list = [
      for (final e in _settingsOfType('shop_product'))
        if (e.value['status'] == 'done') _product(e.key, e.value)
    ];
    list.sort((a, b) {
      final c = (b.boughtAt ?? '').compareTo(a.boughtAt ?? '');
      return c != 0 ? c : b.id.compareTo(a.id);
    });
    return list;
  }



  String addProduct(String name, String sectionId,
      {String qty = '', String note = '', String store = '', int? agorot, String? imageId}) {
    final id = 'shop_p_${newId()}';
    _put('settings', id, {
      'type': 'shop_product',
      'name': name.trim(),
      'sectionId': sectionId,
      'qty': qty.trim(),
      'note': note.trim(),
      'store': store.trim(),
      'agorot': agorot,
      'status': 'list',
      'createdAt': _now(),
      'boughtAt': null,
      'budgetItemId': null,
      'imageId': imageId,
      'deleted': false,
    });
    return id;
  }

  /// Modifie un produit (dans la liste ou dans « נקנו »). Pour un produit déjà
  /// acheté, l'achat envoyé au budget est mis à jour aussi.
  void updateProduct(String id,
      {String? name, String? sectionId, String? qty, String? note, String? store, int? agorot, bool clearPrice = false,
      String? boughtAt}) {
    final d = docs['settings']![id];
    if (d == null) return;
    final ch = <String, dynamic>{
      if (name != null) 'name': name.trim(),
      if (sectionId != null) 'sectionId': sectionId,
      if (qty != null) 'qty': qty.trim(),
      if (note != null) 'note': note.trim(),
      if (store != null) 'store': store.trim(),
      if (agorot != null || clearPrice) 'agorot': clearPrice ? null : agorot,
      if (boughtAt != null && d['status'] == 'done') 'boughtAt': boughtAt,
    };
    _updateSettings(id, ch, notify: false);
    if (store != null) addStore(store, notify: false);
    if (d['status'] == 'done') {
      _syncBudgetItem(id);
      _syncHistory(id);
    }
    _changed();
  }

  /// Case cochée : le produit est acheté et passe dans « נקנו ». Avec un prix,
  /// l'achat est ajouté dans le budget (catégorie de la section, mois de l'achat).
  /// Avec [clearPrice] (et sans [agorot]) le prix prévu est effacé : achat sans prix.
  void markBought(String id, {String? store, int? agorot, String? date, bool clearPrice = false}) {
    final d = docs['settings']![id];
    if (d == null) return;
    _updateSettings(id, {
      'status': 'done',
      'boughtAt': date ?? isoDate(_clock()),
      'budgetItemId': null,
      'historyId': null,
      if (store != null) 'store': store.trim(),
      if (agorot != null || clearPrice) 'agorot': clearPrice ? null : agorot,
    }, notify: false);
    if (store != null) addStore(store, notify: false);
    _syncBudgetItem(id);
    _syncHistory(id);
    _changed();
  }

  /// Annule le coche qu'on vient de faire (bouton « ביטול ») : le produit revient
  /// dans la liste et l'achat est retiré du budget.
  void undoBought(String id) {
    final d = docs['settings']![id];
    if (d == null) return;
    _updateSettings(id, {'status': 'list', 'boughtAt': null}, notify: false);
    _syncBudgetItem(id);
    _syncHistory(id);
    _changed();
  }

  /// Remet un produit acheté dans la liste, pour le racheter (courses qui
  /// reviennent). La dépense déjà envoyée au budget y reste, l'achat reste dans
  /// l'historique. Il revient vierge : magasin, prix, quantité et note effacés ;
  /// le nom, la section et la photo sont gardés.
  void restore(String id) {
    final d = docs['settings']![id];
    if (d == null) return;
    // Revient vierge (sans magasin, prix, quantité ni note) : seuls le nom, la
    // section et la photo sont gardés.
    // L'achat reste dans le budget et dans l'historique.
    _updateSettings(id, {'status': 'list', 'boughtAt': null, 'budgetItemId': null, 'historyId': null,
      'store': '', 'agorot': null, 'qty': '', 'note': '', 'createdAt': _now()});
  }

  /// Supprime définitivement un produit de la liste ou de « נקנו ».
  /// Une dépense déjà envoyée au budget y reste (l'argent a bien été dépensé).
  void deleteProduct(String id) {
    if (docs['settings']![id] == null) return;
    _updateSettings(id, {'deleted': true});
  }

  /// Annule une suppression (bouton « ביטול »).
  void undelete(List<String> ids) {
    for (final id in ids) {
      if (docs['settings']![id] != null) _updateSettings(id, {'deleted': false}, notify: false);
    }
    _changed();
  }

  // ------------------------------------------------------------- historique
  /// Met la ligne d'historique du produit en accord avec son achat en cours :
  /// créée au coche, mise à jour si l'achat est modifié, retirée par « ביטול ».
  void _syncHistory(String productId) {
    final d = docs['settings']![productId];
    if (d == null) return;
    var hid = d['historyId'] as String?;
    final date = d['boughtAt'] as String?;
    if (d['status'] != 'done' || date == null) {
      if (hid != null) {
        final h = docs['settings']![hid];
        if (h != null && h['deleted'] != true) _put('settings', hid, {...h, 'deleted': true}, notify: false);
        _updateSettings(productId, {'historyId': null}, notify: false);
      }
      return;
    }
    final previous = hid == null ? null : docs['settings']![hid];
    if (hid == null) {
      hid = 'shop_h_${newId()}';
      _updateSettings(productId, {'historyId': hid}, notify: false);
    }
    _put('settings', hid, {
      'type': 'shop_history',
      'productId': productId,
      'name': ((d['name'] ?? '') as String).trim(),
      'sectionId': d['sectionId'],
      'store': ((d['store'] ?? '') as String).trim(),
      'agorot': (d['agorot'] as num?)?.toInt(),
      'date': date,
      'imageId': d['imageId'],
      'createdAt': previous?['createdAt'] ?? _now(),
      'deleted': false,
    }, notify: false);
  }

  /// Historique des achats, du plus récent au plus ancien.
  List<Purchase> history() {
    final list = <(String, Purchase)>[];
    for (final e in _settingsOfType('shop_history')) {
      final d = e.value;
      list.add(((d['createdAt'] ?? '') as String, Purchase(
        e.key,
        (d['productId'] ?? '') as String,
        (d['name'] ?? '') as String,
        (d['sectionId'] ?? '') as String,
        (d['store'] ?? '') as String,
        (d['agorot'] as num?)?.toInt(),
        (d['date'] ?? '') as String,
        d['imageId'] as String?,
      )));
    }
    list.sort((a, b) {
      final c = b.$2.date.compareTo(a.$2.date);
      return c != 0 ? c : b.$1.compareTo(a.$1);
    });
    return list.map((x) => x.$2).toList();
  }

  /// Total dépensé d'après l'historique pour un mois ('AAAA-MM').
  int historyTotal(String ym) =>
      history().where((p) => p.date.startsWith(ym)).fold(0, (s, p) => s + (p.agorot ?? 0));

  /// Retire une ligne de l'historique (le budget n'est pas touché). Annulable avec [undelete].
  void deleteHistory(String id) {
    final d = docs['settings']![id];
    if (d == null || d['type'] != 'shop_history') return;
    _updateSettings(id, {'deleted': true});
  }

  // ----------------------------------------------------------------- photos
  final Map<String, Uint8List> _imageCache = {};

  /// Photo d'un produit (null si aucune ou pas encore reçue).
  Uint8List? imageBytes(String? imageId) {
    if (imageId == null) return null;
    final d = docs['settings']![imageId];
    if (d == null || d['deleted'] == true) return null;
    final data = (d['data'] ?? '') as String;
    if (data.isEmpty) return null;
    final key = '$imageId:${data.length}';
    return _imageCache[key] ??= base64Decode(data);
  }

  /// Ajoute une photo (déjà réduite, JPEG) et renvoie son identifiant.
  String addImage(Uint8List jpeg) {
    final id = 'shop_img_${newId()}';
    _put('settings', id, {'type': 'shop_image', 'data': base64Encode(jpeg), 'deleted': false}, notify: false);
    return id;
  }

  /// Change (ou retire, avec null) la photo d'un produit. L'ancienne photo est
  /// effacée si plus aucun produit ne s'en sert.
  void setProductImage(String productId, Uint8List? jpeg) {
    final d = docs['settings']![productId];
    if (d == null) return;
    final old = d['imageId'] as String?;
    final newImg = jpeg == null ? null : addImage(jpeg);
    _updateSettings(productId, {'imageId': newImg}, notify: false);
    if (old != null) _dropImageIfUnused(old);
    _changed();
  }

  /// Utilise pour ce produit une photo existante (ex. celle d'un produit du même nom).
  void useImage(String productId, String? imageId) {
    final d = docs['settings']![productId];
    if (d == null) return;
    final old = d['imageId'] as String?;
    if (old == imageId) return;
    _updateSettings(productId, {'imageId': imageId}, notify: false);
    if (old != null) _dropImageIfUnused(old);
    _changed();
  }

  void _dropImageIfUnused(String imageId) {
    final used = _settingsOfType('shop_product').any((e) => e.value['imageId'] == imageId);
    final img = docs['settings']![imageId];
    if (!used && img != null && img['deleted'] != true) {
      _put('settings', imageId, {...img, 'type': 'shop_image', 'data': '', 'deleted': true}, notify: false);
    }
  }

  // -------------------------------------------------- mémoire des produits
  /// Dernières informations connues pour chaque nom de produit (y compris les
  /// produits supprimés de la poubelle), pour proposer section, magasin et prix.
  Map<String, Memory> memories() {
    final out = <String, (String, Memory)>{};
    for (final e in _settingsOfType('shop_product', includeDeleted: true)) {
      final p = _product(e.key, e.value);
      final key = p.name.trim();
      if (key.isEmpty) continue;
      final day = p.boughtAt ?? (p.createdAt.length >= 10 ? p.createdAt.substring(0, 10) : '');
      final when = '$day ${p.createdAt}';
      final prev = out[key];
      if (prev == null || when.compareTo(prev.$1) > 0) {
        out[key] = (when, Memory(key, p.sectionId, p.store, p.agorot, p.imageId));
      }
    }
    return out.map((k, v) => MapEntry(k, v.$2));
  }

  Memory? memoryFor(String name) => memories()[name.trim()];

  /// Liste des magasins partagée avec le budget (dans l'ordre choisi, sans doublon).
  List<String> savedStores() {
    final list = [
      for (final e in docs['settings']!.entries)
        if (e.value['type'] == 'shop_store' && e.value['deleted'] != true)
          ((e.value['order'] as num?)?.toInt() ?? 0, e.key, ((e.value['name'] ?? '') as String).trim())
    ]..sort((a, b) => a.$1 != b.$1 ? a.$1.compareTo(b.$1) : a.$2.compareTo(b.$2));
    final seen = <String>{};
    return [for (final (_, _, n) in list) if (n.isNotEmpty && seen.add(n)) n];
  }

  bool _storeSaved(String name) => docs['settings']!.values.any((d) =>
      d['type'] == 'shop_store' && d['deleted'] != true && ((d['name'] ?? '') as String).trim() == name);

  /// Ajoute un magasin tapé par l'utilisateur à la liste partagée (sans doublon).
  /// Renvoie false s'il y était déjà (ou si le nom est vide).
  bool addStore(String name, {bool notify = true}) {
    final n = name.trim();
    if (n.isEmpty || _storeSaved(n)) return false;
    _put('settings', 'store_${newId()}', {'type': 'shop_store', 'name': n, 'order': savedStores().length,
      'deleted': false}, notify: notify);
    return true;
  }

  /// Magasins retirés de la liste partagée (dans le budget ou ici) : ils ne sont
  /// plus proposés, même s'ils ont servi pour des achats passés.
  Set<String> _removedStores(Set<String> saved) => {
        for (final d in docs['settings']!.values)
          if (d['type'] == 'shop_store' && d['deleted'] == true) ((d['name'] ?? '') as String).trim()
      }..removeAll(saved);

  /// Magasins proposés : d'abord la liste partagée (dans son ordre), puis les
  /// autres magasins déjà utilisés (produits, et champ « store » des achats du
  /// budget non supprimés), du plus utilisé au moins utilisé, sauf ceux qui ont
  /// été retirés de la liste. Noms comparés sans les espaces du début et de la
  /// fin, sans doublon.
  List<String> stores() {
    final saved = savedStores();
    final known = {...saved, ..._removedStores(saved.toSet())};
    final count = <String, int>{};
    void take(Object? value) {
      if (value is! String) return;
      final s = value.trim();
      if (s.isNotEmpty && !known.contains(s)) count[s] = (count[s] ?? 0) + 1;
    }

    for (final e in _settingsOfType('shop_product', includeDeleted: true)) {
      take(e.value['store']);
    }
    for (final e in _live('items')) {
      take(e.value['store']);
    }
    final others = count.keys.toList()
      ..sort((a, b) {
        final c = count[b]!.compareTo(count[a]!);
        return c != 0 ? c : a.compareTo(b);
      });
    return [...saved, ...others];
  }

  // ------------------------------------------------------ lien avec le budget
  /// Catégories de dépenses du budget (sans les catégories archivées).
  List<BudgetCategory> budgetCategories() {
    final list = <(int, BudgetCategory)>[];
    for (final e in _live('categories')) {
      if (e.value['kind'] != 'expense' || e.value['archived'] == true) continue;
      list.add(((e.value['order'] as num?)?.toInt() ?? 0, BudgetCategory(e.key, (e.value['name'] ?? '') as String)));
    }
    list.sort((a, b) => a.$1.compareTo(b.$1));
    return list.map((x) => x.$2).toList();
  }

  /// La catégorie « קניות » du budget (par son nom, sinon son identifiant d'origine).
  BudgetCategory? get shoppingCategory {
    final live = {for (final e in _live('categories')) e.key: e.value};
    for (final e in live.entries) {
      if (e.value['kind'] == 'expense' && ((e.value['name'] ?? '') as String).trim() == budgetShoppingName) {
        return BudgetCategory(e.key, budgetShoppingName);
      }
    }
    final d = live[budgetShoppingDefaultId];
    if (d != null) return BudgetCategory(budgetShoppingDefaultId, (d['name'] ?? '') as String);
    return null;
  }

  /// Catégorie du budget qui reçoit les achats de cette section (null = aucune).
  BudgetCategory? budgetCategoryFor(String sectionId) {
    final s = sectionById(sectionId);
    final wanted = s?.budgetCat;
    if (wanted == '') return null;
    if (wanted != null) {
      final d = docs['categories']![wanted];
      if (d != null && d['deleted'] != true) return BudgetCategory(wanted, (d['name'] ?? '') as String);
    }
    return shoppingCategory;
  }

  /// Catégorie de dépense du budget qui porte le nom du magasin (ex. « אושר עד »).
  BudgetCategory? storeCategory(String store) {
    final name = store.trim();
    if (name.isEmpty) return null;
    for (final e in _live('categories')) {
      if (e.value['kind'] == 'expense' && ((e.value['name'] ?? '') as String).trim() == name) {
        return BudgetCategory(e.key, name);
      }
    }
    return null;
  }

  /// Où ira un achat : la catégorie du budget au nom du magasin si elle existe,
  /// sinon celle de la section (null = pas d'envoi au budget).
  BudgetCategory? budgetCategoryForPurchase(String sectionId, String store) {
    final s = sectionById(sectionId);
    if (s?.budgetCat == '') return null;
    return storeCategory(store) ?? budgetCategoryFor(sectionId);
  }

  /// Identifiant de l'achat envoyé au budget pour ce produit (null = aucun).
  String? budgetItemOf(String productId) => docs['settings']![productId]?['budgetItemId'] as String?;

  /// Montant de l'achat tel qu'il est dans le budget (null s'il n'y est pas).
  int? budgetAmountOf(String productId) {
    final iid = budgetItemOf(productId);
    if (iid == null) return null;
    final d = docs['items']![iid];
    if (d == null || d['deleted'] == true) return null;
    return (d['agorot'] as num?)?.toInt();
  }

  String? budgetCategoryNameOf(String productId) {
    final iid = budgetItemOf(productId);
    if (iid == null) return null;
    final d = docs['items']![iid];
    if (d == null || d['deleted'] == true) return null;
    final c = docs['categories']![d['categoryId']];
    return c == null ? null : (c['name'] ?? '') as String;
  }

  /// Met l'achat du budget en accord avec le produit : présent (produit acheté,
  /// avec un prix, section reliée au budget) ou retiré.
  void _syncBudgetItem(String productId) {
    final d = docs['settings']![productId];
    if (d == null) return;
    var itemId = d['budgetItemId'] as String?;
    final existing = itemId == null ? null : docs['items']![itemId];
    final agorot = (d['agorot'] as num?)?.toInt();
    final date = d['boughtAt'] as String?;
    final cat = budgetCategoryForPurchase((d['sectionId'] ?? '') as String, (d['store'] ?? '') as String);
    if (d['deleted'] == true || d['status'] != 'done' || agorot == null || agorot <= 0 || cat == null ||
        date == null || date.length < 10) {
      if (itemId != null) {
        if (existing != null && existing['deleted'] != true) {
          _put('items', itemId, {...existing, 'deleted': true}, notify: false);
        }
        _updateSettings(productId, {'budgetItemId': null}, notify: false);
      }
      return;
    }
    if (itemId == null) {
      // Un nouvel achat à chaque fois : les achats précédents du même produit restent.
      itemId = 'shop_${productId}_${newId().substring(0, 8)}';
      _updateSettings(productId, {'budgetItemId': itemId}, notify: false);
    }
    final ym = date.substring(0, 7);
    final day = int.tryParse(date.substring(8, 10));
    final name = ((d['name'] ?? '') as String).trim();
    final store = ((d['store'] ?? '') as String).trim();
    final note = store.isEmpty ? name : '$name – $store';
    _prepareBudget(ym, cat.id);
    final current = docs['items']![itemId];
    _put('items', itemId, {
      ...?current,
      'ym': ym,
      'categoryId': cat.id,
      'day': day,
      'note': note,
      'agorot': agorot,
      'deleted': false,
      'source': 'courses',
      'store': store,
    }, notify: false);
  }

  /// Comme à l'ouverture du מחשבון du budget : un montant déjà saisi à la main
  /// dans la case devient la première ligne, pour ne pas le perdre quand les
  /// achats remplacent la case.
  void _prepareBudget(String ym, String categoryId) {
    final hasItems = _live('items').any((e) => e.value['ym'] == ym && e.value['categoryId'] == categoryId);
    if (hasItems) return;
    final entryId = '${ym}_$categoryId';
    final entry = docs['entries']![entryId];
    if (entry == null || entry['deleted'] == true) return;
    final amount = (entry['agorot'] as num?)?.toInt();
    if (amount == null) return;
    _put('items', newId(), {'ym': ym, 'categoryId': categoryId, 'day': null, 'note': t('b_previous'),
      'agorot': amount, 'deleted': false}, notify: false);
    _put('entries', entryId, {...entry, 'ym': ym, 'categoryId': categoryId, 'agorot': null, 'deleted': false},
        notify: false);
  }

  /// Total envoyé au budget pour un mois ('AAAA-MM'), toutes sections confondues.
  int budgetTotal(String ym) => _live('items')
      .where((e) => e.value['source'] == 'courses' && e.value['ym'] == ym)
      .fold(0, (s, e) => s + ((e.value['agorot'] as num?)?.toInt() ?? 0));
}
