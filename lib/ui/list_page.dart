import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../money.dart';
import '../store.dart';
import '../texts.dart';
import 'auto_field.dart';
import 'photo.dart';
import 'section_card.dart';
import 'sections_page.dart';
import 'theme.dart';
import 'widgets.dart';

/// Ouvre le dialogue d'ajout d'un produit (bouton « + » de l'écran principal).
Future<void> addProduct(BuildContext context, ShopStore store, {String? sectionId}) =>
    showProductDialog(context, store, sectionId: sectionId);

/// Dialogue d'ajout (edit == null) ou de modification d'un produit.
Future<void> showProductDialog(BuildContext context, ShopStore store, {Product? edit, String? sectionId}) async {
  if (store.sections().isEmpty) {
    toast(context, t('p_no_sections'));
    return;
  }
  final messenger = ScaffoldMessenger.of(context);
  final deleted = await showDialog<String>(
    context: context,
    builder: (c) => _ProductDialog(store: store, edit: edit, sectionId: sectionId),
  );
  if (deleted == null) return;
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
      content: HText(t('p_deleted')),
      action: SnackBarAction(label: t('undo'), onPressed: () => store.undelete([deleted])),
    ));
}

/// Écran principal : une carte par section, avec les produits à acheter.
class ListPage extends StatelessWidget {
  const ListPage({super.key, required this.store});
  final ShopStore store;

  Set<String> _collapsed() {
    final raw = store.local['collapsed'];
    return raw is List ? raw.map((e) => e.toString()).toSet() : <String>{};
  }

  void _toggle(String id) {
    final s = _collapsed();
    if (!s.remove(id)) s.add(id);
    store.setLocal('collapsed', s.toList());
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final p = pal(context);
        if (store.sections().isEmpty) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(32),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Icon(Icons.shopping_cart_outlined, size: 56, color: p.muted),
                const SizedBox(height: 12),
                HText(t('li_no_sections'), style: TextStyle(color: p.muted, fontSize: 16)),
                const SizedBox(height: 12),
                FilledButton(
                  onPressed: () => Navigator.push(
                      context, MaterialPageRoute<void>(builder: (_) => SectionsPage(store: store))),
                  child: HText(t('m_sections')),
                ),
              ]),
            ),
          );
        }
        final collapsed = _collapsed();
        return ListView(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 96),
          children: [
            for (final s in store.sections())
              _SectionCard(
                store: store,
                section: s,
                items: store.products(s.id),
                collapsed: collapsed.contains(s.id),
                onToggle: () => _toggle(s.id),
              ),
          ],
        );
      },
    );
  }
}

class _SectionCard extends StatelessWidget {
  const _SectionCard({
    required this.store,
    required this.section,
    required this.items,
    required this.collapsed,
    required this.onToggle,
  });
  final ShopStore store;
  final Section section;
  final List<Product> items;
  final bool collapsed;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    return SectionCard(
      section: section,
      count: items.length,
      collapsed: collapsed,
      onToggle: onToggle,
      actions: [
        IconButton(
          tooltip: t('li_section_add'),
          icon: const Icon(Icons.add_circle_outline),
          onPressed: () => addProduct(context, store, sectionId: section.id),
        ),
      ],
      children: [
        for (final item in items) ...[
          const Divider(height: 1),
          _ProductTile(store: store, product: item),
        ],
      ],
    );
  }
}

class _ProductTile extends StatelessWidget {
  const _ProductTile({required this.store, required this.product});
  final ShopStore store;
  final Product product;

  @override
  Widget build(BuildContext context) {
    final p = pal(context);
    final small = TextStyle(fontSize: 12, color: p.muted);
    final text = [product.qty, product.note].where((e) => e.trim().isNotEmpty).join(' · ');
    final img = store.imageBytes(product.imageId);
    return ListTile(
      leading: Checkbox(value: false, onChanged: (_) => _buy(context, store, product)),
      title: HText(product.name, style: const TextStyle(fontSize: 16)),
      subtitle: text.isEmpty ? null : HText(text, style: small),
      trailing: img == null ? null : PhotoThumb(bytes: img),
      onTap: () => showProductDialog(context, store, edit: product),
    );
  }
}

class _Bought {
  const _Bought(this.store, this.agorot, this.date);
  final String store;
  final int? agorot;
  final String date;
}

Future<void> _buy(BuildContext context, ShopStore store, Product p) async {
  final messenger = ScaffoldMessenger.of(context);
  final r = await showModalBottomSheet<_Bought>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (c) => _BoughtSheet(store: store, product: p),
  );
  if (r == null) return;
  store.markBought(p.id, store: r.store, agorot: r.agorot, date: r.date, clearPrice: r.agorot == null);
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
      content: HText(t('bt_done', {'n': p.name})),
      action: SnackBarAction(label: t('undo'), onPressed: () => store.undoBought(p.id)),
    ));
}

