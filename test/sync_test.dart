import 'dart:convert';

import 'package:courses_mobile/firestore.dart';
import 'package:courses_mobile/store.dart';
import 'package:courses_mobile/sync.dart';
import 'package:courses_mobile/texts.dart';
import 'package:flutter_test/flutter_test.dart';

/// Fake Firestore database: increasing server timestamp, "modified since" queries.
class FakeRemote implements RemoteStore {
  final Map<String, Map<String, Map<String, dynamic>>> data = {};
  var _clock = 0;
  bool offline = false;

  String _now() => DateTime.utc(2026, 11, 22).add(Duration(seconds: _clock++)).toIso8601String();

  @override
  Future<void> commit(Map<String, Map<String, dynamic>> writes) async {
    if (offline) throw FirestoreError(0, 'UNAVAILABLE', 'offline');
    final ts = _now();
    writes.forEach((path, fields) {
      final i = path.indexOf('/');
      data.putIfAbsent(path.substring(0, i), () => {})[path.substring(i + 1)] = {...fields, 'updatedAt': ts};
    });
  }

  @override
  Future<List<RemoteDoc>> changedSince(String collection, String? sinceIso) async {
    if (offline) throw FirestoreError(0, 'UNAVAILABLE', 'offline');
    final since = sinceIso == null ? null : DateTime.parse(sinceIso);
    final out = <RemoteDoc>[];
    (data[collection] ?? {}).forEach((id, f) {
      final u = DateTime.parse(f['updatedAt'] as String);
      if (since == null || !u.isBefore(since)) out.add(RemoteDoc(collection, id, Map.of(f), f['updatedAt'] as String));
    });
    out.sort((a, b) => a.updatedAt!.compareTo(b.updatedAt!));
    return out;
  }
}

const shopCat = 'def_exp_05';

/// Remote that already contains the budget categories (created by the budget app).
FakeRemote budgetRemote() {
  final r = FakeRemote();
  r.data['categories'] = {
    shopCat: {
      'name': 'קניות',
      'kind': 'expense',
      'order': 4,
      'archived': false,
      'deleted': false,
      'updatedAt': '2026-11-01T00:00:00.000Z',
    },
    'def_exp_01': {
      'name': 'חשמל',
      'kind': 'expense',
      'order': 0,
      'archived': false,
      'deleted': false,
      'updatedAt': '2026-11-01T00:00:00.000Z',
    },
  };
  return r;
}

Map<String, dynamic> snapshot(Object? o) => jsonDecode(jsonEncode(o)) as Map<String, dynamic>;

int sectionDocs(FakeRemote r) =>
    (r.data['settings'] ?? {}).values.where((d) => d['type'] == 'shop_section').length;

