import 'dart:convert';

import 'package:courses_mobile/receipt_ai.dart';
import 'package:courses_mobile/store.dart';
import 'package:courses_mobile/texts.dart';
import 'package:flutter_test/flutter_test.dart';

const shopCat = 'def_exp_05';
const osherCat = 'cat_osher';
const food = 'shop_sec_food';
const clean = 'shop_sec_clean';
const electric = 'shop_sec_electric';

Doc expenseCat(String name, int order, {bool archived = false}) =>
    {'name': name, 'kind': 'expense', 'order': order, 'archived': archived, 'deleted': false};

void main() {
  late DateTime now;
  late ShopStore s;

  setUp(() {
    now = DateTime(2026, 11, 27, 10, 0);
    s = ShopStore(clock: () => now);
    s.ensureDefaultSections();
  });

  void seedBudget() {
    s.docs['categories']![shopCat] = expenseCat('קניות', 4);
  }

  String add(String name, String sec, {int? agorot}) {
    now = now.add(const Duration(minutes: 1));
    return s.addProduct(name, sec, agorot: agorot);
  }

  ReceiptLine line(String name, int? agorot, {String sec = food, String qty = '', String? lp}) =>
      ReceiptLine(name, sec, agorot, qty: qty, listProductId: lp);

  Doc receipt(String rid) => s.docs['settings']![rid]!;
  Map<String, dynamic> budgetItems(String rid) => Map<String, dynamic>.from(receipt(rid)['budgetItems'] as Map);
  String itemIdOf(String rid, [String cat = shopCat]) => budgetItems(rid)[cat] as String;
  Doc itemOf(String rid, [String cat = shopCat]) => s.docs['items']![itemIdOf(rid, cat)]!;
  List<String> createdOf(String rid) => List<String>.from(receipt(rid)['created'] as List);
  List<String> matchedOf(String rid) => List<String>.from(receipt(rid)['matched'] as List);
  int liveItems() => s.docs['items']!.values.where((d) => d['deleted'] != true).length;
  int storeDocs() => s.docs['settings']!.values.where((d) => d['type'] == 'shop_store').length;

  group('addReceipt', () {
    test('each line becomes a bought product, with history, date and store', () {
      seedBudget();
      final rid = s.addReceipt(
        store: '  שופרסל ',
        date: '2026-11-20',
        total: 3500,
        lines: [line('חלב', 1000, qty: '2'), line('סבון', 2500, sec: clean)],
      );
      expect(rid, startsWith('shop_rcpt_'));
      expect(s.toBuyCount, 0);
      final bought = s.bought();
      expect(bought.length, 2);
      for (final p in bought) {
        expect(p.bought, isTrue);
        expect(p.boughtAt, '2026-11-20');
        expect(p.store, 'שופרסל');
        expect(s.docs['settings']![p.id]!['receiptId'], rid);
      }
      final milk = bought.firstWhere((p) => p.name == 'חלב');
      expect(milk.agorot, 1000);
      expect(milk.qty, '2');
      expect(milk.sectionId, food);
      final soap = bought.firstWhere((p) => p.name == 'סבון');
      expect(soap.sectionId, clean);
      expect(soap.agorot, 2500);

      final h = s.history();
      expect(h.length, 2);
      for (final p in h) {
        expect(p.receiptId, rid);
        expect(p.date, '2026-11-20');
        expect(p.store, 'שופרסל');
      }
      expect(h.map((p) => p.name).toSet(), {'חלב', 'סבון'});
      expect(h.map((p) => p.agorot).toSet(), {1000, 2500});
      expect(h.map((p) => p.productId).toSet(), bought.map((p) => p.id).toSet());

      final r = receipt(rid);
      expect(r['type'], 'shop_receipt');
      expect(r['store'], 'שופרסל');
      expect(r['date'], '2026-11-20');
      expect(r['total'], 3500);
      expect(r['deleted'], false);
      expect(createdOf(rid).length, 2);
      expect(matchedOf(rid), isEmpty);
    });

    test('a single budget line per receipt in "קניות", no line per product', () {
      seedBudget();
      final rid = s.addReceipt(
        store: 'שופרסל',
        date: '2026-11-20',
        lines: [line('חלב', 1000), line('סבון', 2500, sec: clean), line('ללא מחיר', null)],
      );
      expect(budgetItems(rid).keys.toList(), [shopCat]);
      final iid = itemIdOf(rid);
      expect(iid, startsWith('shop_rcpt'));
      final it = s.docs['items']![iid]!;
      expect(it['ym'], '2026-11');
      expect(it['categoryId'], shopCat);
      expect(it['day'], 20);
      expect(it['note'], 'קבלה – שופרסל');
      expect(it['agorot'], 3500);
      expect(it['store'], 'שופרסל');
      expect(it['source'], 'courses');
      expect(it['deleted'], false);
      expect(s.docs['items']!.length, 1);
      expect(liveItems(), 1);
      expect(s.docs['items']!.keys.any((k) => k.startsWith('shop_shop_p')), isFalse);
      for (final p in s.bought()) {
        expect(s.budgetItemOf(p.id), isNull);
        expect(s.budgetAmountOf(p.id), isNull);
      }
      expect(s.receiptBudgetTotal(rid), 3500);
      expect(s.budgetTotal('2026-11'), 3500);
      expect(s.outbox.containsKey('items/$iid'), isTrue);
    });

    test('receipt without a store: note "קבלה"', () {
      seedBudget();
      final rid = s.addReceipt(store: '  ', date: '2026-11-20', lines: [line('חלב', 1000)]);
      expect(itemOf(rid)['note'], 'קבלה');
      expect(itemOf(rid)['store'], '');
      expect(storeDocs(), 0);
    });

    test('lines without a name ignored', () {
      seedBudget();
      final rid = s.addReceipt(store: 'שופרסל', date: '2026-11-20', lines: [line('  ', 500), line('חלב', 1000)]);
      expect(s.bought().length, 1);
      expect(createdOf(rid).length, 1);
      expect(s.receiptBudgetTotal(rid), 1000);
    });

    test('without a "קניות" category in the budget: products and history, no budget line', () {
      final rid = s.addReceipt(store: 'שופרסל', date: '2026-11-20', lines: [line('חלב', 1000)]);
      expect(s.bought().length, 1);
      expect(s.history().length, 1);
      expect(budgetItems(rid), isEmpty);
      expect(liveItems(), 0);
      expect(s.receiptBudgetTotal(rid), 0);
    });

    test('the list product designated by listProductId is checked off, not recreated', () {
      seedBudget();
      final p = add('חלב', food);
      final q = add('לחם', food);
      final rid = s.addReceipt(
        store: 'שופרסל',
        date: '2026-11-20',
        lines: [line('חלב 3%', 650, sec: clean, qty: '2', lp: p)],
      );
      expect(matchedOf(rid), [p]);
      expect(createdOf(rid), isEmpty);
      final got = s.productById(p)!;
      expect(got.id, p);
      expect(got.bought, isTrue);
      expect(got.boughtAt, '2026-11-20');
      expect(got.store, 'שופרסל');
      expect(got.agorot, 650);
      expect(got.qty, '2');
      expect(got.sectionId, clean);
      expect(s.docs['settings']![p]!['receiptId'], rid);
      expect(s.products().map((x) => x.id), [q]);
      expect(s.docs['settings']!.values.where((d) => d['type'] == 'shop_product').length, 2);
      expect(s.history().single.productId, p);
      expect(s.budgetItemOf(p), isNull);
      expect(s.receiptBudgetTotal(rid), 650);
    });

    test('listProductId unknown, not a product, already bought or duplicated: a new product', () {
      seedBudget();
      final p = add('חלב', food);
      final done = add('לחם', food);
      s.markBought(done);
      final rid = s.addReceipt(
        store: 'שופרסל',
        date: '2026-11-20',
        lines: [
          line('א', 100, lp: 'shop_p_n_existe_pas'),
          line('ב', 200, lp: food), // id of a section
          line('ג', 300, lp: done), // already bought
          line('ד', 400, lp: p),
          line('ה', 500, lp: p), // same product twice: the 2nd line becomes a new product
        ],
      );
      expect(matchedOf(rid), [p]);
      expect(createdOf(rid).length, 4);
      expect(s.productById(done)!.store, '');
      expect(s.docs['settings']![done]!['receiptId'], isNull);
      expect(s.receiptBudgetTotal(rid), 1500);
    });

    test('store added to the shared list, without duplicates', () {
      seedBudget();
      s.addReceipt(store: ' שופרסל ', date: '2026-11-20', lines: [line('חלב', 100)]);
      expect(s.savedStores(), ['שופרסל']);
      final doc = s.docs['settings']!.entries.singleWhere((e) => e.value['type'] == 'shop_store');
      expect(doc.key, startsWith('store_'));
      expect(doc.value['name'], 'שופרסל');
      expect(doc.value['deleted'], false);
      expect(s.outbox.containsKey('settings/${doc.key}'), isTrue);
      s.addReceipt(store: 'שופרסל', date: '2026-11-21', lines: [line('לחם', 100)]);
      expect(storeDocs(), 1);
    });

    test('store already in the list (from the budget): no duplicate', () {
      seedBudget();
      s.applyRemote('settings', 'store_a', {'type': 'shop_store', 'name': 'שופרסל', 'order': 0, 'deleted': false});
      s.addReceipt(store: 'שופרסל', date: '2026-11-20', lines: [line('חלב', 100)]);
      expect(storeDocs(), 1);
      expect(s.savedStores(), ['שופרסל']);
    });

    test('category named after the store: the whole receipt goes there', () {
      seedBudget();
      s.docs['categories']![osherCat] = expenseCat('אושר עד', 5);
      final rid = s.addReceipt(
        store: 'אושר עד',
        date: '2026-11-20',
        lines: [line('חלב', 1000), line('סבון', 2500, sec: clean)],
      );
      expect(budgetItems(rid).keys.toList(), [osherCat]);
      final it = itemOf(rid, osherCat);
      expect(it['categoryId'], osherCat);
      expect(it['agorot'], 3500);
      expect(it['note'], 'קבלה – אושר עד');
      expect(liveItems(), 1);
      expect(s.receiptBudgetTotal(rid), 3500);
    });

    test('section not sent to the budget: its lines are excluded from the amount', () {
      seedBudget();
      s.setSectionBudgetCat(electric, '');
      final rid = s.addReceipt(
        store: 'שופרסל',
        date: '2026-11-20',
        lines: [line('חלב', 1000), line('מטען', 2000, sec: electric)],
      );
      expect(itemOf(rid)['agorot'], 1000);
      expect(s.receiptBudgetTotal(rid), 1000);
      // the two lines are still bought products and in the history
      expect(s.bought().length, 2);
      expect(s.history().length, 2);
    });

    test('everything excluded from the budget: no budget line', () {
      seedBudget();
      s.setSectionBudgetCat(electric, '');
      final rid = s.addReceipt(store: 'שופרסל', date: '2026-11-20', lines: [line('מטען', 2000, sec: electric)]);
      expect(budgetItems(rid), isEmpty);
      expect(liveItems(), 0);
    });

    test('section linked to another category: one line per category', () {
      seedBudget();
      s.docs['categories']!['cat_home'] = expenseCat('בית', 6);
      s.setSectionBudgetCat(clean, 'cat_home');
      final rid = s.addReceipt(
        store: 'שופרסל',
        date: '2026-11-20',
        lines: [line('חלב', 1000), line('סבון', 2500, sec: clean)],
      );
      expect(budgetItems(rid).keys.toSet(), {shopCat, 'cat_home'});
      expect(itemOf(rid)['agorot'], 1000);
      expect(itemOf(rid, 'cat_home')['agorot'], 2500);
      expect(itemIdOf(rid), isNot(itemIdOf(rid, 'cat_home')));
      expect(s.receiptBudgetTotal(rid), 3500);
    });

    test('an amount entered by hand in the cell becomes a line before the receipt\'s one (rule 7)', () {
      seedBudget();
      s.docs['entries']!['2026-11_$shopCat'] = {'ym': '2026-11', 'categoryId': shopCat, 'agorot': 5000, 'deleted': false};
      final rid = s.addReceipt(store: 'שופרסל', date: '2026-11-20', lines: [line('חלב', 1000)]);
      final prev = s.docs['items']!.entries.where((e) => e.value['note'] == t('b_previous')).toList();
      expect(prev.length, 1);
      expect(prev.single.value['agorot'], 5000);
      expect(prev.single.value['ym'], '2026-11');
      expect(prev.single.value['categoryId'], shopCat);
      expect(prev.single.value['deleted'], false);
      expect(s.docs['entries']!['2026-11_$shopCat']!['agorot'], isNull);
      expect(s.docs['entries']!['2026-11_$shopCat']!['deleted'], false);
      expect(liveItems(), 2);
      final keys = s.docs['items']!.keys.toList();
      expect(keys.indexOf(prev.single.key), lessThan(keys.indexOf(itemIdOf(rid))));
      expect(itemOf(rid)['agorot'], 1000);
    });

    test('the entered amount is carried over only once (2nd receipt of the same month)', () {
      seedBudget();
      s.docs['entries']!['2026-11_$shopCat'] = {'ym': '2026-11', 'categoryId': shopCat, 'agorot': 5000, 'deleted': false};
      s.addReceipt(store: 'שופרסל', date: '2026-11-20', lines: [line('חלב', 1000)]);
      s.addReceipt(store: 'שופרסל', date: '2026-11-21', lines: [line('לחם', 300)]);
      expect(s.docs['items']!.values.where((d) => d['note'] == t('b_previous')).length, 1);
      expect(liveItems(), 3);
    });
  });

  group('editing a receipt product', () {
    late String rid;
    late String milk;
    late String soap;

    setUp(() {
      seedBudget();
      rid = s.addReceipt(
        store: 'שופרסל',
        date: '2026-11-20',
        lines: [line('חלב', 1000), line('סבון', 2500, sec: clean)],
      );
      milk = s.bought().firstWhere((p) => p.name == 'חלב').id;
      soap = s.bought().firstWhere((p) => p.name == 'סבון').id;
    });

    test('updateProduct (price) updates the receipt amount and the history', () {
      final iid = itemIdOf(rid);
      s.updateProduct(milk, agorot: 1500);
      expect(itemOf(rid)['agorot'], 4000);
      expect(itemIdOf(rid), iid);
      expect(s.history().firstWhere((p) => p.productId == milk).agorot, 1500);
      expect(s.budgetItemOf(milk), isNull);
      expect(s.docs['items']!.length, 1);
      expect(s.receiptBudgetTotal(rid), 4000);
      s.updateProduct(milk, clearPrice: true);
      expect(itemOf(rid)['agorot'], 2500);
    });

    test('undoBought: amount reduced, product back in the list, history removed', () {
      s.undoBought(milk);
      expect(itemOf(rid)['agorot'], 2500);
      expect(itemOf(rid)['deleted'], false);
      expect(s.products().map((p) => p.id), [milk]);
      expect(s.productById(milk)!.bought, isFalse);
      expect(s.docs['settings']![milk]!['receiptId'], isNull);
      expect(s.history().map((p) => p.productId), [soap]);
      expect(s.receiptBudgetTotal(rid), 2500);
      // the last product: the budget line disappears
      s.undoBought(soap);
      expect(itemOf(rid)['deleted'], true);
      expect(s.receiptBudgetTotal(rid), 0);
      expect(s.history(), isEmpty);
      expect(liveItems(), 0);
    });

    test('restore: the receipt amount and the history stay', () {
      s.restore(milk);
      expect(s.products().map((p) => p.id), [milk]);
      expect(s.productById(milk)!.agorot, isNull);
      expect(s.productById(milk)!.store, '');
      expect(itemOf(rid)['agorot'], 3500);
      expect(itemOf(rid)['deleted'], false);
      expect(s.receiptBudgetTotal(rid), 3500);
      expect(s.history().length, 2);
    });

    test('unknown budget fields kept; no updatedAt in the outbox', () {
      final iid = itemIdOf(rid);
      s.acknowledge(Map.of(s.outbox));
      expect(s.outbox, isEmpty);
      s.applyRemote('items', iid, {...s.docs['items']![iid]!, 'x': 'budget field', 'updatedAt': '2026-11-29T00:00:00Z'});
      expect(s.docs['items']![iid]!['x'], 'budget field');
      s.updateProduct(milk, agorot: 1200);
      final it = s.docs['items']![iid]!;
      expect(it['x'], 'budget field');
      expect(it['agorot'], 3700);
      expect(it['updatedAt'], '2026-11-29T00:00:00Z');
      final out = s.outbox['items/$iid']!;
      expect(out['x'], 'budget field');
      expect(out['agorot'], 3700);
      expect(out.containsKey('updatedAt'), isFalse);
    });
  });

  group('undoReceipt', () {
    test('created products deleted, list products restored, history and budget removed', () {
      seedBudget();
      final p = add('חלב', food);
      final rid = s.addReceipt(
        store: 'שופרסל',
        date: '2026-11-20',
        lines: [line('חלב', 1000, lp: p), line('סבון', 2500, sec: clean)],
      );
      final created = createdOf(rid).single;
      final iid = itemIdOf(rid);
      expect(s.history().length, 2);
      s.undoReceipt(rid);
      expect(s.productById(created), isNull);
      expect(s.docs['settings']![created]!['deleted'], true);
      final back = s.productById(p)!;
      expect(back.bought, isFalse);
      expect(back.boughtAt, isNull);
      expect(back.store, '');
      expect(back.agorot, isNull);
      expect(s.products().map((x) => x.id), [p]);
      expect(s.docs['settings']![p]!['receiptId'], isNull);
      expect(s.bought(), isEmpty);
      expect(s.history(), isEmpty);
      expect(s.docs['items']![iid]!['deleted'], true);
      expect(liveItems(), 0);
      expect(s.receiptBudgetTotal(rid), 0);
      expect(receipt(rid)['deleted'], true);
      expect(s.outbox['items/$iid']!['deleted'], true);
      // no effect the second time
      s.undoReceipt(rid);
      expect(s.products().map((x) => x.id), [p]);
    });

    test('unknown receipt or document of another type: no effect', () {
      seedBudget();
      final p = add('חלב', food);
      s.undoReceipt('shop_rcpt_nope');
      s.undoReceipt(p);
      expect(s.productById(p), isNotNull);
    });
  });

  group('parseScan', () {
    late List<Section> secs;
    late String listed;
    late String done;

    setUp(() {
      listed = add('חלב', food);
      done = add('לחם', food);
      s.markBought(done);
      secs = s.sections();
    });

    String json(Map<String, dynamic> m) => jsonEncode(m);

    test('valid receipt: price as a number or as text -> agorot', () {
      final r = parseScan(
        json({
          'store': '  שופרסל ',
          'date': '2026-11-20',
          'total': 35.5,
          'items': [
            {'name': ' חלב ', 'qty': ' 2 ', 'price': 12.5, 'sectionId': food, 'listProductId': listed, 'uncertain': false},
            {'name': 'סבון', 'price': '7,90', 'sectionId': clean},
            {'name': 'שמפו', 'price': '₪ 3', 'sectionId': clean, 'uncertain': true},
            {'name': 'בלי מחיר', 'sectionId': clean},
            {'name': 'מחיר שגוי', 'price': 'abc', 'sectionId': clean},
            {'name': '  ', 'price': 1, 'sectionId': food},
            'not an object',
          ],
        }),
        secs,
        s.products(),
      );
      expect(r.store, 'שופרסל');
      expect(r.date, '2026-11-20');
      expect(r.total, 3550);
      expect(r.lines.map((l) => l.name).toList(), ['חלב', 'סבון', 'שמפו', 'בלי מחיר', 'מחיר שגוי']);
      expect(r.lines.map((l) => l.agorot).toList(), [1250, 790, 300, null, null]);
      expect(r.lines[0].qty, '2');
      expect(r.lines[0].sectionId, food);
      expect(r.lines[0].listProductId, listed);
      expect(r.lines[0].uncertain, isFalse);
      expect(r.lines[1].qty, '');
      expect(r.lines[1].listProductId, isNull);
      expect(r.lines[1].uncertain, isFalse);
      expect(r.lines[2].uncertain, isTrue);
      expect(r.linesTotal, 1250 + 790 + 300);
    });

    test('unknown section: fallback section and doubtful line', () {
      final r = parseScan(
        json({
          'store': 'x',
          'date': '',
          'total': 0,
          'items': [
            {'name': 'א', 'price': 1, 'sectionId': 'shop_sec_unknown'},
            {'name': 'ב', 'price': 1},
          ],
        }),
        secs,
        s.products(),
      );
      expect(r.lines.length, 2);
      for (final l in r.lines) {
        expect(l.sectionId, 'shop_sec_other');
        expect(l.uncertain, isTrue);
      }
    });

    test('falls back to the last section if "שונות" no longer exists', () {
      s.deleteSection('shop_sec_other', moveTo: food);
      final r = parseScan(
        json({'store': 'x', 'date': '', 'total': 0, 'items': [{'name': 'א', 'price': 1, 'sectionId': 'zzz'}]}),
        s.sections(),
        s.products(),
      );
      expect(r.lines.single.sectionId, s.sections().last.id);
      expect(r.lines.single.uncertain, isTrue);
    });

    ScanLine oneLine(Map<String, dynamic> item) => parseScan(
          json({'store': 'x', 'date': '', 'total': 1, 'items': [item]}),
          secs,
          s.products(),
        ).lines.single;

    test('reason: trimmed and kept', () {
      final l = oneLine({'name': 'א', 'price': 1, 'sectionId': food, 'uncertain': true, 'reason': '  המחיר מטושטש  '});
      expect(l.reason, 'המחיר מטושטש');
    });

    test('reason absent with a valid section: empty', () {
      final l = oneLine({'name': 'א', 'price': 1, 'sectionId': food});
      expect(l.reason, '');
      expect(l.uncertain, isFalse);
    });

    test('unknown section without reason: non-empty reason', () {
      final l = oneLine({'name': 'א', 'price': 1, 'sectionId': 'zzz'});
      expect(l.reason, isNotEmpty);
      expect(l.uncertain, isTrue);
    });

    test('reason provided is kept even if the section is unknown', () {
      final l = oneLine({'name': 'א', 'price': 1, 'sectionId': 'zzz', 'reason': ' בדיקה '});
      expect(l.reason, 'בדיקה');
      expect(l.uncertain, isTrue);
    });

    test('listProductId absent from the to-buy list: null', () {
      final r = parseScan(
        json({
          'store': 'x',
          'date': '',
          'total': 1,
          'items': [
            {'name': 'א', 'price': 1, 'sectionId': food, 'listProductId': done},
            {'name': 'ב', 'price': 1, 'sectionId': food, 'listProductId': 'shop_p_xxx'},
            {'name': 'ג', 'price': 1, 'sectionId': food, 'listProductId': ''},
            {'name': 'ד', 'price': 1, 'sectionId': food, 'listProductId': listed},
          ],
        }),
        secs,
        s.products(),
      );
      expect(r.lines.map((l) => l.listProductId).toList(), [null, null, null, listed]);
    });

    test('invalid date: empty; total 0: null', () {
      for (final d in ['27/11/2026', '2026-1-5', 'hier', '2026-11-20T10:00']) {
        final r = parseScan(json({'store': 'x', 'date': d, 'total': 0, 'items': []}), secs, s.products());
        expect(r.date, '', reason: d);
        expect(r.total, isNull);
        expect(r.lines, isEmpty);
      }
      final ok = parseScan(json({'store': 'x', 'date': ' 2026-11-20 ', 'total': '0', 'items': []}), secs, s.products());
      expect(ok.date, '2026-11-20');
      expect(ok.total, isNull);
      final withTotal = parseScan(json({'store': 'x', 'date': '', 'total': 120, 'items': []}), secs, s.products());
      expect(withTotal.total, 12000);
      final noTotal = parseScan(json({'store': 'x', 'date': '', 'items': []}), secs, s.products());
      expect(noTotal.total, isNull);
    });

    test('response that is not an object: ReceiptScanError', () {
      expect(() => parseScan('[]', secs, s.products()), throwsA(isA<ReceiptScanError>()));
      expect(() => parseScan('"texte"', secs, s.products()), throwsA(isA<ReceiptScanError>()));
    });

    test('the result of parseScan feeds addReceipt', () {
      seedBudget();
      final r = parseScan(
        json({
          'store': 'שופרסל',
          'date': '2026-11-20',
          'total': 22.5,
          'items': [
            {'name': 'חלב', 'price': 12.5, 'sectionId': food, 'listProductId': listed},
            {'name': 'סבון', 'price': 10, 'sectionId': clean},
          ],
        }),
        secs,
        s.products(),
      );
      final rid = s.addReceipt(
        store: r.store,
        date: r.date,
        total: r.total,
        lines: [for (final l in r.lines) ReceiptLine(l.name, l.sectionId, l.agorot, qty: l.qty, listProductId: l.listProductId)],
      );
      expect(r.linesTotal, r.total);
      expect(s.receiptBudgetTotal(rid), 2250);
      expect(s.productById(listed)!.bought, isTrue);
    });
  });

  group('matchStore', () {
    const known = ['אושר עד', 'רמי לוי'];

    test('name read longer than the known store', () {
      expect(matchStore('אושר עד בע"מ סניף 12', known), 'אושר עד');
      expect(matchStore('  רמי לוי שיווק השקמה ', known), 'רמי לוי');
    });

    test('exact match (quotes and spaces ignored)', () {
      expect(matchStore('אושר עד', known), 'אושר עד');
      expect(matchStore(' רמי לוי ', known), 'רמי לוי');
      expect(matchStore('שופרסל בע"מ', ['שופרסל בעמ']), 'שופרסל בעמ');
    });

    test('unknown store: the name read, without surrounding spaces', () {
      expect(matchStore('  יוחננוף  ', known), 'יוחננוף');
      expect(matchStore('  יוחננוף  ', const []), 'יוחננוף');
      expect(matchStore('   ', known), '');
    });

    test('several matches: the longest', () {
      expect(matchStore('אושר עד סניף 3', ['אושר', 'אושר עד']), 'אושר עד');
    });
  });
}