/// Feuille « נקנה » : magasin, prix total et date de l'achat.
class _BoughtSheet extends StatefulWidget {
  const _BoughtSheet({required this.store, required this.product});
  final ShopStore store;
  final Product product;

  @override
  State<_BoughtSheet> createState() => _BoughtSheetState();
}

class _BoughtSheetState extends State<_BoughtSheet> {
  late final TextEditingController _store = TextEditingController(text: widget.product.store);
  late final TextEditingController _price = TextEditingController(text: formatPlain(widget.product.agorot));
  DateTime _date = DateTime.now();
  bool _bad = false;

  @override
  void dispose() {
    _store.dispose();
    _price.dispose();
    super.dispose();
  }

  void _done() {
    int? agorot;
    try {
      agorot = parseExpression(_price.text);
    } on InvalidAmount {
      setState(() => _bad = true);
      return;
    }
    Navigator.pop(context, _Bought(_store.text.trim(), agorot, isoDate(_date)));
  }

  Future<void> _pickDate() async {
    final d = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2020),
      lastDate: DateTime.now().add(const Duration(days: 365)),
    );
    if (d != null && mounted) setState(() => _date = d);
  }

  @override
  void initState() {
    super.initState();
    // La destination dans le budget dépend du magasin tapé : mise à jour à chaque frappe.
    _store.addListener(_refresh);
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  String _budgetLine() {
    final sec = widget.store.sectionById(widget.product.sectionId);
    if (sec != null && sec.budgetCat == '') return t('bt_nobudget');
    final cat = widget.store.budgetCategoryForPurchase(widget.product.sectionId, _store.text);
    if (cat == null) return t('b_missing');
    return t('bt_goes', {'c': cat.name});
  }

  @override
  Widget build(BuildContext context) {
    final p = pal(context);
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + MediaQuery.of(context).viewInsets.bottom),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        HText('${t('bt_title')}: ${widget.product.name}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
        const SizedBox(height: 14),
        AutoField(
          controller: _store,
          options: widget.store.stores(),
          label: t('bt_store'),
          showAllWhenEmpty: true,
        ),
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
        const SizedBox(height: 4),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.event),
          title: HText(t('bt_date')),
          trailing: Text(showDate(isoDate(_date)), style: const TextStyle(fontSize: 16)),
          onTap: _pickDate,
        ),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(Icons.account_balance_wallet_outlined, size: 18, color: p.muted),
          const SizedBox(width: 8),
          Expanded(child: HText(_budgetLine(), style: TextStyle(fontSize: 12, color: p.muted))),
        ]),
        const SizedBox(height: 4),
        Note(t('bt_store_hint')),
        const SizedBox(height: 16),
        FilledButton(onPressed: _done, child: HText(t('bt_ok'))),
      ]),
    );
  }
}

/// Dialogue produit : nom (avec suggestions), section, quantité, note, photo.
class _ProductDialog extends StatefulWidget {
  const _ProductDialog({required this.store, this.edit, this.sectionId});
  final ShopStore store;
  final Product? edit;
  final String? sectionId;

  @override
  State<_ProductDialog> createState() => _ProductDialogState();
}

class _ProductDialogState extends State<_ProductDialog> {
  late final TextEditingController _name = TextEditingController(text: widget.edit?.name ?? '');
  late final TextEditingController _qty = TextEditingController(text: widget.edit?.qty ?? '');
  late final TextEditingController _note = TextEditingController(text: widget.edit?.note ?? '');
  late final List<String> _names = widget.store.memories().keys.toList();
  late String _section;
  bool _nameBad = false;
  Uint8List? _newPhoto; // photo choisie dans ce dialogue
  bool _removePhoto = false; // à l'enregistrement : retirer la photo
  String? _memImageId; // photo d'un produit du même nom (réutilisée)

  @override
  void initState() {
    super.initState();
    final secs = widget.store.sections();
    final want = widget.edit?.sectionId ?? widget.sectionId;
    _section = secs.any((s) => s.id == want) ? want! : secs.first.id;
  }

  @override
  void dispose() {
    _name.dispose();
    _qty.dispose();
    _note.dispose();
    super.dispose();
  }

  void _onName(String name) {
    final m = widget.store.memoryFor(name);
    if (m == null) return;
    setState(() {
      _memImageId = widget.store.imageBytes(m.imageId) != null ? m.imageId : null;
      if (widget.store.sections().any((s) => s.id == m.sectionId)) _section = m.sectionId;
    });
  }

