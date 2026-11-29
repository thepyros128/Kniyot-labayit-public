/// Montants exacts : tout est stocké en agorot entières (1 ₪ = 100 agorot).
/// Aucun calcul n'utilise de nombres à virgule flottante.
library;

class InvalidAmount implements Exception {
  final String text;
  InvalidAmount(this.text);
  @override
  String toString() => 'InvalidAmount($text)';
}

final _spaces = RegExp(r'[    ]');
final _valid = RegExp(r'^-?\d+(?:[.,]\d{1,2})?$');
final _thousandsComma = RegExp(r'^-?\d{1,3}(?:,\d{3})+(?:\.\d{1,2})?$');

String _clean(String s) => s
    .replaceAll('₪', '')
    .replaceAll('‎', '')
    .replaceAll('‏', '')
    .replaceAll(_spaces, '');

/// Convertit une saisie en agorot ; renvoie null pour une case vide.
/// Accepte « 12000 », « 12 000 », « 12000,50 », « 12000.5 », « 12,000.50 ».
int? parseAmount(String? text) {
  if (text == null) return null;
  var s = _clean(text.trim());
  if (s.isEmpty) return null;
  if (s.startsWith('+')) s = s.substring(1);
  if (_thousandsComma.hasMatch(s)) s = s.replaceAll(',', '');
  if (!_valid.hasMatch(s)) throw InvalidAmount(text);
  s = s.replaceAll(',', '.');
  final negative = s.startsWith('-');
  if (negative) s = s.substring(1);
  final parts = s.split('.');
  final whole = BigInt.parse(parts[0]);
  var frac = parts.length > 1 ? parts[1] : '';
  frac = frac.padRight(2, '0');
  var value = whole * BigInt.from(100) + BigInt.parse(frac);
  if (value > BigInt.from(10).pow(13)) throw InvalidAmount(text);
  final v = value.toInt();
  return negative ? -v : v;
}

/// Comme parseAmount, avec additions et soustractions : « 1200+350 », « 1 200 + 350,50 - 20 ».
/// Un signe en fin de saisie (« 1200+ », pendant la frappe) est ignoré.
int? parseExpression(String? text) {
  if (text == null) return null;
  var s = _clean(text).replaceAll('−', '-');
  if (s.isEmpty) return null;
  while (s.isNotEmpty && (s.endsWith('+') || s.endsWith('-'))) {
    s = s.substring(0, s.length - 1);
  }
  if (s.isEmpty) return null;
  // découpe en termes signés
  final terms = <String>[];
  final ops = <String>[];
  var current = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    final ch = s[i];
    if ((ch == '+' || ch == '-') && i > 0) {
      terms.add(current.toString());
      ops.add(ch);
      current = StringBuffer();
    } else {
      current.write(ch);
    }
  }
  terms.add(current.toString());
  if (terms.any((t) => t.isEmpty || t == '-')) throw InvalidAmount(text);
  var total = parseAmount(terms[0]);
  if (total == null) throw InvalidAmount(text);
  for (var i = 0; i < ops.length; i++) {
    final v = parseAmount(terms[i + 1]);
    if (v == null || terms[i + 1].startsWith('-')) throw InvalidAmount(text);
    total = ops[i] == '+' ? total! + v : total! - v;
  }
  return total;
}

String _group(int n) {
  final s = n.toString();
  final b = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) b.write(',');
    b.write(s[i]);
  }
  return b.toString();
}

/// « 12,000.00 ₪ » ; un montant vide vaut 0.
String formatAmount(int? agorot, {bool symbol = true}) {
  final a = agorot ?? 0;
  final sign = a < 0 ? '-' : '';
  final abs = a.abs();
  final s = '$sign${_group(abs ~/ 100)}.${(abs % 100).toString().padLeft(2, '0')}';
  return symbol ? '$s ₪' : s;
}

/// Format d'édition : « 12000.50 » (vide si null).
String formatPlain(int? agorot) {
  if (agorot == null) return '';
  final sign = agorot < 0 ? '-' : '';
  final abs = agorot.abs();
  return '$sign${abs ~/ 100}.${(abs % 100).toString().padLeft(2, '0')}';
}

/// Montant pour Excel : nombre décimal (12000.5).
double toDecimal(int agorot) => agorot / 100;
