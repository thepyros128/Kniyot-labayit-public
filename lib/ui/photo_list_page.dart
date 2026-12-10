import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../product_ai.dart';
import '../receipt_ai.dart';
import '../store.dart';
import '../texts.dart';
import 'icons.dart';
import 'photo.dart';
import 'theme.dart';
import 'widgets.dart';

/// A recognised product, being verified.
class _Item {
  _Item({required String name, required String qty, required this.sectionId, required this.thumb, required this.uncertain, this.reason = '', this.already})
      : name = TextEditingController(text: name),
        qty = TextEditingController(text: qty),
        include = already == null;
  final TextEditingController name;
  final TextEditingController qty;
  final Uint8List thumb;
  final bool uncertain;
  final String reason;
  final String? already;
  String sectionId;
  bool include;

  void dispose() {
    name.dispose();
    qty.dispose();
  }
}

/// "רשימה מצילום" screen: the user photographs products to buy, the AI
/// recognises them, then they are added to the list with their photo.
/// Returns (Navigator.pop) the number of products added, or null.
class PhotoListPage extends StatefulWidget {
  const PhotoListPage({super.key, required this.store});
  final ShopStore store;

  @override
  State<PhotoListPage> createState() => _PhotoListPageState();
}

class _PhotoListPageState extends State<PhotoListPage> {
  final List<_Item> _items = [];
  bool _loading = false;

  ShopStore get store => widget.store;

  @override
  void dispose() {
    for (final i in _items) {
      i.dispose();
    }
    super.dispose();
  }

  String _errKey(String kind) {
    switch (kind) {
      case 'quota':
      case 'network':
      case 'key':
      case 'busy':
        return kind;
      default:
        return 'unreadable';
    }
  }

