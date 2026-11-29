import 'package:flutter/material.dart';

import '../money.dart';
import '../store.dart';
import '../texts.dart';
import 'auto_field.dart';
import 'photo.dart';
import 'section_card.dart';
import 'theme.dart';
import 'widgets.dart';

/// Onglet « נקנו » : produits achetés, groupés par date d'achat.
class BoughtPage extends StatelessWidget {
  const BoughtPage({super.key, required this.store});
  final ShopStore store;

  static const _key = 'collapsed_bought_';

  void _snack(BuildContext context, String text, {VoidCallback? onUndo}) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: HText(text),
        action: onUndo == null ? null : SnackBarAction(label: t('undo'), onPressed: onUndo),
      ));
  }

  void _restore(BuildContext context, Product p) {
    store.restore(p.id);
    _snack(context, t('bo_restored', {'n': p.name}));
  }

  Future<void> _action(BuildContext context, Product p, String a) async {
    switch (a) {
      case 'edit':
        await showDialog<void>(context: context, builder: (c) => _EditBoughtDialog(store: store, product: p));
      case 'delete':
        store.deleteProduct(p.id);
        _snack(context, t('p_deleted'), onUndo: () => store.undelete([p.id]));
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final p = pal(context);
        final items = store.bought();
        final secs = store.sections();
        if (items.isEmpty && secs.isEmpty) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(32),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Icon(Icons.check_circle_outline, size: 56, color: p.muted),
                const SizedBox(height: 12),
                HText(t('bo_empty'), style: TextStyle(color: p.muted, fontSize: 16)),
              ]),
            ),
          );
        }
        final collapsed = collapsedSections(store, _key);
        final children = <Widget>[Note(t('bo_note'))];
        for (final s in secs) {
          final mine = [for (final i in items) if (displaySectionId(secs, i.sectionId) == s.id) i];
          final rows = <Widget>[];
          String? lastDate;
          for (final item in mine) {
            final d = item.boughtAt ?? '';
            if (d != lastDate) {
              lastDate = d;
              rows.add(const Divider(height: 1));
              rows.add(Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: HText(showDate(d),
                    style: TextStyle(color: p.accent, fontWeight: FontWeight.bold, fontSize: 13)),
              ));
            }
            rows.add(_tile(context, item));
          }
          children.add(SectionCard(
            section: s,
            count: mine.length,
            collapsed: collapsed.contains(s.id),
            onToggle: () => toggleCollapsedSection(store, _key, s.id),
            children: rows,
          ));
        }
        return ListView(padding: const EdgeInsets.fromLTRB(12, 8, 12, 32), children: children);
      },
    );
  }

  Widget _tile(BuildContext context, Product item) {
    final p = pal(context);
    final small = TextStyle(fontSize: 12, color: p.muted);
    final inBudget = store.budgetAmountOf(item.id);
    final cat = store.budgetCategoryNameOf(item.id);
    final details = [item.store].where((e) => e.trim().isNotEmpty).join(' · ');
    final img = store.imageBytes(item.imageId);
    return Padding(
        padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (img != null) ...[PhotoThumb(bytes: img), const SizedBox(width: 10)],
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                HText(item.name, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                if (details.isNotEmpty) HText(details, style: small),
                if (inBudget != null)
                  Wrap(spacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
                    Icon(Icons.check_circle_outline, size: 14, color: p.green),
                    HText(t('bo_in_budget', {'c': cat ?? ''}), style: small),
                    AmountText(inBudget, style: small),
                  ])
                else if (item.agorot != null)
                  HText(t('bo_not_budget'), style: small),
              ]),
            ),
            if (item.agorot != null)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: AmountText(item.agorot, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
              ),
            PopupMenuButton<String>(
              onSelected: (a) => _action(context, item, a),
              itemBuilder: (_) => [
                PopupMenuItem(value: 'edit', child: HText(t('bo_edit'))),
                PopupMenuItem(value: 'delete', child: HText(t('bo_delete'), style: TextStyle(color: p.red))),
              ],
            ),
          ]),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              onPressed: () => _restore(context, item),
              icon: const Icon(Icons.replay),
              label: HText(t('bo_restore')),
            ),
          ),
        ]),
    );
  }
}

/// Modification d'un achat : magasin, prix et date (le budget est mis à jour aussi).
class _EditBoughtDialog extends StatefulWidget {
  const _EditBoughtDialog({required this.store, required this.product});
  final ShopStore store;
  final Product product;

  @override
  State<_EditBoughtDialog> createState() => _EditBoughtDialogState();
}

class _EditBoughtDialogState extends State<_EditBoughtDialog> {
  late final TextEditingController _store = TextEditingController(text: widget.product.store);
  late final TextEditingController _price = TextEditingController(text: formatPlain(widget.product.agorot));
  late DateTime _date = DateTime.tryParse(widget.product.boughtAt ?? '') ?? DateTime.now();
  bool _bad = false;

  @override
  void dispose() {
    _store.dispose();
    _price.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final last = now.add(const Duration(days: 365));
    final d = await showDatePicker(
      context: context,
      initialDate: _date.isAfter(last) ? last : _date,
      firstDate: DateTime(2020),
      lastDate: last,
    );
    if (d != null && mounted) setState(() => _date = d);
  }

  void _save() {
    int? price;
    try {
      price = parseExpression(_price.text);
    } on InvalidAmount {
      setState(() => _bad = true);
      return;
    }
    widget.store.updateProduct(widget.product.id,
        store: _store.text, agorot: price, clearPrice: price == null, boughtAt: isoDate(_date));
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: HText('${t('bo_edit_title')}: ${widget.product.name}'),
      content: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          AutoField(
              controller: _store, options: widget.store.stores(), label: t('bt_store'), showAllWhenEmpty: true),
          const SizedBox(height: 10),
          TextField(
            controller: _price,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            textDirection: TextDirection.ltr,
            textAlign: TextAlign.left,
            onChanged: (_) {
              if (_bad) setState(() => _bad = false);
            },
            decoration: InputDecoration(
              labelText: t('bt_price'),
              suffixText: '₪',
              errorText: _bad ? t('invalid') : null,
            ),
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.event),
            title: HText(t('bt_date')),
            trailing: Text(showDate(isoDate(_date))),
            onTap: _pickDate,
          ),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: HText(t('cancel'))),
        FilledButton(onPressed: _save, child: HText(t('save'))),
      ],
    );
  }
}
