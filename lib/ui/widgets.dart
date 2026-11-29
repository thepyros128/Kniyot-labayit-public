import 'dart:async';

import 'package:flutter/material.dart';

import '../money.dart';
import '../texts.dart';
import 'theme.dart';

/// Texte hébreu : ordre de lecture de droite à gauche, aligné à gauche.
class HText extends StatelessWidget {
  const HText(this.text, {super.key, this.style, this.maxLines, this.overflow});
  final String text;
  final TextStyle? style;
  final int? maxLines;
  final TextOverflow? overflow;

  @override
  Widget build(BuildContext context) => Text(text,
      textDirection: TextDirection.rtl,
      textAlign: TextAlign.left,
      style: style,
      maxLines: maxLines,
      overflow: overflow);
}

/// Montant « 1,234.00 ₪ » (rouge si négatif quand [colored]).
class AmountText extends StatelessWidget {
  const AmountText(this.agorot, {super.key, this.style, this.colored = false});
  final int? agorot;
  final TextStyle? style;
  final bool colored;

  @override
  Widget build(BuildContext context) {
    final a = agorot ?? 0;
    Color? color;
    if (colored) color = a < 0 ? pal(context).red : (a > 0 ? pal(context).green : null);
    return Text(formatAmount(a),
        textDirection: TextDirection.ltr, style: (style ?? const TextStyle()).copyWith(color: color));
  }
}

class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 18, bottom: 6),
        child: HText(text,
            style: Theme.of(context).textTheme.titleMedium?.copyWith(color: pal(context).accent, fontWeight: FontWeight.bold)),
      );
}

class Note extends StatelessWidget {
  const Note(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: HText(text, style: Theme.of(context).textTheme.bodySmall?.copyWith(color: pal(context).muted)),
      );
}

// ------------------------------------------------------------- dialogues
Future<void> info(BuildContext context, String message, {String? title}) => showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        title: title == null ? null : HText(title),
        content: SingleChildScrollView(child: HText(message)),
        actions: [TextButton(onPressed: () => Navigator.pop(c), child: HText(t('ok')))],
      ),
    );

/// Question avec des boutons ; renvoie la clé du bouton choisi (null si fermé).
Future<String?> ask(BuildContext context, String message, List<(String, String)> buttons, {String? title}) =>
    showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: title == null ? null : HText(title),
        content: SingleChildScrollView(child: HText(message)),
        actions: [
          for (final (key, label) in buttons) TextButton(onPressed: () => Navigator.pop(c, key), child: HText(label))
        ],
      ),
    );

Future<bool> confirm(BuildContext context, String message, {String? yes, String? no}) async =>
    await ask(context, message, [('no', no ?? t('cancel')), ('yes', yes ?? t('yes'))]) == 'yes';

Future<String?> askText(BuildContext context, String title,
    {String initial = '', String? hint, String? message, bool number = false}) {
  final ctl = TextEditingController(text: initial);
  return showDialog<String>(
    context: context,
    builder: (c) => AlertDialog(
      title: HText(title),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (message != null) Padding(padding: const EdgeInsets.only(bottom: 12), child: HText(message)),
          TextField(
            controller: ctl,
            autofocus: true,
            textDirection: number ? TextDirection.ltr : TextDirection.rtl,
            textAlign: TextAlign.left,
            keyboardType: number ? const TextInputType.numberWithOptions(decimal: true, signed: true) : null,
            decoration: InputDecoration(hintText: hint, border: const OutlineInputBorder()),
            onSubmitted: (v) => Navigator.pop(c, v.trim()),
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c), child: HText(t('cancel'))),
        FilledButton(onPressed: () => Navigator.pop(c, ctl.text.trim()), child: HText(t('ok'))),
      ],
    ),
  );
}

void toast(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: HText(message)));
}

class Panel extends StatelessWidget {
  const Panel({super.key, this.title, required this.child, this.padding = const EdgeInsets.all(14)});
  final String? title;
  final Widget child;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => Card(
        child: Padding(
          padding: padding,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
            if (title != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: HText(title!, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
              ),
            child,
          ]),
        ),
      );
}

/// Ligne « libellé ………… montant ».
class AmountLine extends StatelessWidget {
  const AmountLine(this.label, this.value, {super.key, this.colored = false, this.bold = false, this.big = false});
  final String label;
  final int value;
  final bool colored;
  final bool bold;
  final bool big;

  @override
  Widget build(BuildContext context) {
    final st = TextStyle(fontWeight: bold ? FontWeight.bold : null, fontSize: big ? 20 : null);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(children: [
        Expanded(child: HText(label, style: TextStyle(color: pal(context).muted, fontWeight: bold ? FontWeight.w600 : null))),
        AmountText(value, colored: colored, style: st),
      ]),
    );
  }
}

/// Champ de montant générique (onglets) : enregistre à chaque frappe une valeur valide.
class MoneyField extends StatefulWidget {
  const MoneyField({super.key, required this.value, required this.onValue, this.label, this.dense = false});
  final int? value;
  final ValueChanged<int?> onValue;
  final String? label;
  final bool dense;

  @override
  State<MoneyField> createState() => _MoneyFieldState();
}

class _MoneyFieldState extends State<MoneyField> {
  late final TextEditingController _ctl;
  final _focus = FocusNode();
  bool _invalid = false;
  int? _last;

  String _display(int? v) => v == null ? '' : formatAmount(v, symbol: false);

  @override
  void initState() {
    super.initState();
    _last = widget.value;
    _ctl = TextEditingController(text: _display(widget.value));
    _focus.addListener(() {
      if (!_focus.hasFocus && mounted) {
        setState(() {
          _invalid = false;
          _ctl.text = _display(_last);
        });
      }
    });
  }

  @override
  void didUpdateWidget(MoneyField old) {
    super.didUpdateWidget(old);
    if (!_focus.hasFocus && widget.value != _last) {
      _last = widget.value;
      _ctl.text = _display(widget.value);
    }
  }

  @override
  void dispose() {
    _focus.dispose();
    _ctl.dispose();
    super.dispose();
  }

  void _changed(String text) {
    int? v;
    try {
      v = parseExpression(text);
    } on InvalidAmount {
      setState(() => _invalid = true);
      return;
    }
    if (_invalid) setState(() => _invalid = false);
    if (v != _last) {
      _last = v;
      widget.onValue(v);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = pal(context);
    return TextField(
      controller: _ctl,
      focusNode: _focus,
      keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
      textDirection: TextDirection.ltr,
      textAlign: TextAlign.left,
      onChanged: _changed,
      decoration: InputDecoration(
        isDense: true,
        labelText: widget.label,
        filled: true,
        fillColor: _invalid ? p.invalidBg : p.field,
        suffixText: '₪',
        errorText: _invalid ? t('invalid') : null,
        contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: widget.dense ? 8 : 12),
      ),
    );
  }
}

/// Petit délai pour regrouper des actions rapides.
class Debouncer {
  Debouncer(this.delay);
  final Duration delay;
  Timer? _t;
  void call(VoidCallback f) {
    _t?.cancel();
    _t = Timer(delay, f);
  }
}
