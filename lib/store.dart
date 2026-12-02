/// Shopping-list data, kept on the device and synchronised.
///
/// Everything is stored in the shared budget budgets/main (same Firestore rules
/// as the budget app, nothing to change):
///   settings/shop_sec_*  type='shop_section' : name, icon, order,
///                        budgetCat (null = "קניות" ; '' = do not send ; otherwise the id
///                        of a budget category), deleted
///   settings/shop_p_*    type='shop_product' : name, sectionId, qty, note, store,
///                        agorot (total price, or null), status ('list'|'done'),
///                        createdAt, boughtAt ('YYYY-MM-DD'), budgetItemId, imageId, deleted
///   settings/shop_img_*  type='shop_image' : data (JPEG photo in base64, small), deleted
///   settings/shop_h_*    purchase history, type='shop_history' : productId, name,
///                        sectionId, store, agorot, date, imageId, createdAt, deleted
///                        (kept even if the product is put back in the list or deleted)
///   settings/shop_rcpt_* receipt read from a photo, type='shop_receipt' : store, date,
///                        total (agorot, as printed), created / matched (product ids),
///                        budgetItems (budget category -> purchase id), createdAt, deleted
///   items/shop_rcpt<id>_<n> one budget line per receipt and per budget category
///                        (same fields as the other shopping purchases ; note 'קבלה – store')
///   settings/store_*     list of stores shared with the budget :
///                        type='shop_store', name, order, deleted
///   items/shop_<product>_<n>  purchase sent to the budget's calculator (one per purchase) :
///                        ym, categoryId, day, note, agorot, deleted, source='courses', store
///                        (category named after the store if it exists, otherwise the section's)
/// Contract shared with the budget app: see SHARED_FORMAT.md.
/// In settings, the budget reads the 'tab' and 'labels' documents (its own), the
/// list of stores (type 'shop_store', written by both apps) and the
/// store field of 'shop_product'; it ignores the other shopping types. The
/// budget's categories and entries collections are only read (except for
/// carrying over an amount already entered, see [_prepareBudget]). Any change
/// to a document keeps its other fields ({...old, change}).
/// A deletion is a document marked deleted=true, so that the other
/// devices learn about it. Every local change waits in the "outbox"
/// until the server has received it.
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

/// 'YYYY-MM-DD' -> 'DD/MM/YYYY'
String showDate(String? iso) {
  if (iso == null || iso.length < 10) return '';
  return '${iso.substring(8, 10)}/${iso.substring(5, 7)}/${iso.substring(0, 4)}';
}

class Section {
  final String id;
  final String name;
  final String icon;
  final int order;
  /// null = the budget's "קניות" category ; '' = do not send to the budget.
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
  /// In the "נקנו" (bought) section.
  final bool bought;
  final String createdAt;
  final String? boughtAt;
  final String? imageId;
  const Product(this.id, this.name, this.sectionId, this.qty, this.note, this.store, this.agorot, this.bought,
      this.createdAt, this.boughtAt, this.imageId);
}

/// Budget expense category (read-only).
/// A line of a receipt read from a photo, after verification by the user.
class ReceiptLine {
  final String name;
  final String sectionId;
  final int? agorot;
  final String qty;
  /// Product of the "to buy" list that matches this line (checked off automatically).
  final String? listProductId;
  const ReceiptLine(this.name, this.sectionId, this.agorot, {this.qty = '', this.listProductId});
}

/// A purchase in the history.
class Purchase {
  final String id;
  final String productId;
  final String name;
  final String sectionId;
  final String store;
  final int? agorot;
  final String date;
  final String? imageId;
  /// Original receipt (photo), otherwise null.
  final String? receiptId;
  const Purchase(this.id, this.productId, this.name, this.sectionId, this.store, this.agorot, this.date, this.imageId,
      [this.receiptId]);
}

class BudgetCategory {
  final String id;
  final String name;
  const BudgetCategory(this.id, this.name);
}

