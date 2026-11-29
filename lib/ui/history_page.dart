import 'package:flutter/material.dart';

import '../store.dart';
import '../texts.dart';
import 'icons.dart';
import 'photo.dart';
import 'section_card.dart';
import 'theme.dart';
import 'widgets.dart';

/// Onglet « היסטוריה » : tous les achats, groupés par mois.
class HistoryPage extends StatefulWidget {
  const HistoryPage({super.key, required this.store});
  final ShopStore store;

  @override
  State<HistoryPage> createState() => _HistoryPageState();
}

class _HistoryPageState extends State<HistoryPage> {
  String _query = '';
  static const _key = 'collapsed_history_';

  ShopStore get store => widget.store;

  Future<void> _delete(BuildContext context, Purchase item) async {
    final ok = await confirm(context, t('hi_delete_q', {'n': item.name}), yes: t('hi_delete'));
    if (!ok || !context.mounted) return;
    store.deleteHistory(item.id);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: HText(t('hi_deleted')),
        action: SnackBarAction(label: t('undo'), onPressed: () => store.undelete([item.id])),
      ));
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final p = pal(context);
        final all = store.history();
        if (all.isEmpty && store.sections().isEmpty) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(32),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Icon(Icons.history, size: 56, color: p.muted),
                const SizedBox(height: 12),
                HText(t('hi_empty'), style: TextStyle(color: p.muted, fontSize: 16)),
              ]),
            ),
          );
        }
        final q = _query.trim().toLowerCase();
        final items = q.isEmpty
            ? all
            : all.where((e) => e.name.toLowerCase().contains(q) || e.store.toLowerCase().contains(q)).toList();
        final children = <Widget>[
          Note(t('hi_note')),
          TextField(
            textDirection: TextDirection.rtl,
            textAlign: TextAlign.left,
            onChanged: (v) => setState(() => _query = v),
            decoration: InputDecoration(
              isDense: true,
              hintText: t('hi_search'),
              prefixIcon: const Icon(Icons.search),
              border: const OutlineInputBorder(),
            ),
          ),
        ];
        if (items.isEmpty) {
          children.add(Padding(
            padding: const EdgeInsets.all(24),
            child: Center(child: HText(t('hi_none'), style: TextStyle(color: p.muted))),
          ));
        }
        final secs = store.sections();
        final collapsed = collapsedSections(store, _key);
        for (final s in secs) {
          final mine = [for (final i in items) if (displaySectionId(secs, i.sectionId) == s.id) i];
          if (q.isNotEmpty && mine.isEmpty) continue;
          final total = mine.fold<int>(0, (a, e) => a + (e.agorot ?? 0));
          final rows = <Widget>[];
          String? lastYm;
          int monthTotal = 0;
          for (var i = 0; i < mine.length; i++) {
            final item = mine[i];
            final ym = item.date.length >= 7 ? item.date.substring(0, 7) : '';
            if (ym != lastYm) {
              lastYm = ym;
              monthTotal = 0;
              for (var j = i; j < mine.length; j++) {
                final d = mine[j].date;
                if ((d.length >= 7 ? d.substring(0, 7) : '') != ym) break;
                monthTotal += mine[j].agorot ?? 0;
              }
              rows.add(const Divider(height: 1));
              rows.add(_header(context, ym, monthTotal));
            }
            rows.add(_tile(context, item));
          }
          children.add(SectionCard(
            section: s,
            count: mine.length,
            collapsed: collapsed.contains(s.id),
            onToggle: () => toggleCollapsedSection(store, _key, s.id),
            badges: [
              if (mine.isNotEmpty)
                AmountText(total, style: TextStyle(color: p.accent, fontWeight: FontWeight.bold, fontSize: 14)),
            ],
            children: rows,
          ));
        }
        return ListView(padding: const EdgeInsets.fromLTRB(12, 8, 12, 32), children: children);
      },
    );
  }

  Widget _header(BuildContext context, String ym, int total) {
    final p = pal(context);
    String title = ym;
    if (ym.length == 7) {
      final m = int.tryParse(ym.substring(5, 7));
      final name = m == null ? null : months[m];
      if (name != null) title = '$name ${ym.substring(0, 4)}';
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Row(children: [
        Expanded(
          child: HText(title, style: TextStyle(color: p.accent, fontWeight: FontWeight.bold, fontSize: 13)),
        ),
        AmountText(total, style: TextStyle(color: p.accent, fontWeight: FontWeight.bold, fontSize: 13)),
      ]),
    );
  }

  Widget _tile(BuildContext context, Purchase item) {
    final p = pal(context);
    final small = TextStyle(fontSize: 12, color: p.muted);
    final sec = store.sectionById(item.sectionId);
    final line2 = [showDate(item.date), sec?.name ?? '', item.store].where((e) => e.trim().isNotEmpty).join(' · ');
    final img = store.imageBytes(item.imageId);
    return Padding(
        padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
        child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
          if (img != null) ...[PhotoThumb(bytes: img), const SizedBox(width: 10)],
          if (img == null && sec != null) ...[
            Icon(sectionIcon(sec.icon), size: 20, color: p.accent),
            const SizedBox(width: 8),
          ],
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              HText(item.name, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
              if (line2.isNotEmpty) HText(line2, style: small),
            ]),
          ),
          if (item.agorot != null)
            AmountText(item.agorot, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
          PopupMenuButton<String>(
            onSelected: (a) {
              if (a == 'delete') _delete(context, item);
            },
            itemBuilder: (_) => [
              PopupMenuItem(value: 'delete', child: HText(t('hi_delete'), style: TextStyle(color: p.red))),
            ],
          ),
        ]),
    );
  }
}
