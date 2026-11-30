import 'package:material_ui/material_ui.dart';

import '../../../../core/design/app_icons.dart';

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
      icon: AppIcons.store,
    ),
    ExpenseCategory(
      id: 'utilities',
      nameArabic: 'كهرباء ومياه وإنترنت',
      icon: AppIcons.bolt,
    ),
    ExpenseCategory(
      id: 'salaries',
      nameArabic: 'مرتبات ويوميات',
      icon: AppIcons.badge,
    ),
    ExpenseCategory(
      id: 'packaging',
      nameArabic: 'تعبئة وتغليف وأكياس',
      icon: AppIcons.products,
    ),
    ExpenseCategory(
      id: 'transport',
      nameArabic: 'نقل ومشال وبنزين',
      icon: AppIcons.purchases,
    ),
    ExpenseCategory(
      id: 'maintenance',
      nameArabic: 'صيانة ونظافة',
      icon: AppIcons.maintenance,
    ),
    ExpenseCategory(
      id: 'hospitality',
      nameArabic: 'ضيافة وبوفيه',
      icon: AppIcons.cafe,
    ),
    ExpenseCategory(
      id: 'government',
      nameArabic: 'ضرائب وتراخيص',
      icon: AppIcons.gavel,
    ),
    ExpenseCategory(
      id: 'other',
      nameArabic: 'مصروفات نثرية وأخرى',
      icon: AppIcons.more,
    ),
  ];

  static ExpenseCategory findById(String id) {
    return standardCategories.firstWhere(
      (c) => c.id == id,
      orElse: () => const ExpenseCategory(
        id: 'other',
        nameArabic: 'مصروفات أخرى',
        icon: AppIcons.more,
      ),
    );
  }
}