  Future<void> _pick(ImageSource source) async {
    if (_loading) return;
    Uint8List bytes;
    try {
      final f = await ImagePicker().pickImage(source: source, maxWidth: 2400, maxHeight: 2400, imageQuality: 85);
      if (f == null) return;
      bytes = await f.readAsBytes();
    } catch (_) {
      if (mounted) toast(context, t('ph_error'));
      return;
    }
    if (!mounted) return;
    setState(() => _loading = true);
    try {
      final prepared = await prepareReceiptImage(bytes);
      final found = await scanProducts(prepared, store);
      final thumbs = await Future.wait([for (final p in found) cropProductPhoto(prepared, p.box)]);
      if (!mounted) return;
      final secs = store.sections();
      final secIds = secs.map((s) => s.id).toSet();
      final fresh = <_Item>[];
      for (var i = 0; i < found.length; i++) {
        final p = found[i];
        fresh.add(_Item(
          name: p.name,
          qty: p.qty,
          sectionId: secIds.contains(p.sectionId) ? p.sectionId : (secs.isEmpty ? '' : secs.last.id),
          thumb: thumbs[i],
          uncertain: p.uncertain,
          reason: p.reason,
          already: p.alreadyInList,
        ));
      }
      setState(() {
        _items.addAll(fresh);
        _loading = false;
      });
      if (fresh.isEmpty) toast(context, t('pl_none'));
    } on ReceiptScanError catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      await info(context, t('rc_err_${_errKey(e.kind)}'), title: t('rc_err_title'));
    } catch (_) {
      if (!mounted) return;
      setState(() => _loading = false);
      await info(context, t('rc_err_unreadable'), title: t('rc_err_title'));
    }
  }

  int get _count => _items.where((i) => i.include && i.name.text.trim().isNotEmpty).length;

  void _remove(_Item it) {
    setState(() => _items.remove(it));
    it.dispose();
  }

  void _confirm() {
    var n = 0;
    for (final it in _items) {
      final name = it.name.text.trim();
      if (!it.include || name.isEmpty) continue;
      final id = store.addProduct(name, it.sectionId, qty: it.qty.text.trim());
      store.setProductImage(id, it.thumb);
      n++;
    }
    Navigator.pop(context, n);
  }

  @override
  Widget build(BuildContext context) {
    final review = _items.isNotEmpty;
    return PopScope(
      canPop: !_loading && !review,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop || _loading) return;
        if (await confirm(context, t('pl_back_confirm'))) {
          if (!context.mounted) return;
          Navigator.pop(context);
        }
      },
      child: Scaffold(
        appBar: AppBar(title: HText(review ? t('pl_review_title') : t('pl_title'))),
        body: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: _loading ? _loadingView() : (review ? _reviewView() : _startView()),
          ),
        ),
      ),
    );
  }

  Widget _loadingView() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const CircularProgressIndicator(),
          const SizedBox(height: 20),
          HText(t('pl_reading'), style: const TextStyle(fontSize: 16)),
        ]),
      ),
    );
  }

  Widget _buttons() {
    return Wrap(spacing: 8, runSpacing: 4, children: [
      FilledButton.tonalIcon(
        onPressed: () => _pick(ImageSource.camera),
        icon: const Icon(Icons.photo_camera_outlined),
        label: HText(_items.isEmpty ? t('ph_camera') : t('pl_more')),
      ),
      FilledButton.tonalIcon(
        onPressed: () => _pick(ImageSource.gallery),
        icon: const Icon(Icons.photo_library_outlined),
        label: HText(t('ph_gallery')),
      ),
    ]);
  }

  Widget _startView() {
    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
      children: [
        _buttons(),
        Note(t('pl_hint')),
      ],
    );
  }

  Widget _reviewView() {
    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
      children: [
        _buttons(),
        for (final it in _items) _itemCard(it),
        const SizedBox(height: 12),
        FilledButton(
          onPressed: _count == 0 ? null : _confirm,
          child: HText(t('pl_confirm', {'n': '$_count'})),
        ),
      ],
    );
  }

  void _showWhy(String reason) {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: HText(t('rc_check')),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          HText(reason.isEmpty ? t('ai_why_generic') : reason),
          const SizedBox(height: 10),
          HText(t('ai_tip_product'), style: const TextStyle(fontSize: 13)),
        ]),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: Text(t('ok')))],
      ),
    );
  }

  Widget _itemCard(_Item it) {
    final p = pal(context);
    final secs = store.sections();
    return Card(
      key: ObjectKey(it),
      margin: const EdgeInsets.only(top: 8),
      color: it.uncertain ? const Color(0x33FFC107) : null,
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          PhotoThumb(bytes: it.thumb, size: 72),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                if (it.uncertain)
                  IconButton(
                    tooltip: t('ai_why'),
                    visualDensity: VisualDensity.compact,
                    onPressed: () => _showWhy(it.reason),
                    icon: const Icon(Icons.warning_amber_rounded, color: Colors.amber),
                  ),
                Expanded(
                  child: TextField(
                    controller: it.name,
                    textDirection: TextDirection.rtl,
                    textAlign: TextAlign.left,
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(isDense: true, labelText: t('rc_name')),
                  ),
                ),
                IconButton(
                  tooltip: t('rc_delete_line'),
                  icon: Icon(Icons.delete_outline, color: p.red),
                  onPressed: () => _remove(it),
                ),
              ]),
              const SizedBox(height: 8),
              Row(children: [
                SizedBox(
                  width: 80,
                  child: TextField(
                    controller: it.qty,
                    textDirection: TextDirection.rtl,
                    textAlign: TextAlign.left,
                    decoration: InputDecoration(isDense: true, labelText: t('rc_qty')),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: InputDecorator(
                    decoration: InputDecoration(isDense: true, labelText: t('p_section')),
                    child: DropdownButtonHideUnderline(
                      child: DropdownButton<String>(
                        value: secs.any((s) => s.id == it.sectionId) ? it.sectionId : null,
                        isExpanded: true,
                        isDense: true,
                        items: [
                          for (final s in secs)
                            DropdownMenuItem<String>(
                              value: s.id,
                              child: Row(children: [
                                Icon(sectionIcon(s.icon), size: 18, color: p.muted),
                                const SizedBox(width: 8),
                                Expanded(child: HText(s.name, overflow: TextOverflow.ellipsis)),
                              ]),
                            ),
                        ],
                        onChanged: (v) {
                          if (v != null) setState(() => it.sectionId = v);
                        },
                      ),
                    ),
                  ),
                ),
              ]),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                controlAffinity: ListTileControlAffinity.leading,
                value: it.include,
                onChanged: (v) => setState(() => it.include = v ?? false),
                title: HText(t('pl_add')),
                subtitle: it.already == null
                    ? null
                    : HText(t('pl_already'), style: TextStyle(color: p.red, fontSize: 12)),
              ),
            ]),
          ),
        ]),
      ),
    );
  }
}
