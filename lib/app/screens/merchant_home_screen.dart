import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/database/app_database.dart';
import '../../core/design/app_colors.dart';
import '../../core/design/app_icons.dart';
import '../../core/design/app_tone.dart';
import '../../core/design/design_tokens.dart';
import '../../core/di/injection.dart';
import '../../core/money/money.dart';
import '../../core/motion/motion.dart';
import '../../core/ui/app_card.dart';
import '../../core/ui/kpi_card.dart';
import '../../core/ui/loading_view.dart';
import '../../core/ui/section_header.dart';
import '../../features/activation/domain/repositories/activation_repository.dart';
import '../../features/auth/presentation/widgets/active_staff_badge.dart';
import '../../core/time/business_time_zone.dart';
import '../../features/reports/domain/repositories/report_repository.dart';
import '../../features/sync/presentation/cubit/sync_cubit.dart';
import '../../features/sync/presentation/widgets/sync_status_badge.dart';
import '../../features/owner/presentation/widgets/app_mode_switcher.dart';
import '../theme_cubit.dart';

/// Merchant operational home: today's pulse, the five core actions and the
/// operations catalog. Data loads once per visit (pull to refresh).
class MerchantHomeScreen extends StatefulWidget {
  const MerchantHomeScreen({super.key});

  @override
  State<MerchantHomeScreen> createState() => _MerchantHomeScreenState();
}

class _MerchantHomeScreenState extends State<MerchantHomeScreen> {
  Merchant? _merchant;
  Branch? _branch;
  Map<String, Money>? _pulse;
  List<String>? _attention;
  bool _pulseLoading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (mounted) setState(() => _pulseLoading = true);
    Merchant? merchant;
    Branch? branch;
    try {
      final results = await Future.wait([
        getIt<ActivationRepository>().getActiveMerchant(),
        getIt<ActivationRepository>().getActiveBranch(),
      ]);
      merchant = results[0] as Merchant?;
      branch = results[1] as Branch?;
    } catch (_) {
      // Home still renders with generic identity when lookup fails.
    }
    if (!mounted) return;
    setState(() {
      _merchant = merchant;
      _branch = branch;
    });

