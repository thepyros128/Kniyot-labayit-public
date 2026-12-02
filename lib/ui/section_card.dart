import 'package:flutter/material.dart';

import '../store.dart';
import '../texts.dart';
import 'icons.dart';
import 'theme.dart';
import 'widgets.dart';

/// Collapsed sections for a tab (key of [ShopStore.local]).
Set<String> collapsedSections(ShopStore store, String key) {
  final raw = store.local[key];
  return raw is List ? raw.map((e) => e.toString()).toSet() : <String>{};
}

void toggleCollapsedSection(ShopStore store, String key, String id) {
  final s = collapsedSections(store, key);
  if (!s.remove(id)) s.add(id);
  store.setLocal(key, s.toList());
}

/// Id of the section to display: a vanished section -> the first one.
String displaySectionId(List<Section> sections, String sectionId) {
  if (sections.isEmpty) return sectionId;
  return sections.any((s) => s.id == sectionId) ? sectionId : sections.first.id;
}

/// Card of a section (icon, name, counter, collapse) shared by the 3 tabs.
class SectionCard extends StatelessWidget {
  const SectionCard({
    super.key,
    required this.section,
    required this.count,
    required this.collapsed,
    required this.onToggle,
    required this.children,
    this.badges = const [],
    this.actions = const [],
    this.emptyHint = true,
  });
  final Section section;
  final int count;
  final bool collapsed;
  final VoidCallback onToggle;

  /// Rows shown under the header when the card is expanded.
  final List<Widget> children;

  /// Widgets before the counter (e.g. total spent).
  final List<Widget> badges;

  /// Widgets after the counter (e.g. "+" button).
  final List<Widget> actions;
  final bool emptyHint;

  @override
  Widget build(BuildContext context) {
    final p = pal(context);
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        ListTile(
          onTap: onToggle,
          leading: CircleAvatar(
            backgroundColor: p.soft,
            foregroundColor: p.accent,
            child: Icon(sectionIcon(section.icon)),
          ),
          title: HText(section.name, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 16)),
          trailing: Row(mainAxisSize: MainAxisSize.min, children: [
            ...badges,
            if (count > 0) ...[
              if (badges.isNotEmpty) const SizedBox(width: 8),
              Text('$count', style: TextStyle(color: p.muted, fontWeight: FontWeight.w600)),
            ],
            ...actions,
            Icon(collapsed ? Icons.expand_more : Icons.expand_less, color: p.muted),
          ]),
        ),
        if (!collapsed && children.isEmpty && emptyHint)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: HText(t('li_section_empty'), style: TextStyle(color: p.muted, fontSize: 13)),
          ),
        if (!collapsed) ...children,
      ]),
    );
  }
}
