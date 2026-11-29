import 'package:flutter/material.dart';

import '../store.dart';
import '../texts.dart';
import 'icons.dart';
import 'theme.dart';
import 'widgets.dart';

const _defaultChoice = '__default';

/// Gestion des sections : ordre, nom, icône, catégorie du budget, ajout, suppression.
class SectionsPage extends StatelessWidget {
  const SectionsPage({super.key, required this.store});
  final ShopStore store;

  String _budgetText(Section s) {
    if (s.budgetCat == '') return t('b_none');
    if (s.budgetCat != null) {
      for (final c in store.budgetCategories()) {
        if (c.id == s.budgetCat) return c.name;
      }
    }
    return t('b_default', {'c': store.shoppingCategory?.name ?? budgetShoppingName});
  }

  Future<void> _rename(BuildContext context, Section s) async {
    final name = await askText(context, t('sec_rename'), initial: s.name);
    if (name == null || name == s.name || !context.mounted) return;
    if (name.isEmpty) return info(context, t('sec_empty'));
    if (store.sectionNameExists(name, exceptId: s.id)) return info(context, t('sec_exists'));
    store.renameSection(s.id, name);
  }

  Future<void> _add(BuildContext context) async {
    final name = await askText(context, t('sec_add'), hint: t('sec_name'));
    if (name == null || !context.mounted) return;
    if (name.isEmpty) return info(context, t('sec_empty'));
    if (store.sectionNameExists(name)) return info(context, t('sec_exists'));
    store.addSection(name);
  }

