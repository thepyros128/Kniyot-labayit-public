import 'package:flutter/material.dart';

/// Icône d'une section à partir de sa clé (voir sectionIcons dans texts.dart).
IconData sectionIcon(String key) {
  switch (key) {
    case 'food':
      return Icons.shopping_basket_outlined;
    case 'clean':
      return Icons.cleaning_services_outlined;
    case 'hygiene':
      return Icons.spa_outlined;
    case 'electric':
      return Icons.electrical_services;
    case 'clothes':
      return Icons.checkroom;
    case 'home':
      return Icons.kitchen_outlined;
    case 'baby':
      return Icons.child_friendly_outlined;
    case 'pet':
      return Icons.pets;
    case 'garden':
      return Icons.yard_outlined;
    case 'tools':
      return Icons.build_outlined;
    case 'gift':
      return Icons.card_giftcard;
    case 'pharmacy':
      return Icons.local_pharmacy_outlined;
    default:
      return Icons.category_outlined;
  }
}
