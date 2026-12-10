import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../money.dart';
import '../receipt_ai.dart';
import '../store.dart';
import '../texts.dart';
import 'auto_field.dart';
import 'icons.dart';
import 'theme.dart';
import 'widgets.dart';

/// A photo of the receipt with the kept area (fractions cropped at the top and bottom).
class _Shot {
  _Shot(this.bytes);
  final Uint8List bytes;
  RangeValues keep = const RangeValues(0, 1);
}

/// A line being verified.
class _Line {
  _Line({required String name, required String qty, this.agorot, required this.sectionId, this.listProductId, this.uncertain = false, this.reason = ''})
      : name = TextEditingController(text: name),
        qty = TextEditingController(text: qty);
  final TextEditingController name;
  final TextEditingController qty;
  int? agorot;
  String sectionId;
  String? listProductId;
  bool uncertain;
  final String reason;

  void dispose() {
    name.dispose();
    qty.dispose();
  }
}

/// "צילום קבלה" screen: receipt photos, reading by the AI, verification, saving.
/// Returns (Navigator.pop) the id of the saved receipt, or null.
class ReceiptPage extends StatefulWidget {
  const ReceiptPage({super.key, required this.store});
  final ShopStore store;

  @override
  State<ReceiptPage> createState() => _ReceiptPageState();
}

class _ReceiptPageState extends State<ReceiptPage> {
  final List<_Shot> _shots = [];
  bool _loading = false;
  ReceiptScan? _scan;

  final TextEditingController _storeCtl = TextEditingController();
  final List<_Line> _lines = [];
  DateTime _date = DateTime.now();
  bool _storeBad = false;

  ShopStore get store => widget.store;

  @override
  void initState() {
    super.initState();
    _storeCtl.addListener(_refresh);
  }

