import 'package:material_ui/material_ui.dart';

import '../core/l10n/app_locale_state.dart';
import '../core/money/money.dart';

/// Inherited scope broadcasting the active app [Locale] to every route, dialog,
/// bottom sheet, and overlay under [MaterialApp].
class AppLocaleScope extends InheritedWidget {
  const AppLocaleScope({
    super.key,
    required this.locale,
    required super.child,
  });

  final Locale locale;

  static Locale? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppLocaleScope>()?.locale;

  @override
  bool updateShouldNotify(AppLocaleScope oldWidget) =>
      oldWidget.locale != locale;
}

/// Lightweight bilingual string lookup (Arabic RTL & English LTR).
class AppStrings {
  const AppStrings._(this.isEnglish);

  final bool isEnglish;

  factory AppStrings.forLocale(Locale locale) =>
      AppStrings._(locale.languageCode == 'en');

  factory AppStrings.of(BuildContext context) {
    final scopedLocale = AppLocaleScope.maybeOf(context);
    if (scopedLocale != null) {
      return AppStrings.forLocale(scopedLocale);
    }
    final loc = Localizations.maybeLocaleOf(context);
    if (loc != null &&
        loc.countryCode == null &&
        (loc.languageCode == 'ar' || loc.languageCode == 'en')) {
      return AppStrings.forLocale(loc);
    }
    // Preserve standalone widget tests using bare MaterialApp (which defaults
    // to Locale('en', 'US')) while still honoring AppLocaleState.
    return AppStrings._(AppLocaleState.isEnglish);
  }

  String _t(String ar, String en) => isEnglish ? en : ar;

  String tr(String ar, String en) => _t(ar, en);

  String formatMoney(Money money, {bool includeCurrency = true}) =>
      money.formatLocalized(isEnglish, includeCurrency: includeCurrency);

  String formatDate(DateTime dt, {String separator = '/'}) =>
      formatLocalizedDate(dt, separator: separator);

  String formatDateTime(DateTime dt, {String dateSeparator = '/'}) =>
      formatLocalizedDateTime(
        dt,
        isEnglish: isEnglish,
        dateSeparator: dateSeparator,
      );

  String formatDateTime24(DateTime dt, {String dateSeparator = '/'}) =>
      formatLocalizedDateTime24(dt, dateSeparator: dateSeparator);

  String formatTime(DateTime dt) =>
      formatLocalizedTime(dt, isEnglish: isEnglish);

  // Common actions & labels
  String get save => _t('حفظ', 'Save');
  String get cancel => _t('إلغاء', 'Cancel');
  String get delete => _t('حذف', 'Delete');
  String get confirm => _t('تأكيد', 'Confirm');
  String get close => _t('إغلاق', 'Close');
  String get add => _t('إضافة', 'Add');
  String get edit => _t('تعديل', 'Edit');
  String get search => _t('بحث', 'Search');
  String get apply => _t('تطبيق', 'Apply');
  String get reset => _t('إعادة ضبط', 'Reset');
  String get print => _t('طباعة', 'Print');
  String get share => _t('مشاركة', 'Share');
  String get exportPdf => _t('تصدير PDF', 'Export PDF');
  String get exportCsv => _t('تصدير CSV', 'Export CSV');
  String get yes => _t('نعم', 'Yes');
  String get no => _t('لا', 'No');
  String get ok => _t('حسناً', 'OK');
  String get backToHome => _t('العودة للرئيسية', 'Back to Home');
  String get signIn => _t('تسجيل الدخول', 'Sign In');
  String get switchUser => _t('تبديل المستخدم', 'Switch User');
  String get lockSession => _t('قفل الجلسة', 'Lock Session');

  // Common
  String get defaultBranchSubtitle => _t('الفرع التشغيلي', 'Operating Branch');
  String get toggleThemeTooltip =>
      _t('تبديل المظهر (فاتح/داكن)', 'Toggle Theme (Light/Dark)');
  String get lightMode => _t('الوضع الفاتح', 'Light Mode');
  String get darkMode => _t('الوضع الداكن', 'Dark Mode');
  String get storeActionsTooltip => _t('إجراءات المتجر', 'Store Actions');
  String get branchLocalConnected =>
      _t('الفرع متصل • محلي', 'Branch Connected • Local');
  // Intentionally displays the target language name/code for quick toggling.
  String get languageToggleLabel => _t('EN', 'عربي');
  String get languageToggleTooltip =>
      _t('تغيير اللغة إلى الإنجليزية', 'Switch language to Arabic');
  String get switchLanguageMenu => _t(
    'اللغة: العربية (تبديل إلى الإنجليزية)',
    'Language: English (Switch to Arabic)',
  );
  String get signInButtonLabel => _t('تسجيل الدخول', 'Sign In');

