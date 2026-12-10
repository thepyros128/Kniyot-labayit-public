/// Reading a receipt from a photo, with the Gemini AI (free tier).
///
/// The key is supplied at build time (--dart-define=GEMINI_API_KEY=...); without a
/// key, the feature is simply unavailable. Several models are tried one after
/// the other (some are sometimes overloaded or withdrawn).
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:image/image.dart' as img;

import 'config.dart';
import 'store.dart';

const receiptModels = [
  'gemini-3-flash-preview',
  'gemini-flash-latest',
  'gemini-flash-lite-latest',
  'gemini-3.1-flash-lite-preview',
];

bool get receiptScanAvailable => geminiApiKey.isNotEmpty;

/// A line read from the receipt (before verification).
class ScanLine {
  final String name;
  final String qty;
  final int? agorot;
  final String sectionId;
  final String? listProductId;
  final bool uncertain;
  /// Why the AI is unsure (short sentence in Hebrew), '' otherwise.
  final String reason;
  const ScanLine(this.name, this.qty, this.agorot, this.sectionId, this.listProductId, this.uncertain,
      {this.reason = ''});
}

class ReceiptScan {
  final String store;
  /// 'YYYY-MM-DD' or '' if unreadable.
  final String date;
  /// Amount paid printed on the receipt (agorot), if read.
  final int? total;
  final List<ScanLine> lines;
  const ReceiptScan(this.store, this.date, this.total, this.lines);

  int get linesTotal => lines.fold(0, (s, l) => s + (l.agorot ?? 0));
}

class ReceiptScanError implements Exception {
  /// 'quota' (free limit reached), 'network', 'key', 'unreadable', 'busy'
  final String kind;
  final String detail;
  const ReceiptScanError(this.kind, [this.detail = '']);
  @override
  String toString() => 'ReceiptScanError($kind: $detail)';
}

// ------------------------------------------------------------------ images
/// Crops (fractions 0..1 at the top and bottom), downsizes and recompresses a photo.
/// The bottom of a receipt (card, transaction numbers) can thus be removed
/// before sending.
Future<Uint8List> prepareReceiptImage(Uint8List bytes, {double cropTop = 0, double cropBottom = 0}) =>
    compute(_prepare, (bytes, cropTop, cropBottom));

Uint8List _prepare((Uint8List, double, double) a) {
  final (bytes, top, bottom) = a;
  var im = img.decodeImage(bytes);
  if (im == null) return bytes;
  im = img.bakeOrientation(im);
  final y0 = (im.height * top.clamp(0, 0.9)).round();
  final y1 = (im.height * (1 - bottom.clamp(0, 0.9))).round();
  if (y1 - y0 > 20 && (y0 > 0 || y1 < im.height)) {
    im = img.copyCrop(im, x: 0, y: y0, width: im.width, height: y1 - y0);
  }
  const maxSide = 1800;
  if (im.width > maxSide || im.height > maxSide) {
    im = im.width >= im.height ? img.copyResize(im, width: maxSide) : img.copyResize(im, height: maxSide);
  }
  return Uint8List.fromList(img.encodeJpg(im, quality: 82));
}

