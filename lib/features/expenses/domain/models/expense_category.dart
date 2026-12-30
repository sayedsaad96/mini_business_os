import 'package:material_ui/material_ui.dart';

import '../../../../core/design/app_icons.dart';

/// Predefined standard expense categories tailored for retail and wholesale merchants.
class ExpenseCategory {
  final String id;
  final String nameArabic;
  final String nameEnglish;
  final IconData icon;

  const ExpenseCategory({
    required this.id,
    required this.nameArabic,
    required this.nameEnglish,
    required this.icon,
  });

  String localizedName(bool isEnglish) => isEnglish ? nameEnglish : nameArabic;

  static const List<ExpenseCategory> standardCategories = [
    ExpenseCategory(
      id: 'rent',
      nameArabic: 'إيجار المحل',
      nameEnglish: 'Shop Rent',
      icon: AppIcons.store,
    ),
    ExpenseCategory(
      id: 'utilities',
      nameArabic: 'كهرباء ومياه وإنترنت',
      nameEnglish: 'Electricity, Water & Internet',
      icon: AppIcons.bolt,
    ),
    ExpenseCategory(
      id: 'salaries',
      nameArabic: 'مرتبات ويوميات',
      nameEnglish: 'Salaries & Wages',
      icon: AppIcons.badge,
    ),
    ExpenseCategory(
      id: 'packaging',
      nameArabic: 'تعبئة وتغليف وأكياس',
      nameEnglish: 'Packaging & Bags',
      icon: AppIcons.products,
    ),
    ExpenseCategory(
      id: 'transport',
      nameArabic: 'نقل ومشال وبنزين',
      nameEnglish: 'Transport & Fuel',
      icon: AppIcons.purchases,
    ),
    ExpenseCategory(
      id: 'maintenance',
      nameArabic: 'صيانة ونظافة',
      nameEnglish: 'Maintenance & Cleaning',
      icon: AppIcons.maintenance,
    ),
    ExpenseCategory(
      id: 'hospitality',
      nameArabic: 'ضيافة وبوفيه',
      nameEnglish: 'Hospitality',
      icon: AppIcons.cafe,
    ),
    ExpenseCategory(
      id: 'government',
      nameArabic: 'ضرائب وتراخيص',
      nameEnglish: 'Taxes & Licenses',
      icon: AppIcons.gavel,
    ),
    ExpenseCategory(
      id: 'other',
      nameArabic: 'مصروفات نثرية وأخرى',
      nameEnglish: 'Miscellaneous & Other',
      icon: AppIcons.more,
    ),
  ];

  static const String customCategoryIdPrefix = 'custom:';

  static bool isStandardId(String id) =>
      standardCategories.any((c) => c.id == id);

  static bool isCustomId(String id) => id.startsWith(customCategoryIdPrefix);

  static String buildCustomCategoryId(String name) {
    final normalized = name.trim().toLowerCase().replaceAll(RegExp(r'\s+'), '_');
    return '$customCategoryIdPrefix$normalized';
  }

  static ExpenseCategory custom({
    required String id,
    required String name,
  }) => ExpenseCategory(
    id: id,
    nameArabic: name,
    nameEnglish: name,
    icon: AppIcons.tag,
  );

  static ExpenseCategory findById(String id) {
    return standardCategories.firstWhere(
      (c) => c.id == id,
      orElse: () => const ExpenseCategory(
        id: 'other',
        nameArabic: 'مصروفات أخرى',
        nameEnglish: 'Other Expenses',
        icon: AppIcons.more,
      ),
    );
  }
}