  // Home sections
  String get ownerPulseHeading => _t('نبض النشاط اليوم', "Today's Pulse");
  String get coreActionsHeading => _t('العمليات الأساسية', 'Core Actions');
  String get catalogHeading =>
      _t('إدارة العمليات والأنشطة', 'Operations & Modules');
  String get signInForPulse => _t(
    'سجّل الدخول بحساب مخوّل لعرض مؤشرات الفرع.',
    'Sign in with an authorized account to view branch metrics.',
  );
  String get pulseLoadFailed => _t(
    'تعذر تحميل مؤشرات الفرع. اسحب للتحديث.',
    'Unable to load branch metrics. Pull to refresh.',
  );
  String get todaySales => _t('مبيعات اليوم', "Today's Sales");
  String get todayCollections => _t('المقبوض اليوم', "Today's Collections");
  String get customerReceivables => _t('ليا عند العملاء', 'Receivables');
  String get supplierPayables => _t('عليا للموردين', 'Payables');

  // 5 core actions
  String get soldTitle => _t('بعت', 'Sold');
  String get soldSubtitle => _t('تسجيل بيع جديد', 'New sale');
  String get boughtTitle => _t('اشتريت', 'Bought');
  String get boughtSubtitle => _t('فاتورة مشتريات', 'Purchase invoice');
  String get collectedTitle => _t('قبضت', 'Collected');
  String get collectedSubtitle => _t('تحصيل من عميل', 'Customer receipt');
  String get paidTitle => _t('دفعت', 'Paid');
  String get paidSubtitle => _t('سداد لمورد', 'Supplier payment');
  String get spentTitle => _t('صرفت', 'Spent');
  String get spentSubtitle => _t('تسجيل مصروف', 'Record expense');

  // Navigation shell
  String get navHome => _t('الرئيسية', 'Home');
  String get navSales => _t('المبيعات', 'Sales');
  String get navAccounts => _t('الحسابات', 'Accounts');
  String get navMore => _t('المزيد', 'More');
  String get quickActionFab => _t('+ عملية', '+ Action');
  String get quickActionsTitle => _t('عملية سريعة', 'Quick Action');
  String get hideSidebarTooltip => _t('إخفاء القائمة الجانبية', 'Hide sidebar');
  String get showSidebarTooltip => _t('إظهار القائمة الجانبية', 'Show sidebar');

