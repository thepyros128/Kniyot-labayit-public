import 'dart:convert';
import 'dart:typed_data';

import 'package:courses_mobile/product_ai.dart';
import 'package:courses_mobile/receipt_ai.dart';
import 'package:courses_mobile/store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

void main() {
  late DateTime now;
  late ShopStore s;

  setUp(() {
    now = DateTime(2026, 11, 27, 10, 0);
    s = ShopStore(clock: () => now);
    s.ensureDefaultSections();
  });

  String add(String name, String sec) {
    now = now.add(const Duration(minutes: 1));
    return s.addProduct(name, sec);
  }

  String js(List<Map<String, dynamic>> products) => jsonEncode({'products': products});

  List<FoundProduct> parse(List<Map<String, dynamic>> products, {List<Product>? toBuy}) =>
      parseProducts(js(products), s.sections(), toBuy ?? s.products());

  group('parseProducts', () {
    test('names cleaned, empty names ignored', () {
      final r = parse([
        {'name': '  חלב  ', 'sectionId': 'shop_sec_food'},
        {'name': '   ', 'sectionId': 'shop_sec_food'},
        {'name': '', 'sectionId': 'shop_sec_food'},
        {'sectionId': 'shop_sec_food'},
        {'name': 'לחם', 'sectionId': 'shop_sec_food'},
      ]);
      expect(r.map((p) => p.name).toList(), ['חלב', 'לחם']);
    });

    test('valid section kept, not uncertain by default', () {
      final r = parse([
        {'name': 'סבון', 'sectionId': 'shop_sec_hygiene'}
      ]);
      expect(r.single.sectionId, 'shop_sec_hygiene');
      expect(r.single.uncertain, isFalse);
    });

    test('uncertain true kept even with a valid section', () {
      final r = parse([
        {'name': 'סבון', 'sectionId': 'shop_sec_hygiene', 'uncertain': true}
      ]);
      expect(r.single.uncertain, isTrue);
    });

    test('unknown section -> falls back to shop_sec_other and uncertain', () {
      final r = parse([
        {'name': 'משהו', 'sectionId': 'nope'},
        {'name': 'אחר'},
      ]);
      expect(r[0].sectionId, 'shop_sec_other');
      expect(r[0].uncertain, isTrue);
      expect(r[1].sectionId, 'shop_sec_other');
      expect(r[1].uncertain, isTrue);
    });

    test('falls back to the last section if shop_sec_other is absent', () {
      final secs = [const Section('a', 'A', 'x', 0, null), const Section('b', 'B', 'x', 1, null)];
      final r = parseProducts(js([
        {'name': 'x', 'sectionId': 'zzz'}
      ]), secs, const []);
      expect(r.single.sectionId, 'b');
      expect(r.single.uncertain, isTrue);
    });

    test('box [100,200,500,600] -> (0.1,0.2,0.5,0.6)', () {
      final r = parse([
        {
          'name': 'x',
          'sectionId': 'shop_sec_food',
          'box': [100, 200, 500, 600]
        }
      ]);
      final b = r.single.box!;
      expect(b.$1, closeTo(0.1, 1e-9));
      expect(b.$2, closeTo(0.2, 1e-9));
      expect(b.$3, closeTo(0.5, 1e-9));
      expect(b.$4, closeTo(0.6, 1e-9));
    });

    test('box with decimal values accepted', () {
      final r = parse([
        {
          'name': 'x',
          'sectionId': 'shop_sec_food',
          'box': [100.5, 200.5, 500.5, 600.5]
        }
      ]);
      expect(r.single.box, isNotNull);
    });

    test('box invalides -> null', () {
      final bad = <dynamic>[
        [1, 2, 3],
        [1, 2, 3, 4, 5],
        [500, 200, 100, 600], // top > bottom
        [100, 600, 500, 200], // left > right
        [100, 200, 100, 600], // zero height
        ['a', 'b', 'c', 'd'],
        [100, 200, 500, '600'],
        [100, 200, 500, null],
        'text',
        null,
      ];
      for (final b in bad) {
        final r = parse([
          {'name': 'x', 'sectionId': 'shop_sec_food', 'box': b}
        ]);
        expect(r.single.box, isNull, reason: 'box $b');
      }
    });

    test('values > 1000 brought down to 1, negative ones to 0', () {
      final r = parse([
        {
          'name': 'x',
          'sectionId': 'shop_sec_food',
          'box': [-50, 100, 5000, 2000]
        }
      ]);
      final b = r.single.box!;
      expect(b.$1, 0.0);
      expect(b.$2, closeTo(0.1, 1e-9));
      expect(b.$3, 1.0);
      expect(b.$4, 1.0);
    });

    test('alreadyInList kept only if the id of a product to buy', () {
      final id = add('חלב', 'shop_sec_food');
      final r = parse([
        {'name': 'חלב', 'sectionId': 'shop_sec_food', 'alreadyInList': id},
        {'name': 'חלב', 'sectionId': 'shop_sec_food', 'alreadyInList': 'shop_p_unknown'},
        {'name': 'חלב', 'sectionId': 'shop_sec_food', 'alreadyInList': ''},
        {'name': 'חלב', 'sectionId': 'shop_sec_food'},
      ]);
      expect(r[0].alreadyInList, id);
      expect(r[1].alreadyInList, isNull);
      expect(r[2].alreadyInList, isNull);
      expect(r[3].alreadyInList, isNull);
    });

    test('quantity always empty (written by the user), even if the AI returns one', () {
      final r = parse([
        {'name': 'a', 'sectionId': 'shop_sec_food', 'qty': '  3 '},
        {'name': 'b', 'sectionId': 'shop_sec_food'},
      ]);
      expect(r[0].qty, '');
      expect(r[1].qty, '');
    });

    test('non-Map entries ignored, products absent -> empty list', () {
      final r = parseProducts(
          jsonEncode({
            'products': [
              'text',
              5,
              {'name': 'ok', 'sectionId': 'shop_sec_food'}
            ]
          }),
          s.sections(),
          const []);
      expect(r.map((p) => p.name).toList(), ['ok']);
      expect(parseProducts('{}', s.sections(), const []), isEmpty);
    });

    test('JSON that is not an object -> ReceiptScanError', () {
      for (final j in ['[]', '"x"', '12', 'null']) {
        expect(() => parseProducts(j, s.sections(), const []),
            throwsA(isA<ReceiptScanError>().having((e) => e.kind, 'kind', 'unreadable')),
            reason: j);
      }
    });

    test('reason: trimmed and kept', () {
      final r = parse([
        {'name': 'שמן', 'sectionId': 'shop_sec_food', 'uncertain': true, 'reason': '  המותג לא ברור  '},
      ]);
      expect(r.single.reason, 'המותג לא ברור');
    });

    test('reason absent with a valid section: empty', () {
      final r = parse([
        {'name': 'חלב', 'sectionId': 'shop_sec_food'},
      ]);
      expect(r.single.reason, '');
      expect(r.single.uncertain, isFalse);
    });

    test('unknown section without reason: non-empty Hebrew reason', () {
      final r = parse([
        {'name': 'חלב', 'sectionId': 'zzz'},
      ]);
      expect(r.single.reason, isNotEmpty);
      expect(r.single.uncertain, isTrue);
    });

    test('reason provided is kept even if the section is unknown', () {
      final r = parse([
        {'name': 'חלב', 'sectionId': 'zzz', 'reason': ' בדיקה '},
      ]);
      expect(r.single.reason, 'בדיקה');
      expect(r.single.uncertain, isTrue);
    });
  });

  group('cropProductPhotoSync', () {
    Uint8List makeJpeg(int w, int h) {
      final im = img.Image(width: w, height: h);
      for (var y = 0; y < h; y++) {
        for (var x = 0; x < w; x++) {
          im.setPixelRgb(x, y, x % 256, y % 256, (x + y) % 256);
        }
      }
      return Uint8List.fromList(img.encodeJpg(im, quality: 90));
    }

    img.Image decode(Uint8List b) {
      final d = img.decodeJpg(b);
      expect(d, isNotNull);
      return d!;
    }

    int longest(img.Image i) => i.width > i.height ? i.width : i.height;

    test('cropping: smaller than the original and <= 480 px', () {
      final src = makeJpeg(1000, 800);
      final out = cropProductPhotoSync((src, (0.1, 0.2, 0.6, 0.7)));
      final d = decode(out);
      expect(d.width < 1000 || d.height < 800, isTrue);
      expect(d.width * d.height, lessThan(1000 * 800));
      expect(longest(d), lessThanOrEqualTo(480));
    });

    test('cropping keeps the approximate aspect ratio of the area', () {
      final src = makeJpeg(1000, 800);
      // area 500 x 400 px (+ 8% margin) -> wider than tall
      final d = decode(cropProductPhotoSync((src, (0.25, 0.25, 0.75, 0.75))));
      expect(d.width, greaterThan(d.height));
      expect(longest(d), lessThanOrEqualTo(480));
    });

    test('box null: whole photo downsized to <= 480', () {
      final src = makeJpeg(1000, 800);
      final d = decode(cropProductPhotoSync((src, null)));
      expect(d.width, 480);
      expect(d.height, closeTo(384, 2));
    });

    test('portrait photo: height limited to 480', () {
      final src = makeJpeg(600, 1200);
      final d = decode(cropProductPhotoSync((src, null)));
      expect(d.height, 480);
      expect(d.width, closeTo(240, 2));
    });

    test('small photo without box: size unchanged', () {
      final src = makeJpeg(200, 100);
      final d = decode(cropProductPhotoSync((src, null)));
      expect(d.width, 200);
      expect(d.height, 100);
    });

    test('tiny box: valid JPEG anyway', () {
      final src = makeJpeg(1000, 800);
      final out = cropProductPhotoSync((src, (0.5, 0.5, 0.501, 0.501)));
      final d = decode(out);
      expect(d.width, greaterThan(0));
      expect(longest(d), lessThanOrEqualTo(480));
    });

    test('bytes that are not an image: returned as is', () {
      final junk = Uint8List.fromList([1, 2, 3, 4, 5, 6, 7, 8]);
      final out = cropProductPhotoSync((junk, (0.1, 0.1, 0.5, 0.5)));
      expect(out, junk);
    });
  });

  group('scanProducts', () {
    test('without Gemini key: ReceiptScanError "key"', () async {
      expect(receiptScanAvailable, isFalse);
      await expectLater(
        scanProducts(Uint8List.fromList([1, 2, 3]), s),
        throwsA(isA<ReceiptScanError>().having((e) => e.kind, 'kind', 'key')),
      );
    });
  });
}