  @override
  void dispose() {
    _storeCtl.removeListener(_refresh);
    _storeCtl.dispose();
    for (final l in _lines) {
      l.dispose();
    }
    super.dispose();
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  // ------------------------------------------------------------ photos
  Future<void> _add(ImageSource source) async {
    try {
      final picker = ImagePicker();
      if (source == ImageSource.gallery) {
        final files = await picker.pickMultiImage(maxWidth: 2400, maxHeight: 2400, imageQuality: 85);
        final list = <Uint8List>[];
        for (final f in files) {
          list.add(await f.readAsBytes());
        }
        if (!mounted) return;
        setState(() => _shots.addAll(list.map(_Shot.new)));
      } else {
        final f = await picker.pickImage(source: source, maxWidth: 2400, maxHeight: 2400, imageQuality: 85);
        if (f == null) return;
        final b = await f.readAsBytes();
        if (!mounted) return;
        setState(() => _shots.add(_Shot(b)));
      }
    } catch (_) {
      if (mounted) toast(context, t('ph_error'));
    }
  }

  void _move(int i, int delta) {
    final j = i + delta;
    if (j < 0 || j >= _shots.length) return;
    setState(() {
      final s = _shots.removeAt(i);
      _shots.insert(j, s);
    });
  }

  Future<void> _read() async {
    if (_shots.isEmpty || _loading) return;
    FocusScope.of(context).unfocus();
    setState(() => _loading = true);
    try {
      final jpegs = <Uint8List>[];
      for (final s in _shots) {
        jpegs.add(await prepareReceiptImage(s.bytes, cropTop: s.keep.start, cropBottom: 1 - s.keep.end));
      }
      final scan = await scanReceipt(jpegs, store);
      if (!mounted) return;
      _startReview(scan);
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

  // ------------------------------------------------------------ verification
  void _startReview(ReceiptScan scan) {
    for (final l in _lines) {
      l.dispose();
    }
    _lines.clear();
    final secs = store.sections();
    final secIds = secs.map((s) => s.id).toSet();
    for (final l in scan.lines) {
      _lines.add(_Line(
        name: l.name,
        qty: l.qty,
        agorot: l.agorot,
        sectionId: secIds.contains(l.sectionId) ? l.sectionId : (secs.isEmpty ? '' : secs.last.id),
        listProductId: l.listProductId,
        uncertain: l.uncertain,
        reason: l.reason,
      ));
    }
    _storeCtl.text = matchStore(scan.store, store.stores());
    _date = DateTime.tryParse(scan.date) ?? DateTime.now();
    setState(() {
      _scan = scan;
      _loading = false;
      _storeBad = false;
    });
  }

  void _addLine() {
    final secs = store.sections();
    if (secs.isEmpty) return;
    setState(() => _lines.add(_Line(name: '', qty: '', sectionId: secs.last.id)));
  }

  void _removeLine(_Line l) {
    setState(() => _lines.remove(l));
    l.dispose();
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

  void _save() {
    final shop = _storeCtl.text.trim();
    if (shop.isEmpty) {
      setState(() => _storeBad = true);
      return;
    }
    final lines = <ReceiptLine>[
      for (final l in _lines)
        if (l.name.text.trim().isNotEmpty)
          ReceiptLine(l.name.text.trim(), l.sectionId, l.agorot, qty: l.qty.text.trim(), listProductId: l.listProductId),
    ];
    if (lines.isEmpty) {
      toast(context, t('rc_no_lines'));
      return;
    }
    final rid = store.addReceipt(store: shop, date: isoDate(_date), total: _scan?.total, lines: lines);
    Navigator.pop(context, rid);
  }

  int get _sum => _lines.where((l) => l.name.text.trim().isNotEmpty).fold(0, (s, l) => s + (l.agorot ?? 0));

  // ------------------------------------------------------------ build
  @override
  Widget build(BuildContext context) {
    final review = _scan != null;
    return PopScope(
      canPop: !_loading && !review,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop || _loading) return;
        // While verifying: back to the photos after confirmation.
        if (await confirm(context, t('rc_back_confirm'))) {
          if (mounted) setState(() => _scan = null);
        }
      },
      child: Scaffold(
        appBar: AppBar(title: HText(review ? t('rc_review_title') : t('rc_title'))),
        body: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: _loading ? _loadingView() : (review ? _reviewView() : _photosView()),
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
          HText(t('rc_reading'), style: const TextStyle(fontSize: 16)),
        ]),
      ),
    );
  }

