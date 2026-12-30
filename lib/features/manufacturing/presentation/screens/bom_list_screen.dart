import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../app/app_strings.dart';
import '../../../../core/design/app_colors.dart';
import '../../../../core/design/app_icons.dart';
import '../../../../core/design/app_tone.dart';
import '../../../../core/design/design_tokens.dart';
import '../../../../core/di/injection.dart';
import '../../../../core/ui/app_card.dart';
import '../../../../core/ui/app_snack_bar.dart';
import '../../../../core/ui/loading_view.dart';
import '../../../../core/ui/page_layout.dart';
import '../../../../core/ui/search_field.dart';
import '../../../../core/ui/state_views.dart';
import '../../../../core/ui/status_pill.dart';
import '../../../activation/domain/repositories/activation_repository.dart';
import '../../../auth/domain/models/app_capability.dart';
import '../../../auth/domain/services/staff_access_authorizer.dart';
import '../../domain/models/bill_of_material.dart';
import '../../domain/repositories/bom_repository.dart';
import '../../domain/services/bom_cost_calculator.dart';
import 'bom_form_screen.dart';

class BomListScreen extends StatefulWidget {
  const BomListScreen({super.key});

  @override
  State<BomListScreen> createState() => _BomListScreenState();
}

class _BomListScreenState extends State<BomListScreen> {
  final _searchController = TextEditingController();

  String? _merchantId;
  String? _branchId;
  List<BillOfMaterial> _boms = [];
  bool _showInactive = false;
  bool _loading = true;
  String? _error;

  bool get _canManage =>
      _branchId != null &&
      getIt<StaffAccessAuthorizer>().canAccess(
        AppCapability.manageManufacturing,
        branchId: _branchId,
      );

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final actRepo = getIt<ActivationRepository>();
      final merchant = await actRepo.getActiveMerchant();
      final branch = await actRepo.getActiveBranch();
      if (merchant == null || branch == null) {
        if (!mounted) return;
        setState(() {
          _loading = false;
          _error = context.tr(
            'يجب تفعيل الفرع أولاً',
            'Please activate a branch first',
          );
        });
        return;
      }
      _merchantId = merchant.id;
      _branchId = branch.id;