void main() {
  late FakeRemote remote;
  late ShopStore a, b;
  late SyncEngine sa, sb;

  setUp(() {
    remote = budgetRemote();
    a = ShopStore(clock: () => DateTime(2026, 11, 27, 10));
    b = ShopStore(clock: () => DateTime(2026, 11, 27, 11));
    sa = SyncEngine(a, remote);
    sb = SyncEngine(b, remote);
  });

  tearDown(() {
    sa.dispose();
    sb.dispose();
  });

  test('first device: default sections created only once', () async {
    await sa.syncNow();
    expect(sa.state, SyncState.idle);
    expect(a.initialSyncDone, isTrue);
    expect(a.sections().length, defaultSections.length);
    expect(sectionDocs(remote), defaultSections.length);
    expect(a.outbox, isEmpty);
    expect(a.shoppingCategory!.id, shopCat);
    final before = snapshot(remote.data['settings']);
    await sa.syncNow();
    await sa.syncNow();
    expect(sectionDocs(remote), defaultSections.length);
    expect(snapshot(remote.data['settings']).keys.toSet(), before.keys.toSet());
  });

  test('second device: receives the sections without duplicates', () async {
    await sa.syncNow();
    await sb.syncNow();
    expect(sectionDocs(remote), defaultSections.length);
    expect(b.sections().map((s) => s.id).toList(), a.sections().map((s) => s.id).toList());
    expect(b.sections().length, defaultSections.length);
    expect(b.outbox, isEmpty);
    expect(b.initialSyncDone, isTrue);
    await sa.syncNow();
    expect(a.sections().length, defaultSections.length);
  });

  test('section deleted on A: B does not recreate sections', () async {
    await sa.syncNow();
    for (final s in a.sections()) {
      a.deleteSection(s.id);
    }
    await sa.syncNow();
    await sb.syncNow();
    expect(b.sections(), isEmpty);
    expect(sectionDocs(remote), defaultSections.length); // documents marked deleted
    expect(remote.data['settings']!.values.every((d) => d['deleted'] == true), isTrue);
  });

  test('product added on A appears on B', () async {
    await sa.syncNow();
    await sb.syncNow();
    final id = a.addProduct('חלב', 'shop_sec_food', qty: '2', store: 'שופרסל', agorot: 650);
    await sa.syncNow();
    expect(a.outbox, isEmpty);
    expect(remote.data['settings']![id]!['name'], 'חלב');
    await sb.syncNow();
    final p = b.productById(id)!;
    expect([p.name, p.sectionId, p.qty, p.store, p.agorot], ['חלב', 'shop_sec_food', '2', 'שופרסל', 650]);
    expect(b.products('shop_sec_food').map((x) => x.id), [id]);
    expect(b.toBuyCount, 1);
  });

  test('purchase marked on B: items/shop_<id>_<n> sent to the remote, A receives it', () async {
    await sa.syncNow();
    final id = a.addProduct('חלב', 'shop_sec_food', store: 'שופרסל', agorot: 1250);
    await sa.syncNow();
    await sb.syncNow();
    expect(remote.data['items'], isNull);

    b.markBought(id, date: '2026-11-20');
    await sb.syncNow();
    expect(b.outbox, isEmpty);
    final iid = b.budgetItemOf(id)!;
    final it = remote.data['items']![iid]!;
    expect(it['ym'], '2026-11');
    expect(it['categoryId'], shopCat);
    expect(it['day'], 20);
    expect(it['note'], 'חלב – שופרסל');
    expect(it['agorot'], 1250);
    expect(it['source'], 'courses');
    expect(it['deleted'], isFalse);
    expect(remote.data['settings']![id]!['status'], 'done');

    await sa.syncNow();
    expect(a.productById(id)!.bought, isTrue);
    expect(a.budgetAmountOf(id), 1250);
    expect(a.budgetTotal('2026-11'), 1250);

    // check-off cancelled on A: the purchase is marked deleted on the remote
    a.undoBought(id);
    await sa.syncNow();
    expect(remote.data['items']![iid]!['deleted'], isTrue);
    await sb.syncNow();
    expect(b.budgetAmountOf(id), isNull);
    expect(b.productById(id)!.bought, isFalse);

    // bought again then put back in the list: the expense stays in the budget
    b.markBought(id, date: '2026-11-22');
    b.restore(id);
    await sb.syncNow();
    expect(b.productById(id)!.bought, isFalse);
    expect(remote.data['items']!.values.where((d) => d['deleted'] != true).length, 1);
  });

  test('the sync never creates budget categories', () async {
    final before = snapshot(remote.data['categories']);
    await sa.syncNow();
    await sb.syncNow();
    final id = a.addProduct('חלב', 'shop_sec_food', agorot: 500);
    a.markBought(id);
    await sa.syncNow();
    await sb.syncNow();
    expect(snapshot(remote.data['categories']), before);
    expect(a.outbox.keys.any((k) => k.startsWith('categories/')), isFalse);
    expect(b.docs['categories']!.keys.toSet(), before.keys.toSet());
  });

  test('budget without categories: no category created, purchase not sent', () async {
    remote.data.remove('categories');
    await sa.syncNow();
    final id = a.addProduct('חלב', 'shop_sec_food', agorot: 500);
    a.markBought(id);
    await sa.syncNow();
    expect(remote.data['categories'], isNull);
    expect(remote.data['items'], isNull);
    expect(sectionDocs(remote), defaultSections.length);
  });

  test('amount entered by hand in the budget: carried over then cell emptied on the remote', () async {
    remote.data['entries'] = {
      '2026-11_$shopCat': {
        'ym': '2026-11',
        'categoryId': shopCat,
        'agorot': 5000,
        'deleted': false,
        'updatedAt': '2026-11-01T00:00:00.000Z',
      },
    };
    await sa.syncNow();
    final id = a.addProduct('חלב', 'shop_sec_food', agorot: 1200);
    a.markBought(id);
    await sa.syncNow();
    final items = remote.data['items']!;
    expect(items.length, 2);
    expect(items.values.map((d) => d['agorot']).toSet(), {5000, 1200});
    expect(remote.data['entries']!['2026-11_$shopCat']!['agorot'], isNull);
  });

  test('without Internet: the outbox is kept, sent when back online', () async {
    await sa.syncNow();
    await sb.syncNow();
    final id = a.addProduct('חלב', 'shop_sec_food', agorot: 900);
    a.markBought(id, date: '2026-11-21');
    final settingsBefore = snapshot(remote.data['settings']);

    remote.offline = true;
    await sa.syncNow();
    expect(sa.state, isNot(SyncState.idle));
    final iid = a.budgetItemOf(id)!;
    expect(a.outbox.keys, containsAll(['settings/$id', 'items/$iid']));
    expect(sa.hasPending, isTrue);
    expect(snapshot(remote.data['settings']), settingsBefore);
    expect(remote.data['items'], isNull);
    // the product is still visible locally
    expect(a.productById(id)!.bought, isTrue);

    // one more change while offline
    a.updateProduct(id, agorot: 1100);
    await sa.syncNow();
    expect(a.outbox.containsKey('items/$iid'), isTrue);

    remote.offline = false;
    await sa.syncNow();
    expect(sa.state, SyncState.idle);
    expect(a.outbox, isEmpty);
    expect(remote.data['settings']![id]!['agorot'], 1100);
    expect(remote.data['items']![iid]!['agorot'], 1100);

    await sb.syncNow();
    expect(b.productById(id)!.agorot, 1100);
    expect(b.budgetAmountOf(id), 1100);
  });

  test('first start offline: no sections created before the server has been read', () async {
    // another device has already created the sections
    await sb.syncNow();
    remote.offline = true;
    await sa.syncNow();
    expect(a.initialSyncDone, isFalse);
    expect(a.hasSectionDocs, isFalse);
    expect(a.outbox, isEmpty);
    remote.offline = false;
    await sa.syncNow();
    expect(a.sections().length, defaultSections.length);
    expect(sectionDocs(remote), defaultSections.length);
    expect(a.outbox, isEmpty);
  });
}
