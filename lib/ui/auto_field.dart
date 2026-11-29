import 'package:flutter/material.dart';

import 'widgets.dart';

/// Champ de texte avec suggestions (noms de produits, magasins…).
class AutoField extends StatefulWidget {
  const AutoField({
    super.key,
    required this.controller,
    required this.options,
    required this.label,
    this.onSelected,
    this.autofocus = false,
    this.showAllWhenEmpty = false,
  });

  final TextEditingController controller;
  final Iterable<String> options;
  final String label;
  final ValueChanged<String>? onSelected;
  final bool autofocus;
  final bool showAllWhenEmpty;

  @override
  State<AutoField> createState() => _AutoFieldState();
}

class _AutoFieldState extends State<AutoField> {
  final FocusNode _focus = FocusNode();

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RawAutocomplete<String>(
      textEditingController: widget.controller,
      focusNode: _focus,
      optionsBuilder: (TextEditingValue value) {
        final q = value.text.trim();
        if (q.isEmpty) {
          return widget.showAllWhenEmpty ? widget.options.take(8) : const Iterable<String>.empty();
        }
        return widget.options.where((o) => o.contains(q) && o != q).take(8);
      },
      onSelected: widget.onSelected,
      fieldViewBuilder: (context, controller, focusNode, onFieldSubmitted) => TextField(
        controller: controller,
        focusNode: focusNode,
        autofocus: widget.autofocus,
        textDirection: TextDirection.rtl,
        textAlign: TextAlign.left,
        decoration: InputDecoration(labelText: widget.label),
        onSubmitted: (_) => onFieldSubmitted(),
      ),
      optionsViewBuilder: (context, onSelected, options) => Align(
        alignment: Alignment.topLeft,
        child: Material(
          elevation: 4,
          borderRadius: BorderRadius.circular(8),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 220, maxWidth: 300),
            child: ListView.builder(
              padding: EdgeInsets.zero,
              shrinkWrap: true,
              itemCount: options.length,
              itemBuilder: (context, i) {
                final o = options.elementAt(i);
                return ListTile(dense: true, title: HText(o), onTap: () => onSelected(o));
              },
            ),
          ),
        ),
      ),
    );
  }
}
