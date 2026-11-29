import 'dart:typed_data';

import 'package:courses_mobile/store.dart';
import 'package:courses_mobile/texts.dart';
import 'package:flutter_test/flutter_test.dart';

const shopCat = 'def_exp_05';

Doc expenseCat(String name, int order, {bool archived = false}) =>
    {'name': name, 'kind': 'expense', 'order': order, 'archived': archived, 'deleted': false};

void main() {
  late DateTime now;
  late ShopStore s;

  setUp(() {
    now = DateTime(2026, 11, 27, 10, 0);
    s = ShopStore(clock: () => now);
  });

  /// Budget minimal : la catégorie « קניות » sous son identifiant d'origine.
  void seedBudget() {
    s.docs['categories']![shopCat] = expenseCat('קניות', 4);
  }

  /// Achats envoyés au budget pour un produit (un par achat).
  List<MapEntry<String, Doc>> itemsOf(String productId) =>
      s.docs['items']!.entries.where((e) => e.key.startsWith('shop_${productId}_')).toList();
  bool hasItem(String productId) => itemsOf(productId).isNotEmpty;
  /// L'achat en cours s'il y en a un, sinon le dernier.
  Doc item(String productId) {
    final all = itemsOf(productId);
    return all.lastWhere((e) => e.value['deleted'] != true, orElse: () => all.last).value;
  }
  int liveItems() => s.docs['items']!.values.where((d) => d['deleted'] != true).length;

  /// Ajoute un produit en avançant l'horloge d'une minute (ordre stable).
  String add(String name, String sec, {String store = '', int? agorot, String qty = '', String note = ''}) {
    now = now.add(const Duration(minutes: 1));
    return s.addProduct(name, sec, store: store, agorot: agorot, qty: qty, note: note);
  }

  group('sections', () {
    test('sections par défaut créées une seule fois', () {
      expect(s.hasSectionDocs, isFalse);
      expect(s.ensureDefaultSections(), isTrue);
      expect(s.sections().map((x) => x.id).toList(), defaultSections.map((d) => d.$1).toList());
      expect(s.sections().map((x) => x.order).toList(), [0, 1, 2, 3, 4, 5, 6]);
      expect(s.sections().every((x) => x.budgetCat == null), isTrue);
      expect(s.ensureDefaultSections(), isFalse);
      expect(s.sections().length, defaultSections.length);
    });

    test('pas de sections par défaut si toutes ont été supprimées (documents supprimés)', () {
      s.ensureDefaultSections();
      for (final sec in s.sections()) {
        s.deleteSection(sec.id);
      }
      expect(s.sections(), isEmpty);
      expect(s.hasSectionDocs, isTrue);
      expect(s.ensureDefaultSections(), isFalse);
      expect(s.sections(), isEmpty);
    });

    test('ajout : nom nettoyé, ordre après la dernière, file d\'envoi', () {
      s.ensureDefaultSections();
      s.outbox.clear();
      final id = s.addSection('  חיות  ', icon: 'pet');
      expect(id, startsWith('shop_sec_'));
      final sec = s.sectionById(id)!;
      expect(sec.name, 'חיות');
      expect(sec.icon, 'pet');
      expect(sec.order, 7);
      expect(s.sections().last.id, id);
      expect(s.outbox.containsKey('settings/$id'), isTrue);
      expect(s.sectionNameExists('חיות'), isTrue);
      expect(s.sectionNameExists('חיות', exceptId: id), isFalse);
    });

    test('ajout dans un magasin sans section : ordre 0', () {
      final id = s.addSection('א');
      expect(s.sectionById(id)!.order, 0);
    });

    test('renommer, icône, catégorie du budget', () {
      s.ensureDefaultSections();
      s.renameSection('shop_sec_food', '  אוכל ');
      s.setSectionIcon('shop_sec_food', 'gift');
      s.setSectionBudgetCat('shop_sec_food', '');
      final sec = s.sectionById('shop_sec_food')!;
      expect(sec.name, 'אוכל');
      expect(sec.icon, 'gift');
      expect(sec.budgetCat, '');
      s.setSectionBudgetCat('shop_sec_food', null);
      expect(s.sectionById('shop_sec_food')!.budgetCat, isNull);
    });

    test('réordonner', () {
      s.ensureDefaultSections();
      List<String> ids() => s.sections().map((x) => x.id).toList();
      s.reorderSection(0, 2);
      expect(ids().take(4).toList(), ['shop_sec_clean', 'shop_sec_hygiene', 'shop_sec_food', 'shop_sec_electric']);
      expect(s.sections().map((x) => x.order).toList(), [0, 1, 2, 3, 4, 5, 6]);
      s.reorderSection(2, 0);
      expect(ids().take(3).toList(), ['shop_sec_food', 'shop_sec_clean', 'shop_sec_hygiene']);
      // « to » trop grand : à la fin ; « from » invalide : sans effet
      s.reorderSection(0, 99);
      expect(ids().last, 'shop_sec_food');
      final before = ids();
      s.reorderSection(99, 0);
      s.reorderSection(-1, 0);
      s.reorderSection(3, 3);
      expect(ids(), before);
    });

    test('suppression avec déplacement des produits (liste et נקנו)', () {
      s.ensureDefaultSections();
      final p1 = add('חלב', 'shop_sec_food');
      final p2 = add('לחם', 'shop_sec_food');
      s.markBought(p2);
      expect(s.sectionCount('shop_sec_food'), 1);
      s.deleteSection('shop_sec_food', moveTo: 'shop_sec_other');
      expect(s.sectionById('shop_sec_food'), isNull);
      expect(s.sections().length, 6);
      expect(s.productById(p1)!.sectionId, 'shop_sec_other');
      expect(s.productById(p2)!.sectionId, 'shop_sec_other');
      expect(s.products('shop_sec_other').map((p) => p.id), [p1]);
      expect(s.bought().map((p) => p.id), [p2]);
    });

    test('suppression sans déplacement : produits supprimés', () {
      s.ensureDefaultSections();
      final p1 = add('חלב', 'shop_sec_food');
      final p2 = add('לחם', 'shop_sec_food');
      s.markBought(p2);
      final keep = add('סבון', 'shop_sec_clean');
      s.deleteSection('shop_sec_food');
      expect(s.productById(p1), isNull);
      expect(s.productById(p2), isNull);
      expect(s.bought(), isEmpty);
      expect(s.productById(keep), isNotNull);
      expect(s.docs['settings']![p1]!['deleted'], isTrue);
    });
  });

  group('produits', () {
    setUp(() => s.ensureDefaultSections());

    test('ajout et produits par section, triés par date de création', () {
      final a = add('  חלב ', 'shop_sec_food', qty: ' 2 ', note: ' קל ', store: ' שופרסל ', agorot: 650);
      final b = add('סבון', 'shop_sec_clean');
      final c = add('לחם', 'shop_sec_food');
      final p = s.productById(a)!;
      expect(p.name, 'חלב');
      expect(p.qty, '2');
      expect(p.note, 'קל');
      expect(p.store, 'שופרסל');
      expect(p.agorot, 650);
      expect(p.bought, isFalse);
      expect(p.boughtAt, isNull);
      expect(s.products('shop_sec_food').map((x) => x.id), [a, c]);
      expect(s.products('shop_sec_clean').map((x) => x.id), [b]);
      expect(s.products().map((x) => x.id), [a, b, c]);
      expect(s.toBuyCount, 3);
    });

    test('produit orphelin : apparaît dans la première section', () {
      final o = add('יתום', 'shop_sec_inexistante');
      expect(s.products('shop_sec_food').map((x) => x.id), [o]);
      expect(s.products('shop_sec_clean'), isEmpty);
      expect(s.products().map((x) => x.id), [o]);
    });

    test('markBought : poubelle avec la date d\'achat', () {
      final a = add('חלב', 'shop_sec_food');
      s.markBought(a);
      final p = s.productById(a)!;
      expect(p.bought, isTrue);
      expect(p.boughtAt, '2026-11-27');
      expect(s.products(), isEmpty);
      expect(s.bought().map((x) => x.id), [a]);
      s.undoBought(a);
      expect(s.productById(a)!.bought, isFalse);
      expect(s.productById(a)!.boughtAt, isNull);
      s.markBought(a, date: '2026-10-05', store: ' רמי לוי ', agorot: 900);
      final q = s.productById(a)!;
      expect(q.boughtAt, '2026-10-05');
      expect(q.store, 'רמי לוי');
      expect(q.agorot, 900);
    });

    test('נקנו : plus récents d\'abord', () {
      final a = add('א', 'shop_sec_food', agorot: 100);
      final b = add('ב', 'shop_sec_food', agorot: 250);
      final c = add('ג', 'shop_sec_food');
      s.markBought(a, date: '2026-11-01');
      s.markBought(b, date: '2026-11-20');
      s.markBought(c, date: '2026-11-10');
      expect(s.bought().map((x) => x.id), [b, c, a]);
    });

    test('updateProduct dans la liste', () {
      final a = add('חלב', 'shop_sec_food', agorot: 500);
      s.updateProduct(a, name: ' חלב 3% ', sectionId: 'shop_sec_clean', qty: '3', note: 'n', store: 'ס');
      final p = s.productById(a)!;
      expect([p.name, p.sectionId, p.qty, p.note, p.store, p.agorot], ['חלב 3%', 'shop_sec_clean', '3', 'n', 'ס', 500]);
      s.updateProduct(a, agorot: 700);
      expect(s.productById(a)!.agorot, 700);
      s.updateProduct(a, clearPrice: true);
      expect(s.productById(a)!.agorot, isNull);
      s.updateProduct('inconnu', name: 'x'); // sans effet, sans erreur
      expect(hasItem(a), isFalse);
    });

    test('restore : retour vierge dans la liste (nom, section et photo gardés)', () {
      final a = add('אקונומיקה', 'shop_sec_clean', qty: '2', note: 'n', store: 'ש', agorot: 650);
      final img = s.addImage(Uint8List.fromList([1, 2, 3]));
      s.useImage(a, img);
      s.markBought(a);
      now = now.add(const Duration(minutes: 5));
      s.restore(a);
      final p = s.productById(a)!;
      expect(p.bought, isFalse);
      expect(p.boughtAt, isNull);
      expect([p.name, p.sectionId, p.qty, p.note, p.store, p.agorot, p.imageId],
          ['אקונומיקה', 'shop_sec_clean', '', '', '', null, img]);
      expect(s.products().map((x) => x.id), [a]);
      expect(s.bought(), isEmpty);
    });

    test('deleteProduct et undelete', () {
      final a = add('חלב', 'shop_sec_food');
      s.deleteProduct(a);
      expect(s.productById(a), isNull);
      expect(s.products(), isEmpty);
      s.undelete([a, 'inconnu']);
      expect(s.productById(a), isNotNull);
    });

    test('memories : dernières informations connues par nom', () {
      now = DateTime(2026, 11, 1, 9);
      final p1 = s.addProduct('חלב', 'shop_sec_food', store: 'A', agorot: 100);
      s.markBought(p1, date: '2026-11-02');
      now = DateTime(2026, 11, 10, 9);
      final p2 = s.addProduct('חלב', 'shop_sec_clean', store: 'B', agorot: 200);
      var m = s.memories()['חלב']!;
      expect([m.store, m.agorot, m.sectionId], ['B', 200, 'shop_sec_clean']);
      s.markBought(p1, date: '2026-11-20', store: 'A', agorot: 150);
      m = s.memories()['חלב']!;
      expect([m.store, m.agorot, m.sectionId], ['A', 150, 'shop_sec_food']);
      // un produit supprimé de la poubelle reste dans la mémoire
      s.deleteProduct(p1);
      s.deleteProduct(p2);
      expect(s.memories()['חלב'], isNotNull);
      expect(s.memoryFor('  חלב ')!.store, 'A');
      expect(s.memoryFor('אחר'), isNull);
    });

    test('stores : du plus fréquent au moins fréquent', () {
      add('1', 'shop_sec_food', store: 'A');
      add('2', 'shop_sec_food', store: 'C');
      add('3', 'shop_sec_food', store: 'A');
      final d = add('4', 'shop_sec_food', store: 'B');
      add('5', 'shop_sec_food', store: 'C');
      add('6', 'shop_sec_food', store: 'A');
      add('7', 'shop_sec_food');
      expect(s.stores(), ['A', 'C', 'B']);
      s.deleteProduct(d); // les produits supprimés comptent encore
      expect(s.stores(), ['A', 'C', 'B']);
    });
  });

  group('lien avec le budget', () {
    setUp(() {
      s.ensureDefaultSections();
      seedBudget();
    });

    test('achat avec prix : documents items/shop_<id>', () {
      final id = add('חלב', 'shop_sec_food', store: 'שופרסל', agorot: 1250);
      expect(hasItem(id), isFalse);
      s.markBought(id);
      expect(s.budgetItemOf(id), startsWith('shop_${id}_'));
      final it = item(id);
      expect(it['ym'], '2026-11');
      expect(it['categoryId'], shopCat);
      expect(it['day'], 27);
      expect(it['note'], 'חלב – שופרסל');
      expect(it['agorot'], 1250);
      expect(it['source'], 'courses');
      expect(it['deleted'], isFalse);
      expect(s.outbox.containsKey('items/${s.budgetItemOf(id)}'), isTrue);
      expect(s.budgetAmountOf(id), 1250);
      expect(s.budgetCategoryNameOf(id), 'קניות');
      expect(s.budgetTotal('2026-11'), 1250);
      expect(s.budgetTotal('2026-10'), 0);
    });

    test('sans magasin : la note est le nom ; date d\'achat explicite', () {
      final id = add('לחם', 'shop_sec_food', agorot: 800);
      s.markBought(id, date: '2026-10-05');
      final it = item(id);
      expect(it['note'], 'לחם');
      expect(it['ym'], '2026-10');
      expect(it['day'], 5);
    });

    test('sans prix : pas d\'achat dans le budget', () {
      final id = add('חלב', 'shop_sec_food');
      s.markBought(id);
      expect(hasItem(id), isFalse);
      expect(s.budgetAmountOf(id), isNull);
      expect(s.docs['items'], isEmpty);
    });

    test('prix zéro : pas d\'achat', () {
      final id = add('חלב', 'shop_sec_food', agorot: 0);
      s.markBought(id);
      expect(hasItem(id), isFalse);
    });

    test('section avec budgetCat vide : pas d\'achat', () {
      s.setSectionBudgetCat('shop_sec_food', '');
      final id = add('חלב', 'shop_sec_food', agorot: 1000);
      s.markBought(id);
      expect(hasItem(id), isFalse);
      expect(s.budgetCategoryFor('shop_sec_food'), isNull);
    });

    test('section reliée à une autre catégorie', () {
      s.docs['categories']!['cat_x'] = expenseCat('ניקיון', 9);
      s.setSectionBudgetCat('shop_sec_clean', 'cat_x');
      final id = add('סבון', 'shop_sec_clean', agorot: 3000);
      s.markBought(id);
      expect(item(id)['categoryId'], 'cat_x');
      expect(s.budgetCategoryNameOf(id), 'ניקיון');
    });

    test('catégorie choisie inexistante : retour à « קניות »', () {
      s.setSectionBudgetCat('shop_sec_clean', 'disparue');
      final id = add('סבון', 'shop_sec_clean', agorot: 3000);
      s.markBought(id);
      expect(item(id)['categoryId'], shopCat);
    });

    test('pas de catégorie « קניות » dans le budget : pas d\'achat', () {
      s.docs['categories']!.clear();
      expect(s.shoppingCategory, isNull);
      final id = add('חלב', 'shop_sec_food', agorot: 1000);
      s.markBought(id);
      expect(hasItem(id), isFalse);
    });

    test('shoppingCategory : trouvée par le nom même si l\'identifiant diffère', () {
      s.docs['categories']![shopCat] = expenseCat('שם אחר', 4);
      s.docs['categories']!['cat_renamed_id'] = expenseCat('קניות', 5);
      expect(s.shoppingCategory!.id, 'cat_renamed_id');
      final id = add('חלב', 'shop_sec_food', agorot: 1000);
      s.markBought(id);
      expect(item(id)['categoryId'], 'cat_renamed_id');
    });

    test('shoppingCategory : repli sur def_exp_05 si aucun nom ne correspond', () {
      s.docs['categories']![shopCat] = expenseCat('שם אחר', 4);
      expect(s.shoppingCategory!.id, shopCat);
      expect(s.shoppingCategory!.name, 'שם אחר');
    });

    test('shoppingCategory : ignore les catégories supprimées', () {
      s.docs['categories']![shopCat] = {...expenseCat('קניות', 4), 'deleted': true};
      expect(s.shoppingCategory, isNull);
    });

    test('budgetCategories : dépenses non archivées, triées', () {
      s.docs['categories']!['a'] = expenseCat('ב', 1);
      s.docs['categories']!['b'] = expenseCat('ארכיון', 0, archived: true);
      s.docs['categories']!['c'] = {'name': 'משכורת', 'kind': 'income', 'order': 0, 'archived': false, 'deleted': false};
      expect(s.budgetCategories().map((c) => c.id), ['a', shopCat]);
    });

    test('undoBought : l\'achat du budget est marqué supprimé', () {
      final id = add('חלב', 'shop_sec_food', agorot: 1000);
      s.markBought(id);
      s.undoBought(id);
      expect(item(id)['deleted'], isTrue);
      expect(s.budgetAmountOf(id), isNull);
      expect(s.budgetTotal('2026-11'), 0);
      s.markBought(id);
      expect(s.budgetAmountOf(id), 1000);
      expect(s.budgetTotal('2026-11'), 1000);
    });

    test('restore puis nouvel achat : les deux dépenses restent dans le budget', () {
      final id = add('סבון', 'shop_sec_food', agorot: 1000);
      s.markBought(id, date: '2026-11-03');
      s.restore(id);
      expect(s.budgetTotal('2026-11'), 1000);
      expect(s.budgetAmountOf(id), isNull);
      s.markBought(id, date: '2026-11-20', agorot: 1200);
      expect(itemsOf(id).length, 2);
      expect(s.budgetTotal('2026-11'), 2200);
      expect(s.budgetAmountOf(id), 1200);
      s.updateProduct(id, agorot: 1300); // ne touche que le dernier achat
      expect(s.budgetTotal('2026-11'), 2300);
    });

    test('updateProduct sur un produit acheté met l\'achat à jour', () {
      final id = add('חלב', 'shop_sec_food', agorot: 1000);
      s.markBought(id);
      s.updateProduct(id, agorot: 1800);
      expect(item(id)['agorot'], 1800);
      s.updateProduct(id, store: 'רמי לוי');
      expect(item(id)['note'], 'חלב – רמי לוי');
      s.updateProduct(id, name: 'חלב 3%');
      expect(item(id)['note'], 'חלב 3% – רמי לוי');
      s.updateProduct(id, boughtAt: '2026-10-15');
      expect(item(id)['ym'], '2026-10');
      expect(item(id)['day'], 15);
      s.updateProduct(id, clearPrice: true);
      expect(item(id)['deleted'], isTrue);
      s.updateProduct(id, agorot: 500);
      expect(item(id)['deleted'], isFalse);
      expect(item(id)['agorot'], 500);
    });

    test('updateProduct : boughtAt ignoré pour un produit de la liste', () {
      final id = add('חלב', 'shop_sec_food', agorot: 1000);
      s.updateProduct(id, boughtAt: '2026-10-15');
      expect(s.productById(id)!.boughtAt, isNull);
      expect(hasItem(id), isFalse);
    });

    test('deleteProduct garde l\'achat du budget', () {
      final a = add('א', 'shop_sec_food', agorot: 1000);
      final b = add('ב', 'shop_sec_food', agorot: 2000);
      s.markBought(a);
      s.markBought(b);
      s.deleteProduct(a);
      expect(item(a)['deleted'], isFalse);
      expect(s.budgetTotal('2026-11'), 3000);
    });

    test('_prepareBudget : montant déjà saisi à la main repris comme ligne', () {
      s.docs['entries']!['2026-11_$shopCat'] = {'ym': '2026-11', 'categoryId': shopCat, 'agorot': 5000, 'deleted': false};
      final id = add('חלב', 'shop_sec_food', agorot: 1200);
      s.markBought(id);
      final items = s.docs['items']!.entries.where((e) => e.value['ym'] == '2026-11' && e.value['categoryId'] == shopCat).toList();
      expect(items.length, 2);
      final prev = items.firstWhere((e) => e.key != s.budgetItemOf(id)).value;
      expect(prev['agorot'], 5000);
      expect(prev['note'], t('b_previous'));
      expect(prev['day'], isNull);
      expect(prev['deleted'], isFalse);
      expect(prev.containsKey('source'), isFalse);
      expect(item(id)['agorot'], 1200);
      final entry = s.docs['entries']!['2026-11_$shopCat']!;
      expect(entry['agorot'], isNull);
      expect(s.outbox.containsKey('entries/2026-11_$shopCat'), isTrue);
      // seuls les achats de l'application comptent dans le total des courses
      expect(s.budgetTotal('2026-11'), 1200);
      // un deuxième achat ne recrée pas la ligne
      final id2 = add('לחם', 'shop_sec_food', agorot: 700);
      s.markBought(id2);
      expect(liveItems(), 3);
    });

    test('_prepareBudget : rien si le budget a déjà des lignes pour ce mois et cette catégorie', () {
      s.docs['entries']!['2026-11_$shopCat'] = {'ym': '2026-11', 'categoryId': shopCat, 'agorot': 5000, 'deleted': false};
      s.docs['items']!['budget_item'] = {'ym': '2026-11', 'categoryId': shopCat, 'agorot': 300, 'deleted': false};
      final id = add('חלב', 'shop_sec_food', agorot: 1200);
      s.markBought(id);
      expect(liveItems(), 2);
      expect(s.docs['entries']!['2026-11_$shopCat']!['agorot'], 5000);
    });

    test('_prepareBudget : rien pour un autre mois, entrée vide ou supprimée', () {
      s.docs['entries']!['2026-10_$shopCat'] = {'ym': '2026-10', 'categoryId': shopCat, 'agorot': 5000, 'deleted': false};
      s.docs['entries']!['2026-11_$shopCat'] = {'ym': '2026-11', 'categoryId': shopCat, 'agorot': null, 'deleted': false};
      final id = add('חלב', 'shop_sec_food', agorot: 1200);
      s.markBought(id);
      expect(liveItems(), 1);
      expect(s.docs['entries']!['2026-10_$shopCat']!['agorot'], 5000);

      s.docs['entries']!['2026-09_$shopCat'] = {'ym': '2026-09', 'categoryId': shopCat, 'agorot': 4000, 'deleted': true};
      final id2 = add('לחם', 'shop_sec_food', agorot: 100);
      s.markBought(id2, date: '2026-09-03');
      expect(liveItems(), 2);
      expect(s.docs['entries']!['2026-09_$shopCat']!['agorot'], 4000);
    });
  });

  group('catégorie au nom du magasin', () {
    test('un achat chez « אושר עד » va dans la catégorie « אושר עד » du budget', () {
      seedBudget();
      s.docs['categories']!['osher'] = expenseCat('אושר עד', 10);
      s.ensureDefaultSections();
      final id = add('טונה', 'shop_sec_food');
      expect(s.budgetCategoryForPurchase('shop_sec_food', ' אושר עד ')!.id, 'osher');
      s.markBought(id, store: 'אושר עד', agorot: 2500);
      expect(item(id)['categoryId'], 'osher');
      expect(item(id)['store'], 'אושר עד');
      expect(item(id)['note'], 'טונה – אושר עד');
    });

    test('magasin sans catégorie : קניות ; section sans budget : rien', () {
      seedBudget();
      s.docs['categories']!['osher'] = expenseCat('אושר עד', 10);
      s.ensureDefaultSections();
      final a = add('שמן זית', 'shop_sec_food');
      s.markBought(a, store: 'רמי לוי', agorot: 3000);
      expect(item(a)['categoryId'], shopCat);
      s.setSectionBudgetCat('shop_sec_clean', '');
      final b = add('אקונומיקה', 'shop_sec_clean');
      s.markBought(b, store: 'אושר עד', agorot: 1000);
      expect(hasItem(b), isFalse);
    });

    test('changer le magasin dans נקנו change la catégorie', () {
      seedBudget();
      s.docs['categories']!['yoh'] = expenseCat('יוחננוף', 11);
      s.ensureDefaultSections();
      final id = add('חלב', 'shop_sec_food');
      s.markBought(id, store: 'שופרסל', agorot: 700);
      expect(item(id)['categoryId'], shopCat);
      s.updateProduct(id, store: 'יוחננוף');
      expect(item(id)['categoryId'], 'yoh');
      expect(item(id)['agorot'], 700);
    });
  });

  group('magasins du budget', () {
    test('stores() fusionne les produits et le champ store des achats du budget', () {
      s.ensureDefaultSections();
      add('חלב', 'shop_sec_food', store: 'רמי לוי');
      add('לחם', 'shop_sec_food', store: ' אושר עד ');
      // achats du budget : saisis à la main ou envoyés par l'application
      s.applyRemote('items', 'm1', {'ym': '2026-11', 'categoryId': 'c', 'agorot': 100, 'note': 'x',
        'store': 'אושר עד', 'deleted': false});
      s.applyRemote('items', 'm2', {'ym': '2026-11', 'categoryId': 'c', 'agorot': 100, 'note': 'x',
        'store': 'יוחננוף  ', 'deleted': false});
      s.applyRemote('items', 'm3', {'ym': '2026-11', 'categoryId': 'c', 'agorot': 100, 'note': 'x',
        'store': 'אושר עד', 'deleted': false});
      s.applyRemote('items', 'm4', {'ym': '2026-11', 'categoryId': 'c', 'agorot': 100, 'note': 'x',
        'store': 'שופרסל', 'deleted': true});
      s.applyRemote('items', 'm5', {'ym': '2026-11', 'categoryId': 'c', 'agorot': 100, 'note': 'x', 'deleted': false});
      s.applyRemote('items', 'm6', {'ym': '2026-11', 'categoryId': 'c', 'agorot': 100, 'store': '  ', 'deleted': false});
      expect(s.stores(), ['אושר עד', 'יוחננוף', 'רמי לוי']); // à égalité : ordre alphabétique
    });
  });

  group('liste des magasins partagée', () {
    test('stores() : liste partagée d\'abord (ordre), puis les autres par usage', () {
      s.ensureDefaultSections();
      s.applyRemote('settings', 'store_b', {'type': 'shop_store', 'name': 'יוחננוף', 'order': 1, 'deleted': false});
      s.applyRemote('settings', 'store_a', {'type': 'shop_store', 'name': ' אושר עד ', 'order': 0, 'deleted': false});
      s.applyRemote('settings', 'store_x', {'type': 'shop_store', 'name': 'ישן', 'order': 2, 'deleted': true});
      add('חלב', 'shop_sec_food', store: 'רמי לוי');
      add('לחם', 'shop_sec_food', store: 'רמי לוי');
      add('ביצים', 'shop_sec_food', store: 'יוחננוף');
      s.applyRemote('items', 'm1', {'ym': '2026-11', 'categoryId': 'c', 'agorot': 1, 'store': 'שופרסל', 'deleted': false});
      expect(s.savedStores(), ['אושר עד', 'יוחננוף']);
      expect(s.stores(), ['אושר עד', 'יוחננוף', 'רמי לוי', 'שופרסל']);
    });

    test('magasin retiré de la liste dans le budget : plus proposé, même s\'il a servi', () {
      s.ensureDefaultSections();
      seedBudget();
      s.applyRemote('settings', 'store_t', {'type': 'shop_store', 'name': 'test magasin', 'order': 0, 'deleted': false});
      final a = add('חלב', 'shop_sec_food');
      s.markBought(a, store: 'test magasin', agorot: 100);
      s.acknowledge(Map.of(s.outbox));
      expect(s.stores(), ['test magasin']);
      // supprimé dans l'application de budget
      s.applyRemote('settings', 'store_t', {'type': 'shop_store', 'name': 'test magasin', 'order': 0, 'deleted': true});
      expect(s.savedStores(), isEmpty);
      expect(s.stores(), isEmpty);
      // retapé ici au moment d'un achat : il revient dans la liste
      final b = add('לחם', 'shop_sec_food');
      s.markBought(b, store: 'test magasin');
      expect(s.stores(), ['test magasin']);
    });

    test('un magasin tapé au moment de l\'achat est ajouté à la liste partagée', () {
      s.ensureDefaultSections();
      seedBudget();
      s.applyRemote('settings', 'store_a', {'type': 'shop_store', 'name': 'אושר עד', 'order': 0, 'deleted': false});
      final a = add('חלב', 'shop_sec_food');
      s.markBought(a, store: ' רמי לוי ', agorot: 500);
      final docs = s.docs['settings']!.entries.where((e) => e.value['type'] == 'shop_store').toList();
      expect(docs.length, 2);
      final added = docs.firstWhere((e) => e.key != 'store_a');
      expect(added.key, startsWith('store_'));
      expect(added.value, {'type': 'shop_store', 'name': 'רמי לוי', 'order': 1, 'deleted': false});
      expect(s.outbox.containsKey('settings/${added.key}'), isTrue);
      expect(item(a)['store'], 'רמי לוי');
      // déjà dans la liste : pas de doublon
      final b = add('לחם', 'shop_sec_food');
      s.markBought(b, store: 'אושר עד');
      s.updateProduct(b, store: 'רמי לוי');
      expect(s.savedStores(), ['אושר עד', 'רמי לוי']);
      // sans magasin : rien d'ajouté
      final c = add('מים', 'shop_sec_food');
      s.markBought(c, store: '  ');
      expect(s.savedStores().length, 2);
    });
  });

  group('historique', () {
    setUp(() {
      s.ensureDefaultSections();
      seedBudget();
    });

    test('chaque achat est gardé, même après « להחזיר לרשימה » et suppression', () {
      final a = add('סבון', 'shop_sec_clean');
      s.markBought(a, store: 'רמי לוי', agorot: 1000, date: '2026-11-03');
      expect(s.history().length, 1);
      final h1 = s.history().first;
      expect([h1.productId, h1.name, h1.sectionId, h1.store, h1.agorot, h1.date],
          [a, 'סבון', 'shop_sec_clean', 'רמי לוי', 1000, '2026-11-03']);
      expect(s.docs['settings']![h1.id]!['type'], 'shop_history');
      s.restore(a);
      expect(s.history().length, 1);
      now = now.add(const Duration(minutes: 1));
      s.markBought(a, store: 'אושר עד', agorot: 1200, date: '2026-11-20');
      expect(s.history().map((h) => h.store), ['אושר עד', 'רמי לוי']);
      expect(s.historyTotal('2026-11'), 2200);
      expect(s.historyTotal('2026-10'), 0);
      s.deleteProduct(a);
      expect(s.history().length, 2);
    });

    test('modifier l\'achat met à jour sa ligne ; « ביטול » la retire', () {
      final a = add('חלב', 'shop_sec_food');
      s.markBought(a, agorot: 500);
      s.updateProduct(a, store: 'שופרסל', agorot: 650, boughtAt: '2026-11-10');
      final h = s.history().single;
      expect([h.store, h.agorot, h.date], ['שופרסל', 650, '2026-11-10']);
      s.undoBought(a);
      expect(s.history(), isEmpty);
      expect(s.docs['settings']![h.id]!['deleted'], isTrue);
    });

    test('supprimer une ligne de l\'historique ne touche pas au budget', () {
      final a = add('חלב', 'shop_sec_food');
      s.markBought(a, agorot: 500);
      final h = s.history().single;
      s.deleteHistory(h.id);
      expect(s.history(), isEmpty);
      expect(s.budgetTotal('2026-11'), 500);
      s.undelete([h.id]);
      expect(s.history().length, 1);
    });
  });

  group('contrat partagé', () {
    test('un achat modifié garde les champs ajoutés par le budget', () {
      s.ensureDefaultSections();
      seedBudget();
      final a = add('חלב', 'shop_sec_food');
      s.markBought(a, store: 'רמי לוי', agorot: 500);
      final iid = s.budgetItemOf(a)!;
      s.acknowledge(Map.of(s.outbox));
      s.applyRemote('items', iid, {...s.docs['items']![iid]!, 'champBudget': 'x', 'updatedAt': '2026-11-29T00:00:00Z'});
      s.updateProduct(a, agorot: 700);
      expect(s.docs['items']![iid]!['champBudget'], 'x');
      expect(s.outbox['items/$iid']!['champBudget'], 'x');
      expect(s.outbox['items/$iid']!.containsKey('updatedAt'), isFalse);
      expect(s.docs['items']![iid]!['agorot'], 700);
    });
  });

  group('photos', () {
    test('ajout, lecture, remplacement et suppression de la photo', () {
      s.ensureDefaultSections();
      final a = add('סיף', 'shop_sec_clean');
      expect(s.productById(a)!.imageId, isNull);
      s.setProductImage(a, Uint8List.fromList([9, 8, 7]));
      final img1 = s.productById(a)!.imageId!;
      expect(s.imageBytes(img1), [9, 8, 7]);
      expect(s.docs['settings']![img1]!['type'], 'shop_image');
      s.setProductImage(a, Uint8List.fromList([1]));
      final img2 = s.productById(a)!.imageId!;
      expect(img2, isNot(img1));
      expect(s.imageBytes(img1), isNull); // plus utilisée : effacée
      expect(s.docs['settings']![img1]!['deleted'], isTrue);
      s.setProductImage(a, null);
      expect(s.productById(a)!.imageId, isNull);
      expect(s.imageBytes(img2), isNull);
    });

    test('photo partagée : pas effacée tant qu\'un autre produit s\'en sert ; mémoire', () {
      s.ensureDefaultSections();
      final a = add('אורז', 'shop_sec_food');
      s.setProductImage(a, Uint8List.fromList([5]));
      final img = s.productById(a)!.imageId!;
      expect(s.memoryFor('אורז')!.imageId, img);
      final b = add('אורז', 'shop_sec_food', agorot: null);
      s.useImage(b, img);
      s.setProductImage(a, null);
      expect(s.imageBytes(img), [5]);
      final c = s.addProduct('אורז', 'shop_sec_food', imageId: img);
      expect(s.productById(c)!.imageId, img);
    });
  });

  group('synchronisation locale', () {
    test('applyRemote ignoré tant qu\'une écriture locale attend ; acknowledge', () {
      s.ensureDefaultSections();
      final id = add('חלב', 'shop_sec_food');
      s.applyRemote('settings', id, {'type': 'shop_product', 'name': 'ancien', 'deleted': false});
      expect(s.productById(id)!.name, 'חלב');
      final sent = {'settings/$id': Map<String, dynamic>.from(s.outbox['settings/$id']!)};
      s.acknowledge(sent);
      expect(s.outbox.containsKey('settings/$id'), isFalse);
      // modifié entre-temps : reste en attente
      final id2 = add('לחם', 'shop_sec_food');
      final sent2 = {'settings/$id2': Map<String, dynamic>.from(s.outbox['settings/$id2']!)};
      s.renameSection('shop_sec_food', 'x');
      s.updateProduct(id2, name: 'לחם שחור');
      s.acknowledge(sent2);
      expect(s.outbox.containsKey('settings/$id2'), isTrue);
    });

    test('onLocalWrite appelé à chaque modification', () {
      var n = 0;
      s.onLocalWrite = () => n++;
      s.ensureDefaultSections();
      expect(n, 1);
      add('חלב', 'shop_sec_food');
      expect(n, 2);
    });
  });
}