// ------------------------------------------------------------------ reading
String _prompt(List<Section> sections, List<Product> toBuy, List<String> stores) {
  final secs = sections.map((s) => '- ${s.id}: ${s.name}').join('\n');
  final list = toBuy.isEmpty ? '(empty)' : toBuy.map((p) => '- ${p.id}: ${p.name}').join('\n');
  final known = stores.isEmpty ? '(none)' : stores.join(', ');
  return '''
You are reading an Israeli (Hebrew) shopping receipt. The images are pieces of the SAME receipt, in order; they may overlap: never count the same line twice.

Return:
- store: the name of the store (brand), short. If it matches one of these known stores, write it exactly as they are written: $known
- date: purchase date in the format YYYY-MM-DD ('' if unreadable)
- total: total amount paid in shekels (0 if unreadable)
- items: one element per product bought:
  - name: name of the product in Hebrew, clear (expand obvious abbreviations, keep the brand)
  - qty: quantity if useful, e.g. "2", "0.955 ק\"ג", "25" ('' otherwise)
  - price: FINAL price paid for this product in shekels: discounts (הנחה) deducted from the product concerned, deposits (פקדון) added to the drink concerned. Identical repeated lines = a single element with the quantity and the total price.
  - sectionId: the household section that fits best, among:
$secs
  - listProductId: if this product clearly matches one of these products of the shopping list, its id, otherwise '':
$list
  - uncertain: true if the line is hard to read or if the classification is doubtful
  - reason: if uncertain is true, explain in one short sentence IN HEBREW what is doubtful and what the user should check (e.g. « המחיר מטושטש בקבלה – כדאי לבדוק את הסכום », « שם המוצר מקוצר – ייתכן שזה ... »), otherwise ''
Never include payment, card, VAT, total or change lines. The sum of the price values must equal the total paid.
''';
}

Map<String, dynamic> _schema(List<Section> sections) => {
      'type': 'OBJECT',
      'properties': {
        'store': {'type': 'STRING'},
        'date': {'type': 'STRING'},
        'total': {'type': 'NUMBER'},
        'items': {
          'type': 'ARRAY',
          'items': {
            'type': 'OBJECT',
            'properties': {
              'name': {'type': 'STRING'},
              'qty': {'type': 'STRING'},
              'price': {'type': 'NUMBER'},
              'sectionId': {'type': 'STRING', 'enum': [for (final s in sections) s.id]},
              'listProductId': {'type': 'STRING'},
              'uncertain': {'type': 'BOOLEAN'},
              'reason': {'type': 'STRING'},
            },
            'required': ['name', 'price', 'sectionId'],
          },
        },
      },
      'required': ['store', 'date', 'total', 'items'],
    };

int? _agorot(Object? v) {
  if (v is num) return (v * 100).round();
  if (v is String) {
    final d = double.tryParse(v.replaceAll(',', '.').replaceAll('₪', '').trim());
    return d == null ? null : (d * 100).round();
  }
  return null;
}

/// Parses the AI's JSON response (exposed for the tests).
ReceiptScan parseScan(String json, List<Section> sections, List<Product> toBuy) {
  final data = jsonDecode(json);
  if (data is! Map) throw const ReceiptScanError('unreadable', 'response is not JSON');
  final secIds = sections.map((s) => s.id).toSet();
  final fallback = sections.isEmpty ? '' : (secIds.contains('shop_sec_other') ? 'shop_sec_other' : sections.last.id);
  final listIds = toBuy.map((p) => p.id).toSet();
  final lines = <ScanLine>[];
  final raw = data['items'];
  for (final it in (raw is List ? raw : const [])) {
    if (it is! Map) continue;
    final name = (it['name'] ?? '').toString().trim();
    if (name.isEmpty) continue;
    final sec = (it['sectionId'] ?? '').toString();
    final lp = (it['listProductId'] ?? '').toString();
    lines.add(ScanLine(
      name,
      (it['qty'] ?? '').toString().trim(),
      _agorot(it['price']),
      secIds.contains(sec) ? sec : fallback,
      listIds.contains(lp) ? lp : null,
      it['uncertain'] == true || !secIds.contains(sec),
      reason: (it['reason'] ?? '').toString().trim().isNotEmpty
          ? (it['reason'] ?? '').toString().trim()
          : (secIds.contains(sec) ? '' : 'לא ברור לאיזה מדור המוצר שייך – כדאי לבחור מדור.'),
    ));
  }
  var date = (data['date'] ?? '').toString().trim();
  if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(date)) date = '';
  final total = _agorot(data['total']);
  return ReceiptScan((data['store'] ?? '').toString().trim(), date, total == 0 ? null : total, lines);
}