    final pulse = await _loadPulseData(merchant, branch);
    final attention = await _loadAttention(merchant, branch);
    if (!mounted) return;
    setState(() {
      _pulse = pulse;
      _attention = attention;
      _pulseLoading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final semantic = AppSemanticColors.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final isDesktop = MediaQuery.of(context).size.width >= 800;

    final merchant = _merchant;
    final branch = _branch;
    final titleText = merchant?.businessName ?? 'Mini Business OS';
    final subtitleText = branch?.name ?? 'الفرع التشغيلي';

    Widget themeToggle() => IconButton(
      tooltip: 'تبديل المظهر (فاتح/داكن)',
      onPressed: () => context.read<ThemeCubit>().toggle(),
      icon: AnimatedSwitcher(
        duration: AppDurations.base,
        transitionBuilder: (child, animation) => FadeTransition(
          opacity: animation,
          child: ScaleTransition(scale: animation, child: child),
        ),
        child: Icon(
          key: ValueKey(dark),
          dark ? AppIcons.lightMode : AppIcons.darkMode,
          size: 20,
        ),
      ),
    );

    final scaffold = Builder(
      builder: (sheetOpenerContext) => Scaffold(
        appBar: AppBar(
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                titleText,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 16,
                ),
              ),
              Text(
                subtitleText,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11, color: semantic.textSecondary),
              ),
            ],
          ),
          toolbarHeight: MediaQuery.textScalerOf(context).scale(56),
          actions: [
            themeToggle(),
            if (isDesktop &&
                MediaQuery.textScalerOf(context).scale(1) <= 1.3) ...[
              if (merchant != null)
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 220),
                  child: ActiveStaffBadge(
                    merchantId: merchant.id,
                    branchId: branch?.id,
                  ),
                ),
              if (merchant != null)
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 132),
                  child: SyncStatusBadge(
                    merchantId: merchant.id,
                    branchId: branch?.id,
                  ),
                ),
              if (MediaQuery.of(context).size.width >= 1100)
                Container(
                  margin: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: semantic.innerTile,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(AppIcons.success, color: semantic.success, size: 12),
                      const SizedBox(width: 6),
                      Text(
                        'الفرع متصل • محلي',
                        style: TextStyle(
                          color: semantic.textSecondary,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 8),
                child: AppModeSwitcher(isOwnerMode: false),
              ),
            ] else
              IconButton(
                tooltip: 'إجراءات المتجر',
                icon: const Icon(AppIcons.more),
                onPressed: () => showModalBottomSheet<void>(
                  context: sheetOpenerContext,
                  builder: (sheetContext) => SafeArea(
                    child: Padding(
                      padding: const EdgeInsets.all(AppSpacing.lg),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (merchant != null)
                            Align(
                              alignment: AlignmentDirectional.centerStart,
                              child: ActiveStaffBadge(
                                merchantId: merchant.id,
                                branchId: branch?.id,
                              ),
                            ),
                          if (merchant != null &&
                              getIt.isRegistered<SyncCubit>())
                            Align(
                              alignment: AlignmentDirectional.centerStart,
                              child: SyncStatusBadge(
                                merchantId: merchant.id,
                                branchId: branch?.id,
                                cubit: sheetOpenerContext.read<SyncCubit>(),
                              ),
                            ),
                          const SizedBox(height: AppSpacing.sm),
                          ListTile(
                            leading: Icon(
                              dark ? AppIcons.lightMode : AppIcons.darkMode,
                            ),
                            title: Text(dark ? 'الوضع الفاتح' : 'الوضع الداكن'),
                            onTap: () => context.read<ThemeCubit>().toggle(),
                          ),
                          AppModeSwitcher(
                            isOwnerMode: false,
                            onToggle: () {
                              Navigator.pop(sheetContext);
                              context.go('/owner');
                            },
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
        body: RefreshIndicator(
          onRefresh: _load,
          child: SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SectionHeader(title: 'نبض النشاط اليوم (Owner Pulse)'),
                _buildPulseCards(isDesktop),
                const SizedBox(height: AppSpacing.xl),
                RepaintBoundary(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const SectionHeader(title: 'العمليات الأساسية'),
                      _buildCoreActionButtons(context, isDesktop),
                    ],
                  ),
                ),
                const SizedBox(height: AppSpacing.xl),
                RepaintBoundary(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const SectionHeader(title: 'إدارة العمليات والأنشطة'),
                      _buildCatalogAndInventoryCards(context),
                    ],
                  ),
                ),
                const SizedBox(height: AppSpacing.xl),
                _AttentionCard(signals: _attention),
              ],
            ),
          ),
        ),
      ),
    );

    if (merchant == null || !getIt.isRegistered<SyncCubit>()) return scaffold;
    return BlocProvider<SyncCubit>(
      key: ValueKey((merchant.id, branch?.id)),
      create: (_) => getIt<SyncCubit>(param1: merchant.id, param2: branch?.id),
      child: scaffold,
    );
  }

  // ---------- Pulse (today snapshot) ----------

  Widget _buildPulseCards(bool isDesktop) {
    final pulse = _pulse;
    if (pulse == null) {
      return _pulseLoading
          ? const LoadingView(items: 4, gridStyle: true)
          : const Text('تعذر تحميل مؤشرات الفرع. اسحب للتحديث.');
    }

    Widget moneyCard({
      required int index,
      required String label,
      required Money money,
      required IconData icon,
      required AppTone tone,
    }) {
      return StaggeredEntrance(
        index: index,
        child: KpiCard(
          label: label,
          value: money.formatArabic(),
          numericValue: money.majorUnits,
          valueFormatter: (t) => Money.fromMajor(t).formatArabic(),
          icon: icon,
          accentTone: tone,
        ),
      );
    }

    final cards = [
      moneyCard(
        index: 0,
        label: 'مبيعات اليوم',
        money: pulse['sales']!,
        icon: AppIcons.pointOfSale,
        tone: AppTone.success,
      ),
      moneyCard(
        index: 1,
        label: 'المقبوض اليوم',
        money: pulse['collections']!,
        icon: AppIcons.wallet,
        tone: AppTone.success,
      ),
      moneyCard(
        index: 2,
        label: 'ليا عند العملاء',
        money: pulse['receivables']!,
        icon: AppIcons.debt,
        tone: AppTone.warning,
      ),
      moneyCard(
        index: 3,
        label: 'عليا للموردين',
        money: pulse['payables']!,
        icon: AppIcons.purchases,
        tone: AppTone.danger,
      ),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        final columns =
            isDesktop && MediaQuery.textScalerOf(context).scale(1) <= 1.3
            ? 4
            : (constraints.maxWidth >= 600 ? 2 : 1);
        final width = (constraints.maxWidth - (columns - 1) * 8) / columns;
        return Wrap(
          spacing: 8,
          runSpacing: 8,
          children: cards
              .map((card) => SizedBox(width: width, child: card))
              .toList(),
        );
      },
    );
  }

  Future<Map<String, Money>?> _loadPulseData(
    Merchant? merchant,
    Branch? branch,
  ) async {
    if (merchant == null || branch == null) return null;
    try {
      final reports = getIt<ReportRepository>();
      final daily = await reports.getDailyClosingSummary(
        merchantId: merchant.id,
        branchId: branch.id,
        date: BusinessTimeZone.dateAt(DateTime.now(), branch.businessTimeZone),
      );
      final debts = await reports.getDebtsAgingReport(
        merchantId: merchant.id,
        branchId: branch.id,
      );
      return {
        'sales': daily.netSales,
        'collections': daily.netCollections,
        'receivables': debts.totalCustomerReceivables,
        'payables': debts.totalSupplierPayables,
      };
    } catch (_) {
      return null;
    }
  }

  Future<List<String>?> _loadAttention(
    Merchant? merchant,
    Branch? branch,
  ) async {
    if (merchant == null || branch == null) return null;
    try {
      final reports = getIt<ReportRepository>();
      final inventory = await reports.getInventoryValuationReport(
        merchantId: merchant.id,
        branchId: branch.id,
      );
      final debts = await reports.getDebtsAgingReport(
        merchantId: merchant.id,
        branchId: branch.id,
      );
      final overdue =
          debts.receivables0To30 +
          debts.receivables31To60 +
          debts.receivables60Plus;
      return [
        if (inventory.outOfStockCount > 0)
          '${inventory.outOfStockCount} صنف نفد من المخزون',
        if (inventory.lowStockCount > 0)
          '${inventory.lowStockCount} صنف تحت حد الطلب',
        if (overdue.isPositive) 'مستحقات متأخرة: ${overdue.formatArabic()}',
      ];
    } catch (_) {
      return null;
    }
  }
  // ---------- The 5 core actions ----------

  Widget _buildCoreActionButtons(BuildContext context, bool isDesktop) {
    final actions = [
      _CoreActionTile(
        index: 0,
        title: 'بعت',
        subtitle: 'تسجيل بيع جديد',
        icon: AppIcons.pointOfSale,
        tone: AppTone.success,
        onTap: () => context.push('/pos'),
      ),
      _CoreActionTile(
        index: 1,
        title: 'اشتريت',
        subtitle: 'فاتورة مشتريات',
        icon: AppIcons.import,
        tone: AppTone.info,
        onTap: () => context.push('/purchases/new'),
      ),
      _CoreActionTile(
        index: 2,
        title: 'قبضت',
        subtitle: 'تحصيل من عميل',
        icon: AppIcons.moneyIn,
        tone: AppTone.success,
        onTap: () => context.push('/receipts/new'),
      ),
      _CoreActionTile(
        index: 3,
        title: 'دفعت',
        subtitle: 'سداد لمورد',
        icon: AppIcons.moneyOut,
        tone: AppTone.warning,
        onTap: () => context.push('/disbursements/new'),
      ),
      _CoreActionTile(
        index: 4,
        title: 'صرفت',
        subtitle: 'تسجيل مصروف',
        icon: AppIcons.expenses,
        tone: AppTone.danger,
        onTap: () => context.push('/expenses/new'),
      ),
    ];

    if (isDesktop && MediaQuery.textScalerOf(context).scale(1) <= 1.3) {
      return Row(
        children: actions
            .map(
              (a) => Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: a,
                ),
              ),
            )
            .toList(),
      );
    }
    return Column(
      children: actions
          .map(
            (a) => Padding(padding: const EdgeInsets.only(bottom: 8), child: a),
          )
          .toList(),
    );
  }

  // ---------- Operations catalog ----------

  Widget _buildCatalogAndInventoryCards(BuildContext context) {
    final entries = [
      const _NavEntry(
        title: 'المنتجات والأصناف',
        subtitle: 'إدارة الكتالوج، الباركود، وحدات التعبئة والأسعار',
        route: '/products',
        icon: AppIcons.products,
        tone: AppTone.success,
      ),
      const _NavEntry(
        title: 'المخزون وسجل الحركات',
        subtitle: 'متابعة الأرصدة، جرد الأصناف، التسويات وتسجيل التوالف',
        route: '/inventory',
        icon: AppIcons.inventory,
        tone: AppTone.info,
      ),
      const _NavEntry(
        title: 'العملاء والموردين والحسابات',
        subtitle: 'إدارة ديون العملاء، مستحقات الموردين، الخزائن، وسندات القبض والدفع',
        route: '/parties',
        icon: AppIcons.customers,
        tone: AppTone.warning,
      ),
      const _NavEntry(
        title: 'سجل فواتير المشتريات',
        subtitle:
            'متابعة فواتير التوريد، تسويات الدفع، ومستحقات الموردين الآجلة',
        route: '/purchases',
        icon: AppIcons.cheques,
        tone: AppTone.info,
      ),
      const _NavEntry(
        title: 'سجل المصروفات التشغيلية',
        subtitle: 'متابعة الإيجار، المرتبات، الفواتير ومصروفات التشغيل اليومية',
        route: '/expenses',
        icon: AppIcons.expenses,
        tone: AppTone.danger,
      ),
      const _NavEntry(
        title: 'إدارة الخزينة والوردية (Shifts)',
        subtitle: 'فتح وغلق الورديات، جرد النقدية بالدرج، وحساب العجز والزيادة',
        route: '/shifts',
        icon: AppIcons.shifts,
        tone: AppTone.neutral,
      ),
      const _NavEntry(
        title: 'المرتجعات والاستبدال',
        subtitle:
            'سجل مرتجعات المبيعات والمشتريات، الاستبدال، وفواتير الـ Void',
        route: '/returns',
        icon: AppIcons.returns,
        tone: AppTone.danger,
      ),
      const _NavEntry(
        title: 'فريق العمل والصلاحيات',
        subtitle: 'إدارة الموظفين، رموز PIN، حدود الخصم وسجل تدقيق الموافقات',
        route: '/staff',
        icon: AppIcons.staff,
        tone: AppTone.neutral,
      ),
      const _NavEntry(
        title: 'التقارير والإحصائيات واليومية',
        subtitle: 'تقرير Z لليومية، الأرباح والخسائر، تقييم المخزون، أعمار الديون وتصدير Excel',
        route: '/reports',
        icon: AppIcons.reports,
        tone: AppTone.info,
      ),
      const _NavEntry(
        title: 'النسخ الاحتياطي وحماية البيانات',
        subtitle: 'تصدير واستيراد البيانات، فحص البصمة الرقمية، واستعادة النظام بأمان',
        route: '/backup',
        icon: AppIcons.backup,
        tone: AppTone.success,
      ),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        final crossAxisCount = constraints.maxWidth >= 900
            ? 3
            : (constraints.maxWidth >= 600 ? 2 : 1);
        final itemWidth = crossAxisCount == 1
            ? constraints.maxWidth
            : (constraints.maxWidth - (crossAxisCount - 1) * 10) /
                  crossAxisCount;
        return Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            for (var i = 0; i < entries.length; i++)
              SizedBox(
                width: itemWidth,
                child: StaggeredEntrance(
                  index: i,
                  child: _NavCard(entry: entries[i]),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _NavEntry {
  final String title;
  final String subtitle;
  final String route;
  final IconData icon;
  final AppTone tone;

  const _NavEntry({
    required this.title,
    required this.subtitle,
    required this.route,
    required this.icon,
    required this.tone,
  });
}

/// Card in the operations grid: tinted icon tile + title + hint + chevron.
class _NavCard extends StatelessWidget {
  final _NavEntry entry;

  const _NavCard({required this.entry});

  @override
  Widget build(BuildContext context) {
    final semantic = AppSemanticColors.of(context);
    final (accent, container) = entry.tone.resolveColors(context);

    return AppCard(
      onTap: () => context.push(entry.route),
      child: Row(
        children: [
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              color: container,
              borderRadius: BorderRadius.circular(AppRadius.md),
            ),
            child: Icon(entry.icon, color: accent, size: 24),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  entry.title,
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 15,
                    color: semantic.textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  entry.subtitle,
                  style: TextStyle(
                    fontSize: 12,
                    color: semantic.textSecondary,
                    height: 1.5,
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Icon(AppIcons.chevronForward, size: 16, color: semantic.textFaint),
        ],
      ),
    );
  }
}

/// One of the five core money actions; visually stronger than nav cards.
class _CoreActionTile extends StatelessWidget {
  final int index;
  final String title;
  final String subtitle;
  final IconData icon;
  final AppTone tone;
  final VoidCallback onTap;

  const _CoreActionTile({
    required this.index,
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.tone,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final semantic = AppSemanticColors.of(context);
    final (accent, container) = tone.resolveColors(context);

    return StaggeredEntrance(
      index: index,
      child: AppCard(
        onTap: onTap,
        borderColor: accent.withValues(alpha: 0.35),
        child: Row(
          children: [
            Container(
              width: 46,
              height: 46,
              decoration: BoxDecoration(
                color: container,
                borderRadius: BorderRadius.circular(AppRadius.md),
              ),
              child: Icon(icon, color: accent, size: 23),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: accent,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: TextStyle(
                      fontSize: 11.5,
                      color: semantic.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            Icon(AppIcons.chevronForward, size: 15, color: semantic.textFaint),
          ],
        ),
      ),
    );
  }
}

/// Decision-inbox placeholder strip; amber tone adapts to dark mode.
class _AttentionCard extends StatelessWidget {
  final List<String>? signals;
  const _AttentionCard({required this.signals});

  @override
  Widget build(BuildContext context) {
    final (accent, container) = AppTone.warning.resolveColors(context);
    final semantic = AppSemanticColors.of(context);

    return AppCard(
      background: container,
      borderColor: container,
      child: Row(
        children: [
          Icon(AppIcons.info, color: accent, size: 26),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'مركز القرارات (Decision Inbox)',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 15,
                    color: semantic.textPrimary,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  signals == null
                      ? 'تعذر تحميل تنبيهات المخزون والمستحقات.'
                      : signals!.isEmpty
                      ? 'لا توجد تنبيهات للمخزون أو المستحقات المتأخرة.'
                      : signals!.join(' • '),
                  style: TextStyle(
                    fontSize: 12.5,
                    color: semantic.textSecondary,
                    height: 1.6,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
