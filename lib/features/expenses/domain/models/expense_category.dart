import 'package:material_ui/material_ui.dart';

/// Predefined standard expense categories tailored for Egyptian retail and wholesale merchants.
class ExpenseCategory {
  final String id;
  final String nameArabic;
  final IconData icon;

  const ExpenseCategory({
    required this.id,
    required this.nameArabic,
    required this.icon,
  });

  static const List<ExpenseCategory> standardCategories = [
    ExpenseCategory(
      id: 'rent',
      nameArabic: 'إيجار المحل',
      icon: Icons.store_rounded,
    ),
    ExpenseCategory(
      id: 'utilities',
      nameArabic: 'كهرباء ومياه وإنترنت',
      icon: Icons.bolt_rounded,
    ),
    ExpenseCategory(
      id: 'salaries',
      nameArabic: 'مرتبات ويوميات',
      icon: Icons.badge_outlined,
    ),
    ExpenseCategory(
      id: 'packaging',
      nameArabic: 'تعبئة وتغليف وأكياس',
      icon: Icons.inventory_2_outlined,
    ),
    ExpenseCategory(
      id: 'transport',
      nameArabic: 'نقل ومشال وبنزين',
      icon: Icons.local_shipping_outlined,
    ),
    ExpenseCategory(
      id: 'maintenance',
      nameArabic: 'صيانة ونظافة',
      icon: Icons.build_circle_outlined,
    ),
    ExpenseCategory(
      id: 'hospitality',
      nameArabic: 'ضيافة وبوفيه',
      icon: Icons.local_cafe_outlined,
    ),
    ExpenseCategory(
      id: 'government',
      nameArabic: 'ضرائب وتراخيص',
      icon: Icons.gavel_outlined,
    ),
    ExpenseCategory(
      id: 'other',
      nameArabic: 'مصروفات نثرية وأخرى',
      icon: Icons.more_horiz_rounded,
    ),
  ];

  static ExpenseCategory findById(String id) {
    return standardCategories.firstWhere(
      (c) => c.id == id,
      orElse: () => const ExpenseCategory(
        id: 'other',
        nameArabic: 'مصروفات أخرى',
        icon: Icons.more_horiz_rounded,
      ),
    );
  }
}