/// Sends the photos (already prepared) to Gemini and returns the receipt read.
Future<ReceiptScan> scanReceipt(List<Uint8List> jpegs, ShopStore store, {http.Client? client}) async {
  final sections = store.sections();
  final toBuy = store.products();
  return askGemini(
    _prompt(sections, toBuy, store.stores()),
    jpegs,
    _schema(sections),
    (text) => parseScan(text, sections, toBuy),
    client: client,
  );
}

/// Generic call to Gemini: a text, JPEG photos, a JSON response enforced
/// by [schema], parsed by [parse]. Tries the models of [receiptModels] one after
/// the other. Errors: [ReceiptScanError].
Future<T> askGemini<T>(String prompt, List<Uint8List> jpegs, Map<String, dynamic> schema, T Function(String) parse,
    {http.Client? client}) async {
  if (!receiptScanAvailable) throw const ReceiptScanError('key', 'no key');
  final body = jsonEncode({
    'contents': [
      {
        'parts': [
          {'text': prompt},
          for (final j in jpegs) {'inline_data': {'mime_type': 'image/jpeg', 'data': base64Encode(j)}},
        ]
      }
    ],
    'generationConfig': {
      'responseMimeType': 'application/json',
      'responseSchema': schema,
      'temperature': 0,
    },
  });
  final c = client ?? http.Client();
  ReceiptScanError? last;
  try {
    for (final model in receiptModels) {
      try {
        final r = await c
            .post(Uri.parse('https://generativelanguage.googleapis.com/v1beta/models/$model:generateContent'),
                headers: {'Content-Type': 'application/json', 'x-goog-api-key': geminiApiKey}, body: body)
            .timeout(const Duration(seconds: 90));
        if (r.statusCode == 200) {
          final data = jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
          final cands = data['candidates'] as List?;
          final first = (cands == null || cands.isEmpty) ? null : cands.first as Map?;
          final parts = (first?['content'] as Map?)?['parts'] as List?;
          final text = parts?.map((p) => (p as Map)['text'] ?? '').join() ?? '';
          if (text.trim().isEmpty) {
            last = const ReceiptScanError('unreadable', 'empty response');
            continue;
          }
          return parse(text);
        }
        if (r.statusCode == 429) {
          last = const ReceiptScanError('quota');
          continue;
        }
        if (r.statusCode == 400 && r.body.contains('API_KEY')) throw const ReceiptScanError('key', 'key rejected');
        if (r.statusCode == 401 || r.statusCode == 403) throw ReceiptScanError('key', 'HTTP ${r.statusCode}');
        last = ReceiptScanError('busy', 'HTTP ${r.statusCode} ($model)');
      } on TimeoutException {
        last = ReceiptScanError('busy', 'timed out ($model)');
      } on SocketException catch (e) {
        throw ReceiptScanError('network', e.message);
      } on http.ClientException catch (e) {
        throw ReceiptScanError('network', e.message);
      } on FormatException catch (e) {
        last = ReceiptScanError('unreadable', e.message);
      }
    }
  } finally {
    if (client == null) c.close();
  }
  throw last ?? const ReceiptScanError('busy');
}

/// Matches the store read to a known store (e.g. "אושר עד בע"מ סניף 12" → "אושר עד").
String matchStore(String read, List<String> known) {
  final r = read.trim();
  if (r.isEmpty) return r;
  String norm(String s) => s.replaceAll(RegExp(r'''["'״׳.\-]'''), '').replaceAll(RegExp(r'\s+'), ' ').trim();
  final nr = norm(r);
  for (final k in known) {
    if (norm(k) == nr) return k;
  }
  String? best;
  for (final k in known) {
    final nk = norm(k);
    if (nk.isEmpty) continue;
    if (nr.contains(nk) || nk.contains(nr)) {
      if (best == null || nk.length > norm(best).length) best = k;
    }
  }
  return best ?? r;
}