  // Operations catalog & sidebar entries
  String get catPos => _t('نقطة البيع', 'Point of Sale');
  String get catSales => _t('سجل المبيعات', 'Sales Log');
  String get catProducts => _t('المنتجات والأصناف', 'Products & Items');
  String get catProductsSub => _t(
    'إدارة الكتالوج، الباركود، وحدات التعبئة والأسعار',
    'Manage catalog, barcodes, packaging units and prices',
  );
  String get catInventory => _t('المخزون وسجل الحركات', 'Inventory & Movements');
  String get catInventorySub => _t(
    'متابعة الأرصدة، جرد الأصناف، التسويات وتسجيل التوالف',
    'Track stock levels, counts, adjustments and damaged goods',
  );
  String get catParties =>
      _t('العملاء والموردين والحسابات', 'Customers, Suppliers & Accounts');
  String get catPartiesSub => _t(
    'إدارة ديون العملاء، مستحقات الموردين، الخزائن، وسندات القبض والدفع',
    'Manage receivables, payables, cash accounts and vouchers',
  );
  String get catPurchases => _t('سجل فواتير المشتريات', 'Purchase Invoices');
  String get catPurchasesSub => _t(
    'متابعة فواتير التوريد، تسويات الدفع، ومستحقات الموردين الآجلة',
    'Track incoming invoices, settlements and supplier dues',
  );
  String get catExpenses => _t('سجل المصروفات التشغيلية', 'Operating Expenses');
  String get catExpensesSub => _t(
    'متابعة الإيجار، المرتبات، الفواتير ومصروفات التشغيل اليومية',
    'Track rent, salaries, bills and daily operating costs',
  );
  String get catShifts => _t('إدارة الخزينة والوردية', 'Cash Drawer & Shifts');
  String get catShiftsSub => _t(
    'فتح وغلق الورديات، جرد النقدية بالدرج، وحساب العجز والزيادة',
    'Open/close shifts, count cash drawer and track variance',
  );
  String get catReturns => _t('المرتجعات والاستبدال', 'Returns & Exchanges');
  String get catReturnsSub => _t(
    'سجل مرتجعات المبيعات والمشتريات، الاستبدال، والفواتير الملغاة',
    'Track sale/purchase returns, exchanges and voided invoices',
  );
  String get catStaff => _t('فريق العمل والصلاحيات', 'Staff & Permissions');
  String get catStaffSub => _t(
    'إدارة الموظفين، رموز PIN، حدود الخصم وسجل تدقيق الموافقات',
    'Manage team, PINs, discount policies and approval audit logs',
  );
  String get catReports =>
      _t('التقارير والإحصائيات واليومية', 'Reports & Analytics');
  String get catReportsSub => _t(
    'تقرير إقفال اليومية، الأرباح والخسائر، تقييم المخزون، أعمار الديون وتصدير البيانات',
    'Daily Z-Report, P&L, inventory valuation, debt aging and exports',
  );
  String get catBackup =>
      _t('النسخ الاحتياطي وحماية البيانات', 'Backup & Recovery');
  String get catBackupSub => _t(
    'تصدير واستيراد البيانات، فحص البصمة الرقمية، واستعادة النظام بأمان',
    'Export/import backups, verify checksums and restore safely',
  );
  String get catSettings =>
      _t('إعدادات النشاط والضرائب', 'Business & Tax Settings');
  String get catSettingsSub => _t(
    'بيانات النشاط، الفرع، العملة، قواعد الضريبة وتفضيلات البيع',
    'Business profile, branch, currency, tax rules and defaults',
  );

  // Short sidebar navigation labels
  String get sideProducts => _t('المنتجات', 'Products');
  String get sideInventory => _t('المخزون', 'Inventory');
  String get sideParties => _t('الحسابات', 'Accounts');
  String get sidePurchases => _t('المشتريات', 'Purchases');
  String get sideExpenses => _t('المصروفات', 'Expenses');
  String get sideShifts => _t('الورديات', 'Shifts');
  String get sideReturns => _t('المرتجعات', 'Returns');
  String get sideStaff => _t('الموظفون', 'Staff');
  String get sideReports => _t('التقارير', 'Reports');
  String get sideBackup => _t('النسخ الاحتياطي', 'Backup');
  String get sideSettings => _t('الإعدادات', 'Settings');

  // Attention card
  String get decisionInboxTitle => _t('مركز القرارات', 'Decision Inbox');
  String get attentionRestricted => _t(
    'سجّل الدخول بحساب مخوّل لعرض تنبيهات المخزون والمستحقات.',
    'Sign in with an authorized account to view stock and receivable alerts.',
  );
  String get attentionLoadFailed => _t(
    'تعذر تحميل تنبيهات المخزون والمستحقات.',
    'Unable to load stock and receivable alerts.',
  );
  String get attentionEmpty => _t(
    'لا توجد تنبيهات للمخزون أو المستحقات المتأخرة.',
    'No inventory or overdue balance alerts.',
  );

  // Common state labels
  String get loading => _t('جارٍ التحميل...', 'Loading...');
  String get noData => _t('لا توجد بيانات متاحة', 'No data available');
  String get staleData => _t('بيانات غير محدثة', 'Stale data');
  String get retry => _t('إعادة المحاولة', 'Retry');
}

/// Concise BuildContext helpers for reactive localization across screens.
extension AppLocalizationContext on BuildContext {
  AppStrings get l10n => AppStrings.of(this);
  bool get isEnglish => AppStrings.of(this).isEnglish;
  String tr(String ar, String en) => AppStrings.of(this).tr(ar, en);
  String formatMoney(Money money, {bool includeCurrency = true}) =>
      AppStrings.of(this).formatMoney(money, includeCurrency: includeCurrency);
}