  // ------------------------------------------------------------ step 1
  Widget _photosView() {
    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
      children: [
        Wrap(spacing: 8, runSpacing: 4, children: [
          FilledButton.tonalIcon(
            onPressed: () => _add(ImageSource.camera),
            icon: const Icon(Icons.photo_camera_outlined),
            label: HText(t('ph_camera')),
          ),
          FilledButton.tonalIcon(
            onPressed: () => _add(ImageSource.gallery),
            icon: const Icon(Icons.photo_library_outlined),
            label: HText(t('ph_gallery')),
          ),
        ]),
        Note(t('rc_hint_parts')),
        Note(t('rc_hint_crop')),
        for (var i = 0; i < _shots.length; i++) _shotCard(i),
        const SizedBox(height: 12),
        FilledButton.icon(
          onPressed: _shots.isEmpty ? null : _read,
          icon: const Icon(Icons.document_scanner_outlined),
          label: HText(t('rc_read')),
        ),
      ],
    );
  }

  Widget _shotCard(int i) {
    final s = _shots[i];
    final p = pal(context);
    return Card(
      key: ObjectKey(s),
      margin: const EdgeInsets.only(top: 10),
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(child: HText(t('rc_photo_n', {'n': '${i + 1}'}), style: const TextStyle(fontWeight: FontWeight.w600))),
            IconButton(
              tooltip: t('rc_up'),
              icon: const Icon(Icons.arrow_upward),
              onPressed: i == 0 ? null : () => _move(i, -1),
            ),
            IconButton(
              tooltip: t('rc_down'),
              icon: const Icon(Icons.arrow_downward),
              onPressed: i == _shots.length - 1 ? null : () => _move(i, 1),
            ),
            IconButton(
              tooltip: t('ph_remove'),
              icon: Icon(Icons.delete_outline, color: p.red),
              onPressed: () => setState(() => _shots.remove(s)),
            ),
          ]),
          Center(
            child: SizedBox(
              width: 240,
              child: Stack(children: [
                Image.memory(s.bytes, width: 240, fit: BoxFit.fitWidth, gaplessPlayback: true),
                Positioned.fill(
                  child: Align(
                    alignment: Alignment.topCenter,
                    child: FractionallySizedBox(
                      widthFactor: 1,
                      heightFactor: s.keep.start,
                      child: const ColoredBox(color: Color(0x99000000)),
                    ),
                  ),
                ),
                Positioned.fill(
                  child: Align(
                    alignment: Alignment.bottomCenter,
                    child: FractionallySizedBox(
                      widthFactor: 1,
                      heightFactor: 1 - s.keep.end,
                      child: const ColoredBox(color: Color(0x99000000)),
                    ),
                  ),
                ),
              ]),
            ),
          ),
          RangeSlider(
            values: s.keep,
            min: 0,
            max: 1,
            onChanged: (v) {
              // Keep at least 10% of the photo.
              if (v.end - v.start < 0.1) return;
              setState(() => s.keep = v);
            },
          ),
          Row(children: [
            Icon(Icons.vertical_align_top, size: 16, color: p.muted),
            const SizedBox(width: 4),
            HText(t('rc_cut_top'), style: TextStyle(fontSize: 12, color: p.muted)),
            const Spacer(),
            HText(t('rc_cut_bottom'), style: TextStyle(fontSize: 12, color: p.muted)),
            const SizedBox(width: 4),
            Icon(Icons.vertical_align_bottom, size: 16, color: p.muted),
          ]),
        ]),
      ),
    );
  }

  // ------------------------------------------------------------ step 2
  Widget _reviewView() {
    final p = pal(context);
    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
      children: [
        if ((_scan?.store ?? '').trim().isEmpty)
          Container(
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(color: const Color(0x33FFC107), borderRadius: BorderRadius.circular(10)),
            child: Row(children: [
              const Icon(Icons.storefront, size: 20),
              const SizedBox(width: 8),
              Expanded(child: HText(t('rc_store_unknown'))),
            ]),
          ),
        AutoField(controller: _storeCtl, options: store.stores(), label: t('rc_store'), showAllWhenEmpty: true),
        // Quick choice among the known stores (to correct or complete the store read).
        if (store.stores().isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Wrap(spacing: 6, runSpacing: 4, children: [
              for (final s in store.stores().take(12))
                ChoiceChip(
                  label: Text(s),
                  selected: _storeCtl.text.trim() == s,
                  onSelected: (_) => setState(() {
                    _storeCtl.text = s;
                    _storeBad = false;
                  }),
                ),
            ]),
          ),
        if (_storeBad)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: HText(t('rc_store_required'), style: TextStyle(color: p.red, fontSize: 12)),
          ),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.event),
          title: HText(t('bt_date')),
          trailing: Text(showDate(isoDate(_date)), style: const TextStyle(fontSize: 16)),
          onTap: _pickDate,
        ),
        SectionTitle(t('rc_lines')),
        for (final l in _lines) _lineCard(l),
        const SizedBox(height: 8),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: OutlinedButton.icon(
            onPressed: _addLine,
            icon: const Icon(Icons.add),
            label: HText(t('rc_add_line')),
          ),
        ),
        const SizedBox(height: 12),
        _summaryCard(),
        const SizedBox(height: 12),
        FilledButton(onPressed: _save, child: HText(t('save'))),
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
          HText(t('ai_tip_receipt'), style: const TextStyle(fontSize: 13)),
        ]),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: Text(t('ok')))],
      ),
    );
  }

  Widget _lineCard(_Line l) {
    final p = pal(context);
    final secs = store.sections();
    final linked = l.listProductId == null ? null : store.productById(l.listProductId!);
    return Card(
      key: ObjectKey(l),
      margin: const EdgeInsets.only(top: 8),
      color: l.uncertain ? const Color(0x33FFC107) : null,
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            if (l.uncertain)
              IconButton(
                tooltip: t('ai_why'),
                visualDensity: VisualDensity.compact,
                onPressed: () => _showWhy(l.reason),
                icon: const Icon(Icons.warning_amber_rounded, color: Colors.amber),
              ),
            Expanded(
              child: TextField(
                controller: l.name,
                textDirection: TextDirection.rtl,
                textAlign: TextAlign.left,
                onChanged: (_) => _refresh(),
                decoration: InputDecoration(isDense: true, labelText: t('rc_name')),
              ),
            ),
            IconButton(
              tooltip: t('rc_delete_line'),
              icon: Icon(Icons.delete_outline, color: p.red),
              onPressed: () => _removeLine(l),
            ),
          ]),
          const SizedBox(height: 8),
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(
              width: 80,
              child: TextField(
                controller: l.qty,
                textDirection: TextDirection.rtl,
                textAlign: TextAlign.left,
                decoration: InputDecoration(isDense: true, labelText: t('rc_qty')),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: MoneyField(
                value: l.agorot,
                label: t('rc_price'),
                dense: true,
                onValue: (v) {
                  l.agorot = v;
                  _refresh();
                },
              ),
            ),
          ]),
          const SizedBox(height: 8),
          InputDecorator(
            decoration: InputDecoration(isDense: true, labelText: t('p_section')),
            child: DropdownButtonHideUnderline(
              child: DropdownButton<String>(
                value: secs.any((s) => s.id == l.sectionId) ? l.sectionId : null,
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
                  if (v != null) setState(() => l.sectionId = v);
                },
              ),
            ),
          ),
          if (linked != null)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: Padding(
                padding: const EdgeInsets.only(top: 8),
                child: InputChip(
                  avatar: const Icon(Icons.link, size: 16),
                  label: HText(t('rc_from_list', {'n': linked.name})),
                  deleteIcon: const Icon(Icons.close, size: 16),
                  onDeleted: () => setState(() => l.listProductId = null),
                  onPressed: () => setState(() => l.listProductId = null),
                  tooltip: t('rc_unlink'),
                ),
              ),
            ),
        ]),
      ),
    );
  }

  Widget _summaryCard() {
    final p = pal(context);
    final sum = _sum;
    final total = _scan?.total;
    final shop = _storeCtl.text.trim();
    final groups = <String, int>{};
    for (final l in _lines) {
      if (l.name.text.trim().isEmpty) continue;
      final cat = store.budgetCategoryForPurchase(l.sectionId, shop);
      final key = cat?.name ?? t('rc_no_budget');
      groups[key] = (groups[key] ?? 0) + (l.agorot ?? 0);
    }
    final differs = total != null && total != sum;
    return Panel(
      title: t('rc_summary'),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        AmountLine(t('rc_sum_lines'), sum, bold: true),
        if (total != null) AmountLine(t('rc_total_read'), total),
        if (differs)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Icon(Icons.warning_amber_rounded, size: 18, color: Colors.amber),
              const SizedBox(width: 6),
              Expanded(
                child: HText(t('rc_differs', {'d': formatAmount((sum - total).abs())}),
                    style: TextStyle(color: p.red, fontSize: 13)),
              ),
            ]),
          ),
        const Divider(),
        HText(t('rc_to_budget'), style: TextStyle(color: p.muted, fontSize: 12)),
        const SizedBox(height: 4),
        for (final e in groups.entries)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Row(children: [
              Expanded(child: HText(e.key)),
              AmountText(e.value),
            ]),
          ),
      ]),
    );
  }
}