  void _save() {
    final name = _name.text.trim();
    if (name.isEmpty) {
      setState(() => _nameBad = true);
      return;
    }
    final e = widget.edit;
    if (e == null) {
      final photo = _newPhoto;
      final reuse = (photo == null && !_removePhoto) ? _memImageId : null;
      final id = widget.store.addProduct(name, _section,
          qty: _qty.text, note: _note.text, imageId: reuse);
      if (photo != null) widget.store.setProductImage(id, photo);
    } else {
      widget.store.updateProduct(e.id,
          name: name,
          sectionId: _section,
          qty: _qty.text,
          note: _note.text);
      final photo = _newPhoto;
      if (photo != null) {
        widget.store.setProductImage(e.id, photo);
      } else if (_removePhoto && e.imageId != null) {
        widget.store.setProductImage(e.id, null);
      }
    }
    Navigator.pop(context);
  }

  /// Photo affichée dans le dialogue (null = aucune).
  Uint8List? _currentPhoto() {
    if (_newPhoto != null) return _newPhoto;
    if (_removePhoto) return null;
    final e = widget.edit;
    if (e != null) return widget.store.imageBytes(e.imageId);
    return widget.store.imageBytes(_memImageId);
  }

  Future<void> _pick(ImageSource source) async {
    final bytes = await pickPhoto(context, source);
    if (bytes == null || !mounted) return;
    setState(() {
      _newPhoto = bytes;
      _removePhoto = false;
    });
  }

  void _clearPhoto() {
    setState(() {
      _newPhoto = null;
      _removePhoto = true;
    });
  }

  Widget _photoArea(Pal p) {
    final bytes = _currentPhoto();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        if (bytes != null)
          PhotoThumb(bytes: bytes, size: 72)
        else
          Container(
            width: 72,
            height: 72,
            decoration: BoxDecoration(color: p.soft, borderRadius: BorderRadius.circular(8)),
            child: Icon(Icons.image_outlined, color: p.muted),
          ),
        const SizedBox(width: 12),
        Expanded(
          child: Wrap(spacing: 4, runSpacing: 0, children: [
            TextButton.icon(
              onPressed: () => _pick(ImageSource.camera),
              icon: const Icon(Icons.photo_camera_outlined),
              label: HText(t('ph_camera')),
            ),
            TextButton.icon(
              onPressed: () => _pick(ImageSource.gallery),
              icon: const Icon(Icons.photo_library_outlined),
              label: HText(t('ph_gallery')),
            ),
            if (bytes != null)
              TextButton.icon(
                onPressed: _clearPhoto,
                icon: const Icon(Icons.delete_outline),
                label: HText(t('ph_remove')),
              ),
          ]),
        ),
      ]),
    ]);
  }

  Widget _text(TextEditingController c, String label) => TextField(
        controller: c,
        textDirection: TextDirection.rtl,
        textAlign: TextAlign.left,
        decoration: InputDecoration(labelText: label),
      );

  @override
  Widget build(BuildContext context) {
    final p = pal(context);
    final e = widget.edit;
    return AlertDialog(
      title: HText(e == null ? t('p_add') : t('p_edit')),
      content: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          AutoField(
            controller: _name,
            options: _names,
            label: t('p_name'),
            autofocus: e == null,
            onSelected: e == null ? _onName : null,
          ),
          if (_nameBad)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: HText(t('p_name_empty'), style: TextStyle(color: p.red, fontSize: 12)),
            ),
          const SizedBox(height: 10),
          InputDecorator(
            decoration: InputDecoration(labelText: t('p_section')),
            child: DropdownButtonHideUnderline(
              child: DropdownButton<String>(
                value: _section,
                isExpanded: true,
                isDense: true,
                items: [
                  for (final s in widget.store.sections())
                    DropdownMenuItem<String>(value: s.id, child: HText(s.name)),
                ],
                onChanged: (v) {
                  if (v != null) setState(() => _section = v);
                },
              ),
            ),
          ),
          const SizedBox(height: 10),
          _text(_qty, t('p_qty')),
          const SizedBox(height: 10),
          _text(_note, t('p_note')),
          const SizedBox(height: 10),
          const SizedBox(height: 12),
          _photoArea(p),
        ]),
      ),
      actions: [
        if (e != null)
          TextButton(
            onPressed: () {
              widget.store.deleteProduct(e.id);
              Navigator.pop(context, e.id);
            },
            child: HText(t('p_delete'), style: TextStyle(color: p.red)),
          ),
        TextButton(onPressed: () => Navigator.pop(context), child: HText(t('cancel'))),
        FilledButton(onPressed: _save, child: HText(t('save'))),
      ],
    );
  }
}
