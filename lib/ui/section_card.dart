import 'package:flutter/material.dart';

import '../store.dart';
import '../texts.dart';
import 'icons.dart';
import 'theme.dart';
import 'widgets.dart';

/// Sections repliées pour un onglet (clé de [ShopStore.local]).
Set<String> collapsedSections(ShopStore store, String key) {
  final raw = store.local[key];
  return raw is List ? raw.map((e) => e.toString()).toSet() : <String>{};
}

void toggleCollapsedSection(ShopStore store, String key, String id) {
  final s = collapsedSections(store, key);
  if (!s.remove(id)) s.add(id);
  store.setLocal(key, s.toList());
}

/// Id de la section d'affichage : une section disparue -> la première.
String displaySectionId(List<Section> sections, String sectionId) {
  if (sections.isEmpty) return sectionId;
  return sections.any((s) => s.id == sectionId) ? sectionId : sections.first.id;
}

/// Carte d'une section (icône, nom, compteur, repli) partagée par les 3 onglets.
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

  /// Lignes affichées sous l'en-tête quand la carte est dépliée.
  final List<Widget> children;

  /// Widgets avant le compteur (ex. total dépensé).
  final List<Widget> badges;

  /// Widgets après le compteur (ex. bouton « + »).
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
