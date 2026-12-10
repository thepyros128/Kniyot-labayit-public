/// Shopping list from a photo: the user photographs what needs to be bought (one or
/// several products), Gemini recognises each product, suggests its section and
/// indicates where it is in the photo (to make it the product's photo).
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:image/image.dart' as img;

import 'receipt_ai.dart';
import 'store.dart';

/// A product recognised in the photo (before verification).
class FoundProduct {
  final String name;
  /// Always empty: the user writes the quantity themselves.
  final String qty;
  final String sectionId;
  /// Area of the product in the photo: (top, left, bottom, right) between 0 and 1, or null.
  final (double, double, double, double)? box;
  final bool uncertain;
  /// This product is already in the "to buy" list (id), to avoid a duplicate.
  final String? alreadyInList;
  /// Why the AI is unsure (short sentence in Hebrew), '' otherwise.
  final String reason;
  const FoundProduct(this.name, this.qty, this.sectionId, this.box, this.uncertain, this.alreadyInList,
      {this.reason = ''});
}

String _prompt(List<Section> sections, List<Product> toBuy, List<String> known) {
  final secs = sections.map((s) => '- ${s.id}: ${s.name}').join('\n');
  final list = toBuy.isEmpty ? '(empty)' : toBuy.map((p) => '- ${p.id}: ${p.name}').join('\n');
  final names = known.isEmpty ? '(none)' : known.take(300).join(' | ');
  return '''
This photo shows one or more products that an Israeli household needs to BUY AGAIN (shopping list).
Spot each different visible product (ignore furniture, hands, the background).

For each product return:
- name: name of the product in Hebrew, as it is written on a shopping list in Israel, with the brand and the variant if they can be seen (e.g. "סיף קרם לימון", "אורז בסמטי סוגת", "שמפו הד אנד שולדרס"). If it is the same product as one of these products already known to the household, reuse its name exactly: $names
Several identical copies of the same product = a single element (the quantity will be chosen by the user).
- sectionId: the household section that fits best, among:
$secs
- box: position of the product in the photo [top, left, bottom, right], each value between 0 and 1000
- alreadyInList: if this product is already in the shopping list below, its id, otherwise '':
$list
- uncertain: true if the product is hard to recognise or if the section is doubtful
- reason: if uncertain is true, explain in one short sentence IN HEBREW what is doubtful and what the user should check (e.g. « המותג לא נראה בבירור – אולי שמן קנולה ואולי שמן חמניות »), otherwise ''
''';
}

Map<String, dynamic> _schema(List<Section> sections) => {
      'type': 'OBJECT',
      'properties': {
        'products': {
          'type': 'ARRAY',
          'items': {
            'type': 'OBJECT',
            'properties': {
              'name': {'type': 'STRING'},
              'sectionId': {'type': 'STRING', 'enum': [for (final s in sections) s.id]},
              'box': {'type': 'ARRAY', 'items': {'type': 'NUMBER'}},
              'alreadyInList': {'type': 'STRING'},
              'uncertain': {'type': 'BOOLEAN'},
              'reason': {'type': 'STRING'},
            },
            'required': ['name', 'sectionId'],
          },
        },
      },
      'required': ['products'],
    };

/// Parses the AI's JSON response (exposed for the tests).
List<FoundProduct> parseProducts(String json, List<Section> sections, List<Product> toBuy) {
  final data = jsonDecode(json);
  if (data is! Map) throw const ReceiptScanError('unreadable', 'response is not JSON');
  final secIds = sections.map((s) => s.id).toSet();
  final fallback = sections.isEmpty ? '' : (secIds.contains('shop_sec_other') ? 'shop_sec_other' : sections.last.id);
  final listIds = toBuy.map((p) => p.id).toSet();
  final out = <FoundProduct>[];
  final raw = data['products'];
  for (final it in (raw is List ? raw : const [])) {
    if (it is! Map) continue;
    final name = (it['name'] ?? '').toString().trim();
    if (name.isEmpty) continue;
    final sec = (it['sectionId'] ?? '').toString();
    final already = (it['alreadyInList'] ?? '').toString();
    (double, double, double, double)? box;
    final b = it['box'];
    if (b is List && b.length == 4 && b.every((v) => v is num)) {
      double n(int i) => ((b[i] as num).toDouble() / 1000).clamp(0.0, 1.0).toDouble();
      if (n(2) > n(0) && n(3) > n(1)) box = (n(0), n(1), n(2), n(3));
    }
    out.add(FoundProduct(
      name,
      '', // the quantity is always written by the user
      secIds.contains(sec) ? sec : fallback,
      box,
      it['uncertain'] == true || !secIds.contains(sec),
      listIds.contains(already) ? already : null,
      reason: _reason(it['reason'], secIds.contains(sec)),
    ));
  }
  return out;
}

String _reason(Object? r, bool sectionOk) {
  final s = (r ?? '').toString().trim();
  if (s.isNotEmpty) return s;
  return sectionOk ? '' : 'לא ברור לאיזה מדור המוצר שייך – כדאי לבחור מדור.';
}

/// Recognises the products in a photo (already prepared by [prepareReceiptImage]).
Future<List<FoundProduct>> scanProducts(Uint8List jpeg, ShopStore store, {http.Client? client}) {
  final sections = store.sections();
  final toBuy = store.products();
  return askGemini(
    _prompt(sections, toBuy, store.memories().keys.toList()),
    [jpeg],
    _schema(sections),
    (text) => parseProducts(text, sections, toBuy),
    client: client,
  );
}

/// Photo of a product cut out of the overall photo — the one sent to the AI,
/// already prepared, since the positions refer to it — with a small margin,
/// in the format of product photos (480 px, JPEG).
Future<Uint8List> cropProductPhoto(Uint8List jpeg, (double, double, double, double)? box) =>
    compute(cropProductPhotoSync, (jpeg, box));

/// Synchronous version (exposed for the tests).
Uint8List cropProductPhotoSync((Uint8List, (double, double, double, double)?) a) {
  final (bytes, box) = a;
  var im = img.decodeImage(bytes);
  if (im == null) return bytes;
  if (box != null) {
    final (top, left, bottom, right) = box;
    final mh = (bottom - top) * 0.08, mw = (right - left) * 0.08;
    final y0 = ((top - mh).clamp(0.0, 1.0) * im.height).round();
    final y1 = ((bottom + mh).clamp(0.0, 1.0) * im.height).round();
    final x0 = ((left - mw).clamp(0.0, 1.0) * im.width).round();
    final x1 = ((right + mw).clamp(0.0, 1.0) * im.width).round();
    if (x1 - x0 > 8 && y1 - y0 > 8) im = img.copyCrop(im, x: x0, y: y0, width: x1 - x0, height: y1 - y0);
  }
  if (im.width > 480 || im.height > 480) {
    im = im.width >= im.height ? img.copyResize(im, width: 480) : img.copyResize(im, height: 480);
  }
  return Uint8List.fromList(img.encodeJpg(im, quality: 70));
}