  Future<void> _icon(BuildContext context, Section s) async {
    final key = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: HText(t('sec_icon')),
        content: SingleChildScrollView(
          child: Wrap(spacing: 8, runSpacing: 8, children: [
            for (final k in sectionIcons)
              k == s.icon
                  ? IconButton.filledTonal(onPressed: () => Navigator.pop(c, k), icon: Icon(sectionIcon(k)))
                  : IconButton(onPressed: () => Navigator.pop(c, k), icon: Icon(sectionIcon(k))),
          ]),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(c), child: HText(t('cancel')))],
      ),
    );
    if (key != null && key != s.icon) store.setSectionIcon(s.id, key);
  }

  Future<void> _budget(BuildContext context, Section s) async {
    final cats = store.budgetCategories();
    final ids = {_defaultChoice, '', ...cats.map((c) => c.id)};
    var value = s.budgetCat == null ? _defaultChoice : s.budgetCat!;
    if (!ids.contains(value)) value = _defaultChoice;
    final shop = store.shoppingCategory?.name ?? budgetShoppingName;
    final res = await showDialog<String>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => AlertDialog(
          title: HText(t('sec_budget_title', {'n': s.name})),
          content: InputDecorator(
            decoration: InputDecoration(labelText: t('sec_budget')),
            child: DropdownButtonHideUnderline(
              child: DropdownButton<String>(
                value: value,
                isExpanded: true,
                isDense: true,
                items: [
                  DropdownMenuItem<String>(value: _defaultChoice, child: HText(t('b_default', {'c': shop}))),
                  for (final cat in cats) DropdownMenuItem<String>(value: cat.id, child: HText(cat.name)),
                  DropdownMenuItem<String>(value: '', child: HText(t('b_none'))),
                ],
                onChanged: (v) {
                  if (v != null) set(() => value = v);
                },
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c), child: HText(t('cancel'))),
            FilledButton(onPressed: () => Navigator.pop(c, value), child: HText(t('save'))),
          ],
        ),
      ),
    );
    if (res == null) return;
    store.setSectionBudgetCat(s.id, res == _defaultChoice ? null : res);
  }

  Future<void> _delete(BuildContext context, Section s) async {
    final others = store.sections().where((x) => x.id != s.id).toList();
    if (others.isEmpty) return info(context, t('sec_last'));
    final count = store.products(s.id).length + store.bought().where((p) => p.sectionId == s.id).length;
    if (count == 0) {
      if (await confirm(context, t('sec_delete_empty', {'n': s.name}), yes: t('sec_delete'))) {
        store.deleteSection(s.id, moveTo: others.first.id);
      }
      return;
    }
    var move = true;
    var target = others.first.id;
    final res = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => AlertDialog(
          title: HText(t('sec_delete')),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              HText(t('sec_delete_has', {'n': s.name, 'c': '$count'})),
              const SizedBox(height: 8),
              ListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                leading: Icon(move ? Icons.radio_button_checked : Icons.radio_button_unchecked),
                title: HText(t('sec_move')),
                onTap: () => set(() => move = true),
              ),
              if (move)
                InputDecorator(
                  decoration: const InputDecoration(),
                  child: DropdownButtonHideUnderline(
                    child: DropdownButton<String>(
                      value: target,
                      isExpanded: true,
                      isDense: true,
                      items: [for (final o in others) DropdownMenuItem<String>(value: o.id, child: HText(o.name))],
                      onChanged: (v) {
                        if (v != null) set(() => target = v);
                      },
                    ),
                  ),
                ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                leading: Icon(move ? Icons.radio_button_unchecked : Icons.radio_button_checked),
                title: HText(t('sec_del_all')),
                onTap: () => set(() => move = false),
              ),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c), child: HText(t('cancel'))),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: HText(t('sec_delete'))),
          ],
        ),
      ),
    );
    if (res != true) return;
    store.deleteSection(s.id, moveTo: move ? target : null);
  }

  Future<void> _action(BuildContext context, Section s, String a) {
    switch (a) {
      case 'rename':
        return _rename(context, s);
      case 'icon':
        return _icon(context, s);
      case 'budget':
        return _budget(context, s);
      default:
        return _delete(context, s);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: HText(t('sec_title'))),
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: ListenableBuilder(
            listenable: store,
            builder: (context, _) {
              final p = pal(context);
              final secs = store.sections();
              return ReorderableListView.builder(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 32),
                buildDefaultDragHandles: false,
                header: Note(t('sec_hint')),
                itemCount: secs.length,
                onReorder: (from, to) => store.reorderSection(from, to > from ? to - 1 : to),
                itemBuilder: (context, i) {
                  final s = secs[i];
                  return Card(
                    key: ValueKey(s.id),
                    child: ListTile(
                      contentPadding: const EdgeInsets.fromLTRB(4, 4, 4, 4),
                      leading: Row(mainAxisSize: MainAxisSize.min, children: [
                        ReorderableDragStartListener(
                          index: i,
                          child: Padding(
                            padding: const EdgeInsets.all(8),
                            child: Icon(Icons.drag_indicator, color: p.muted),
                          ),
                        ),
                        CircleAvatar(
                          backgroundColor: p.soft,
                          foregroundColor: p.accent,
                          child: Icon(sectionIcon(s.icon)),
                        ),
                      ]),
                      title: HText(s.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                      subtitle: HText(_budgetText(s),
                          maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: p.muted, fontSize: 12)),
                      onTap: () => _rename(context, s),
                      trailing: PopupMenuButton<String>(
                        onSelected: (a) => _action(context, s, a),
                        itemBuilder: (_) => [
                          PopupMenuItem(value: 'rename', child: HText(t('sec_rename'))),
                          PopupMenuItem(value: 'icon', child: HText(t('sec_icon'))),
                          PopupMenuItem(value: 'budget', child: HText(t('sec_budget'))),
                          PopupMenuItem(value: 'delete', child: HText(t('sec_delete'), style: TextStyle(color: p.red))),
                        ],
                      ),
                    ),
                  );
                },
                footer: Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: FilledButton.icon(
                      onPressed: () => _add(context),
                      icon: const Icon(Icons.add),
                      label: HText(t('sec_add')),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}