      final boms = await getIt<BomRepository>().getBoms(
        merchantId: merchant.id,
        branchId: branch.id,
        includeInactive: true,
      );
      if (!mounted) return;
      setState(() {
        _boms = boms;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.toString();
      });
    }
  }

  Future<void> _openForm({String? bomId, bool createNewVersion = false}) async {
    final router = GoRouter.maybeOf(context);
    if (router != null) {
      final path = bomId == null
          ? '/manufacturing/boms/new'
          : '/manufacturing/boms/$bomId/edit${createNewVersion ? '?newVersion=1' : ''}';
      await context.push(path);
    } else {
      await Navigator.of(context).push<bool>(
        MaterialPageRoute(
          builder: (_) =>
              BomFormScreen(bomId: bomId, createNewVersion: createNewVersion),
        ),
      );
    }
    if (mounted) await _load();
  }

  Future<void> _archiveBom(BillOfMaterial bom) async {
    final merchantId = _merchantId;
    final branchId = _branchId;
    if (merchantId == null || branchId == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        title: Text(context.tr('أرشفة الوصفة', 'Archive Recipe')),
        content: Text(
          context.tr(
            'هل تريد إيقاف الوصفة "${bom.name}"؟ ستبقى محفوظة لأوامر التشغيل السابقة.',
            'Archive recipe "${bom.name}"? Past production orders remain intact.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogCtx, false),
            child: Text(context.tr('إلغاء', 'Cancel')),
          ),
          FilledButton(
            key: const Key('bom-archive-confirm'),
            onPressed: () => Navigator.pop(dialogCtx, true),
            child: Text(context.tr('أرشفة', 'Archive')),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await getIt<BomRepository>().archiveBom(
        bom.id,
        merchantId: merchantId,
        branchId: branchId,
      );
      if (!mounted) return;
      showAppSnackBar(
        context,
        context.tr('تمت أرشفة الوصفة', 'Recipe archived'),
        type: AppSnackBarType.success,
      );
      await _load();
    } catch (e) {
      if (!mounted) return;
      showAppSnackBar(context, e.toString(), type: AppSnackBarType.error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final query = _searchController.text.trim().toLowerCase();
    final filtered = _boms.where((b) {
      if (!_showInactive && !b.isActive) return false;
      if (query.isEmpty) return true;
      return b.name.toLowerCase().contains(query) ||
          (b.outputProductName?.toLowerCase().contains(query) ?? false);
    }).toList();

    return Scaffold(
      appBar: AppBar(
        title: AppBarTitle(
          icon: AppIcons.calculate,
          title: context.tr('قوائم المكونات (BOM)', 'Bills of Materials (BOM)'),
          tone: AppTone.info,
        ),
        actions: [
          IconButton(
            icon: const Icon(AppIcons.refresh),
            tooltip: context.tr('تحديث', 'Refresh'),
            onPressed: _load,
          ),
        ],
      ),
      floatingActionButton: _canManage
          ? FloatingActionButton.extended(
              key: const Key('bom-add-fab'),
              onPressed: () => _openForm(),
              icon: const Icon(AppIcons.add),
              label: Text(context.tr('وصفة جديدة', 'New Recipe')),
            )
          : null,
      body: PageContainer(
        maxWidth: 1080,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.lg,
                AppSpacing.md,
                AppSpacing.lg,
                AppSpacing.sm,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: SearchField(
                      controller: _searchController,
                      hintText: context.tr(
                        'ابحث باسم الوصفة أو المنتج...',
                        'Search by recipe or product...',
                      ),
                      onChanged: (_) => setState(() {}),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilterChip(
                    key: const Key('bom-show-inactive-chip'),
                    label: Text(context.tr('الأرشيف', 'Archived')),
                    selected: _showInactive,
                    onSelected: (v) => setState(() => _showInactive = v),
                  ),
                ],
              ),
            ),
            Expanded(
              child: _loading
                  ? const LoadingView(items: 4)
                  : _error != null
                  ? ErrorStateView(message: _error!, onRetry: _load)
                  : filtered.isEmpty
                  ? EmptyStateView(
                      icon: AppIcons.calculate,
                      title: context.tr(
                        'لا توجد وصفات مسجلة بعد',
                        'No recipes yet',
                      ),
                      hint: context.tr(
                        'أضف قائمة مكونات لكل منتج تام أو نصف مصنّع لحساب التكلفة المعيارية',
                        'Define materials per finished or semi-finished product to estimate cost',
                      ),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(
                        AppSpacing.lg,
                        AppSpacing.sm,
                        AppSpacing.lg,
                        88,
                      ),
                      itemCount: filtered.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 10),
                      itemBuilder: (context, index) =>
                          _buildBomCard(context, filtered[index]),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBomCard(BuildContext context, BillOfMaterial bom) {
    final semantic = AppSemanticColors.of(context);
    final estimate = BomCostCalculator.estimate(
      bom,
      currency: bom.standardOverhead.currency,
    );
    final margin = estimate.estimatedUnitMargin;

    return Opacity(
      opacity: bom.isActive ? 1.0 : 0.72,
      child: AppCard(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        bom.name,
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 15,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${bom.outputProductName ?? bom.outputProductId} • ${bom.outputQuantity.toDisplayString()} ${bom.outputUnitSymbol ?? ''}',
                        style: TextStyle(
                          fontSize: 12,
                          color: semantic.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                if (_canManage)
                  Wrap(
                    spacing: 2,
                    children: [
                      IconButton(
                        key: Key('edit-bom-${bom.id}'),
                        icon: const Icon(AppIcons.edit, size: 20),
                        tooltip: context.tr('تعديل', 'Edit'),
                        onPressed: () => _openForm(bomId: bom.id),
                      ),
                      IconButton(
                        key: Key('version-bom-${bom.id}'),
                        icon: const Icon(AppIcons.history, size: 20),
                        tooltip: context.tr('إصدار جديد', 'New version'),
                        onPressed: () =>
                            _openForm(bomId: bom.id, createNewVersion: true),
                      ),
                      if (bom.isActive)
                        IconButton(
                          key: Key('archive-bom-${bom.id}'),
                          icon: const Icon(AppIcons.delete, size: 20),
                          tooltip: context.tr('أرشفة', 'Archive'),
                          onPressed: () => _archiveBom(bom),
                        ),
                    ],
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                StatusPill(label: 'v${bom.version}', tone: AppTone.info),
                StatusPill(
                  label: bom.isActive
                      ? context.tr('نشطة', 'Active')
                      : context.tr('مؤرشفة', 'Archived'),
                  tone: bom.isActive ? AppTone.success : AppTone.warning,
                ),
                StatusPill(
                  label: context.tr(
                    '${bom.items.length} مكونات',
                    '${bom.items.length} materials',
                  ),
                  tone: AppTone.neutral,
                ),
                StatusPill(
                  label: context.tr(
                    'تكلفة الوحدة: ${context.formatMoney(estimate.unitStandardCost)}',
                    'Unit cost: ${context.formatMoney(estimate.unitStandardCost)}',
                  ),
                  tone: AppTone.info,
                ),
                if (estimate.outputSellingPrice != null)
                  StatusPill(
                    label: context.tr(
                      'البيع: ${context.formatMoney(estimate.outputSellingPrice!)}',
                      'Sell: ${context.formatMoney(estimate.outputSellingPrice!)}',
                    ),
                    tone: AppTone.neutral,
                  ),
                if (margin != null)
                  StatusPill(
                    label: context.tr(
                      'الهامش: ${context.formatMoney(margin)}',
                      'Margin: ${context.formatMoney(margin)}',
                    ),
                    tone: margin.isNegative ? AppTone.danger : AppTone.success,
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