/// What is known about a product already bought: used for automatic filling.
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

  /// Local backup file (null = in memory, for the tests).
  final File? file;
  final DateTime Function() _clock;

  final Map<String, Map<String, Doc>> docs = {for (final c in collections) c: {}};
  /// Local writes not yet confirmed by the server: "collection/id" -> document.
  final Map<String, Doc> outbox = {};
  /// Last server modification date seen, per collection (ISO 8601).
  final Map<String, String> cursors = {};
  bool initialSyncDone = false;

  /// Preferences specific to this device (never synchronised): theme, collapsed sections...
  final Map<String, dynamic> local = {};

  /// Called after every local change (the sync uses it).
  VoidCallback? onLocalWrite;

  // ------------------------------------------------------------ persistence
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
      // Unreadable file: keep it aside and start again from the server data.
      try {
        await f.rename('${f.path}.unreadable-${DateTime.now().millisecondsSinceEpoch}');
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

  /// Local preference (e.g. theme): saved on the device only.
  void setLocal(String key, Object? value) {
    if (value == null) {
      local.remove(key);
    } else {
      local[key] = value;
    }
    notifyListeners();
    save();
  }

  // ------------------------------------------------------- basic writes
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

  /// Document received from the server. Ignored if a local change is pending.
  void applyRemote(String col, String id, Doc fields) {
    if (outbox.containsKey('$col/$id')) return;
    docs[col]![id] = Map<String, dynamic>.from(fields);
  }

  /// The server received these writes: remove them from the queue, unless they
  /// changed again in the meantime.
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

  /// Starting sections, only if no device has ever created any.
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

  /// null = "קניות" (default), '' = do not send to the budget, otherwise a category id.
  void setSectionBudgetCat(String id, String? categoryId) => _updateSettings(id, {'budgetCat': categoryId});

  /// Drag and drop: from position [from] to [to].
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

  /// Deletes a section. Its products (list and trash) go to [moveTo],
  /// or are deleted if [moveTo] is null.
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

  // --------------------------------------------------------------- products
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

  /// Products to buy. Without [sectionId]: all sections together.
  /// A product whose section no longer exists appears in the first section.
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

  /// "נקנו" section: products bought, most recent first.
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

  /// Edits a product (in the list or in "נקנו"). For a product already
  /// bought, the purchase sent to the budget is updated too.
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
      final rid = d['receiptId'] as String?;
      if (rid != null) _syncReceiptBudget(rid);
    }
    _changed();
  }

  /// Checkbox ticked: the product is bought and moves to "נקנו". With a price,
  /// the purchase is added to the budget (section's category, month of the purchase).
  /// With [clearPrice] (and without [agorot]) the planned price is cleared: purchase without a price.
  void markBought(String id, {String? store, int? agorot, String? date, bool clearPrice = false}) {
    final d = docs['settings']![id];
    if (d == null) return;
    _updateSettings(id, {
      'status': 'done',
      'boughtAt': date ?? isoDate(_clock()),
      'budgetItemId': null,
      'historyId': null,
      'receiptId': null,
      if (store != null) 'store': store.trim(),
      if (agorot != null || clearPrice) 'agorot': clearPrice ? null : agorot,
    }, notify: false);
    if (store != null) addStore(store, notify: false);
    _syncBudgetItem(id);
    _syncHistory(id);
    _changed();
  }

  /// Cancels the check-off just made ("ביטול" button): the product returns
  /// to the list and the purchase is removed from the budget.
  void undoBought(String id) {
    final d = docs['settings']![id];
    if (d == null) return;
    final rid = d['receiptId'] as String?;
    _updateSettings(id, {'status': 'list', 'boughtAt': null}, notify: false);
    _syncBudgetItem(id);
    _syncHistory(id);
    if (rid != null) {
      _updateSettings(id, {'receiptId': null}, notify: false);
      _syncReceiptBudget(rid);
    }
    _changed();
  }

  /// Puts a bought product back in the list, to buy it again (recurring
  /// shopping). The expense already sent to the budget stays there, the purchase stays in
  /// the history. It comes back blank: store, price, quantity and note cleared;
  /// the name, section and photo are kept.
  void restore(String id) {
    final d = docs['settings']![id];
    if (d == null) return;
    // Comes back blank (no store, price, quantity or note): only the name, section
    // and photo are kept.
    // The purchase stays in the budget and in the history.
    _updateSettings(id, {'status': 'list', 'boughtAt': null, 'budgetItemId': null, 'historyId': null,
      'receiptId': null, 'store': '', 'agorot': null, 'qty': '', 'note': '', 'createdAt': _now()});
  }

  /// Permanently deletes a product from the list or from "נקנו".
  /// An expense already sent to the budget stays there (the money was indeed spent).
  void deleteProduct(String id) {
    if (docs['settings']![id] == null) return;
    _updateSettings(id, {'deleted': true});
  }

  /// Undoes a deletion ("ביטול" button).
  void undelete(List<String> ids) {
    for (final id in ids) {
      if (docs['settings']![id] != null) _updateSettings(id, {'deleted': false}, notify: false);
    }
    _changed();
  }

  // ------------------------------------------------------------- history
  /// Brings the product's history line in line with its current purchase:
  /// created on check-off, updated if the purchase is edited, removed by "ביטול".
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
      ...?previous,
      'type': 'shop_history',
      'receiptId': d['receiptId'],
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

  /// Purchase history, from most recent to oldest.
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
        d['receiptId'] as String?,
      )));
    }
    list.sort((a, b) {
      final c = b.$2.date.compareTo(a.$2.date);
      return c != 0 ? c : b.$1.compareTo(a.$1);
    });
    return list.map((x) => x.$2).toList();
  }

  /// Total spent according to the history for a month ('YYYY-MM').
  int historyTotal(String ym) =>
      history().where((p) => p.date.startsWith(ym)).fold(0, (s, p) => s + (p.agorot ?? 0));

  /// Removes a line from the history (the budget is not touched). Can be undone with [undelete].
  void deleteHistory(String id) {
    final d = docs['settings']![id];
    if (d == null || d['type'] != 'shop_history') return;
    _updateSettings(id, {'deleted': true});
  }

  // ------------------------------------------------------- receipts (photo)
  /// Saves a receipt read from a photo and verified: each line becomes a purchased
  /// product ("נקנו" and "היסטוריה") — a matching product from the list is
  /// checked off instead of creating a new one — and the budget receives a single line per
  /// budget category (usually just one: "קניות"), under the store.
  /// Returns the receipt id (for [undoReceipt]).
  String addReceipt({required String store, required String date, int? total, required List<ReceiptLine> lines}) {
    final rid = 'shop_rcpt_${newId()}';
    final shop = store.trim();
    final created = <String>[];
    final matched = <String>[];
    final now = _now();
    for (final l in lines) {
      final name = l.name.trim();
      if (name.isEmpty) continue;
      final lp = l.listProductId;
      final existing = lp == null ? null : docs['settings']![lp];
      final String pid;
      if (existing != null && existing['type'] == 'shop_product' && existing['deleted'] != true &&
          existing['status'] != 'done' && !matched.contains(lp)) {
        pid = lp!;
        matched.add(pid);
        _updateSettings(pid, {
          'status': 'done',
          'sectionId': l.sectionId,
          'boughtAt': date,
          'store': shop,
          'agorot': l.agorot,
          if (l.qty.trim().isNotEmpty) 'qty': l.qty.trim(),
          'budgetItemId': null,
          'historyId': null,
          'receiptId': rid,
        }, notify: false);
      } else {
        pid = 'shop_p_${newId()}';
        created.add(pid);
        final mem = memoryFor(name);
        final img = mem?.imageId;
        _put('settings', pid, {
          'type': 'shop_product',
          'name': name,
          'sectionId': l.sectionId,
          'qty': l.qty.trim(),
          'note': '',
          'store': shop,
          'agorot': l.agorot,
          'status': 'done',
          'createdAt': now,
          'boughtAt': date,
          'budgetItemId': null,
          'historyId': null,
          'imageId': img != null && imageBytes(img) != null ? img : null,
          'receiptId': rid,
          'deleted': false,
        }, notify: false);
      }
      _syncHistory(pid);
    }
    _put('settings', rid, {
      'type': 'shop_receipt',
      'store': shop,
      'date': date,
      'total': total,
      'created': created,
      'matched': matched,
      'budgetItems': <String, dynamic>{},
      'createdAt': now,
      'deleted': false,
    }, notify: false);
    addStore(shop, notify: false);
    _syncReceiptBudget(rid);
    _changed();
    return rid;
  }

  /// Undoes a receipt that was just saved (reading error, wrong receipt):
  /// the created products are deleted, those from the list go back to it, the history
  /// and budget lines are removed.
  void undoReceipt(String rid) {
    final r = docs['settings']![rid];
    if (r == null || r['type'] != 'shop_receipt' || r['deleted'] == true) return;
    for (final pid in List<String>.from((r['matched'] as List?) ?? const [])) {
      final d = docs['settings']![pid];
      if (d == null || d['receiptId'] != rid) continue;
      _updateSettings(pid, {'status': 'list', 'boughtAt': null, 'store': '', 'agorot': null}, notify: false);
      _syncHistory(pid);
      _updateSettings(pid, {'receiptId': null}, notify: false);
    }
    for (final pid in List<String>.from((r['created'] as List?) ?? const [])) {
      final d = docs['settings']![pid];
      if (d == null) continue;
      final hid = d['historyId'] as String?;
      if (hid != null && docs['settings']![hid] != null) _updateSettings(hid, {'deleted': true}, notify: false);
      _updateSettings(pid, {'deleted': true}, notify: false);
    }
    for (final e in _settingsOfType('shop_history').toList()) {
      if (e.value['receiptId'] == rid) _updateSettings(e.key, {'deleted': true}, notify: false);
    }
    _updateSettings(rid, {'deleted': true}, notify: false);
    _syncReceiptBudget(rid);
    _changed();
  }

  /// Budget lines of a receipt: total of the receipt's purchases (history), per
  /// budget category. A category with nothing left is marked deleted.
  void _syncReceiptBudget(String rid) {
    final r = docs['settings']![rid];
    if (r == null) return;
    final store = ((r['store'] ?? '') as String).trim();
    final date = (r['date'] ?? '') as String;
    final sums = <String, int>{};
    if (r['deleted'] != true && date.length >= 10) {
      for (final e in _settingsOfType('shop_history')) {
        final h = e.value;
        if (h['receiptId'] != rid) continue;
        final a = (h['agorot'] as num?)?.toInt() ?? 0;
        final cat = budgetCategoryForPurchase((h['sectionId'] ?? '') as String, store);
        if (cat == null || a == 0) continue;
        sums[cat.id] = (sums[cat.id] ?? 0) + a;
      }
    }
    final ids = Map<String, dynamic>.from((r['budgetItems'] as Map?) ?? const {});
    final changedIds = <String, dynamic>{...ids};
    // categories that have no purchase left
    for (final entry in ids.entries) {
      if (sums.containsKey(entry.key) && sums[entry.key]! > 0) continue;
      final itemId = entry.value as String;
      final it = docs['items']![itemId];
      if (it != null && it['deleted'] != true) _put('items', itemId, {...it, 'deleted': true}, notify: false);
    }
    final ym = date.length >= 7 ? date.substring(0, 7) : '';
    final day = date.length >= 10 ? int.tryParse(date.substring(8, 10)) : null;
    var n = ids.length;
    for (final entry in sums.entries) {
      if (entry.value <= 0) continue;
      var itemId = ids[entry.key] as String?;
      if (itemId == null) {
        n++;
        itemId = 'shop_rcpt${rid.substring('shop_rcpt_'.length)}_$n';
        changedIds[entry.key] = itemId;
      }
      final current = docs['items']![itemId];
      if (current == null || current['deleted'] == true) _prepareBudget(ym, entry.key);
      _put('items', itemId, {
        ...?current,
        'ym': ym,
        'categoryId': entry.key,
        'day': day,
        'note': store.isEmpty ? 'קבלה' : 'קבלה – $store',
        'agorot': entry.value,
        'deleted': false,
        'source': 'courses',
        'store': store,
      }, notify: false);
    }
    if (changedIds.length != ids.length) _updateSettings(rid, {'budgetItems': changedIds}, notify: false);
  }

  /// Total sent to the budget for a receipt.
  int receiptBudgetTotal(String rid) {
    final r = docs['settings']![rid];
    if (r == null) return 0;
    var sum = 0;
    for (final v in ((r['budgetItems'] as Map?) ?? const {}).values) {
      final it = docs['items']![v];
      if (it != null && it['deleted'] != true) sum += (it['agorot'] as num?)?.toInt() ?? 0;
    }
    return sum;
  }

  // ----------------------------------------------------------------- photos
  final Map<String, Uint8List> _imageCache = {};

  /// Photo of a product (null if none or not yet received).
  Uint8List? imageBytes(String? imageId) {
    if (imageId == null) return null;
    final d = docs['settings']![imageId];
    if (d == null || d['deleted'] == true) return null;
    final data = (d['data'] ?? '') as String;
    if (data.isEmpty) return null;
    final key = '$imageId:${data.length}';
    return _imageCache[key] ??= base64Decode(data);
  }

  /// Adds a photo (already downscaled, JPEG) and returns its id.
  String addImage(Uint8List jpeg) {
    final id = 'shop_img_${newId()}';
    _put('settings', id, {'type': 'shop_image', 'data': base64Encode(jpeg), 'deleted': false}, notify: false);
    return id;
  }

  /// Changes (or removes, with null) a product's photo. The old photo is
  /// deleted if no product uses it any more.
  void setProductImage(String productId, Uint8List? jpeg) {
    final d = docs['settings']![productId];
    if (d == null) return;
    final old = d['imageId'] as String?;
    final newImg = jpeg == null ? null : addImage(jpeg);
    _updateSettings(productId, {'imageId': newImg}, notify: false);
    if (old != null) _dropImageIfUnused(old);
    _changed();
  }

  /// Uses an existing photo for this product (e.g. that of a product with the same name).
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

  // -------------------------------------------------- product memory
  /// Latest known information for each product name (including products
  /// deleted from the trash), to suggest section, store and price.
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

  /// List of stores shared with the budget (in the chosen order, without duplicates).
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

  /// Adds a store typed by the user to the shared list (without duplicates).
  /// Returns false if it was already there (or if the name is empty).
  bool addStore(String name, {bool notify = true}) {
    final n = name.trim();
    if (n.isEmpty || _storeSaved(n)) return false;
    _put('settings', 'store_${newId()}', {'type': 'shop_store', 'name': n, 'order': savedStores().length,
      'deleted': false}, notify: notify);
    return true;
  }

  /// Stores removed from the shared list (in the budget or here): they are no
  /// longer suggested, even if they were used for past purchases.
  Set<String> _removedStores(Set<String> saved) => {
        for (final d in docs['settings']!.values)
          if (d['type'] == 'shop_store' && d['deleted'] == true) ((d['name'] ?? '') as String).trim()
      }..removeAll(saved);

  /// Suggested stores: first the shared list (in its order), then the
  /// other stores already used (products, and the "store" field of the non-deleted
  /// budget purchases), from most to least used, except those that
  /// were removed from the list. Names compared without leading and trailing
  /// spaces, without duplicates.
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

  // ------------------------------------------------------ link with the budget
  /// Budget expense categories (without archived categories).
  List<BudgetCategory> budgetCategories() {
    final list = <(int, BudgetCategory)>[];
    for (final e in _live('categories')) {
      if (e.value['kind'] != 'expense' || e.value['archived'] == true) continue;
      list.add(((e.value['order'] as num?)?.toInt() ?? 0, BudgetCategory(e.key, (e.value['name'] ?? '') as String)));
    }
    list.sort((a, b) => a.$1.compareTo(b.$1));
    return list.map((x) => x.$2).toList();
  }

  /// The budget's "קניות" category (by its name, otherwise its original id).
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

  /// Budget category that receives the purchases of this section (null = none).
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

  /// Budget expense category named after the store (e.g. "אושר עד").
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

  /// Where a purchase will go: the budget category named after the store if it exists,
  /// otherwise the section's (null = not sent to the budget).
  BudgetCategory? budgetCategoryForPurchase(String sectionId, String store) {
    final s = sectionById(sectionId);
    if (s?.budgetCat == '') return null;
    return storeCategory(store) ?? budgetCategoryFor(sectionId);
  }

  /// Id of the purchase sent to the budget for this product (null = none).
  String? budgetItemOf(String productId) => docs['settings']![productId]?['budgetItemId'] as String?;

  /// Amount of the purchase as it is in the budget (null if it is not there).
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

  /// Brings the budget purchase in line with the product: present (product bought,
  /// with a price, section linked to the budget) or removed.
  void _syncBudgetItem(String productId) {
    final d = docs['settings']![productId];
    if (d == null) return;
    var itemId = d['budgetItemId'] as String?;
    final existing = itemId == null ? null : docs['items']![itemId];
    final agorot = (d['agorot'] as num?)?.toInt();
    final date = d['boughtAt'] as String?;
    final cat = budgetCategoryForPurchase((d['sectionId'] ?? '') as String, (d['store'] ?? '') as String);
    // A receipt product has no line of its own: the receipt has one line per category.
    if (d['receiptId'] != null || d['deleted'] == true || d['status'] != 'done' || agorot == null || agorot <= 0 || cat == null ||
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
      // A new purchase each time: the previous purchases of the same product stay.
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

  /// As when opening the budget's calculator: an amount already entered by hand
  /// in the cell becomes the first line, so as not to lose it when the
  /// purchases replace the cell.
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

  /// Total sent to the budget for a month ('YYYY-MM'), all sections together.
  int budgetTotal(String ym) => _live('items')
      .where((e) => e.value['source'] == 'courses' && e.value['ym'] == ym)
      .fold(0, (s, e) => s + ((e.value['agorot'] as num?)?.toInt() ?? 0));
}
