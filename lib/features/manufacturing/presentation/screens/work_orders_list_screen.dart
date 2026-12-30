import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../app/app_strings.dart';
import '../../../../core/design/app_colors.dart';
import '../../../../core/design/app_icons.dart';
import '../../../../core/design/app_tone.dart';
import '../../../../core/design/design_tokens.dart';
import '../../../../core/di/injection.dart';
import '../../../../core/ui/app_card.dart';
import '../../../../core/ui/loading_view.dart';
import '../../../../core/ui/page_layout.dart';
import '../../../../core/ui/search_field.dart';
import '../../../../core/ui/state_views.dart';
import '../../../../core/ui/status_pill.dart';
import '../../../activation/domain/repositories/activation_repository.dart';
import '../../../auth/domain/models/app_capability.dart';
import '../../../auth/domain/services/staff_access_authorizer.dart';
import '../../domain/models/work_order.dart';
import '../../domain/repositories/work_order_repository.dart';
import 'mrp_planner_screen.dart';
import 'work_order_detail_screen.dart';
import 'work_order_form_screen.dart';

class WorkOrdersListScreen extends StatefulWidget {
  const WorkOrdersListScreen({super.key});

  @override
  State<WorkOrdersListScreen> createState() => _WorkOrdersListScreenState();
}

class _WorkOrdersListScreenState extends State<WorkOrdersListScreen> {
  final _searchController = TextEditingController();
  String? _branchId;
  List<WorkOrder> _orders = [];
  WorkOrderStatus? _statusFilter;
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
      _branchId = branch.id;
      final orders = await getIt<WorkOrderRepository>().getWorkOrders(
        merchantId: merchant.id,
        branchId: branch.id,
      );
      if (!mounted) return;
      setState(() {
        _orders = orders;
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

  Future<void> _openCreate() async {
    final router = GoRouter.maybeOf(context);
    String? createdId;
    if (router != null) {
      final result = await context.push('/manufacturing/orders/new');
      if (result is String) createdId = result;
    } else {
      createdId = await Navigator.of(context).push<String>(
        MaterialPageRoute(builder: (_) => const WorkOrderFormScreen()),
      );
    }
    if (!mounted) return;
    await _load();
    if (createdId != null && mounted) {
      await _openDetail(createdId);
    }
  }

  Future<void> _openDetail(String orderId) async {
    final router = GoRouter.maybeOf(context);
    if (router != null) {
      await context.push('/manufacturing/orders/$orderId');
    } else {
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => WorkOrderDetailScreen(orderId: orderId),
        ),
      );
    }
    if (mounted) await _load();
  }

  AppTone _toneFor(WorkOrderStatus status) => switch (status) {
    WorkOrderStatus.draft => AppTone.neutral,
    WorkOrderStatus.inProgress => AppTone.info,
    WorkOrderStatus.completed => AppTone.success,
    WorkOrderStatus.cancelled => AppTone.danger,
  };

  @override
  Widget build(BuildContext context) {
    final q = _searchController.text.trim().toLowerCase();
    final filtered = _orders.where((o) {
      if (_statusFilter != null && o.status != _statusFilter) return false;
      if (q.isEmpty) return true;
      return o.orderNumber.toLowerCase().contains(q) ||
          (o.outputProductName?.toLowerCase().contains(q) ?? false) ||
          (o.batchCode?.toLowerCase().contains(q) ?? false);
    }).toList();

    return Scaffold(
      appBar: AppBar(
        title: AppBarTitle(
          icon: AppIcons.products,
          title: context.tr('أوامر التشغيل والإنتاج', 'Work Orders'),
          tone: AppTone.info,
        ),
        actions: [
          TextButton.icon(
            key: const Key('wo-open-mrp-button'),
            onPressed: () async {
              final router = GoRouter.maybeOf(context);
              if (router != null) {
                await context.push('/manufacturing/mrp');
              } else {
                await Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const MrpPlannerScreen()),
                );
              }
              if (mounted) await _load();
            },
            icon: const Icon(AppIcons.reports, size: 18),
            label: Text(context.tr('تخطيط الخامات', 'MRP')),
          ),
          IconButton(
            icon: const Icon(AppIcons.refresh),
            tooltip: context.tr('تحديث', 'Refresh'),
            onPressed: _load,
          ),
        ],
      ),
      floatingActionButton: _canManage
          ? FloatingActionButton.extended(
              key: const Key('wo-add-fab'),
              onPressed: _openCreate,
              icon: const Icon(AppIcons.add),
              label: Text(context.tr('أمر تشغيل جديد', 'New Work Order')),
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
              child: Column(
                children: [
                  SearchField(
                    controller: _searchController,
                    hintText: context.tr(
                      'ابحث برقم الأمر أو المنتج أو التشغيلة...',
                      'Search order number, product, or batch...',
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                  const SizedBox(height: 8),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        FilterChip(
                          label: Text(context.tr('الكل', 'All')),
                          selected: _statusFilter == null,
                          onSelected: (_) =>
                              setState(() => _statusFilter = null),
                        ),
                        for (final status in WorkOrderStatus.values) ...[
                          const SizedBox(width: 8),
                          FilterChip(
                            key: Key('wo-filter-${status.dbValue}'),
                            label: Text(
                              status.localizedName(context.isEnglish),
                            ),
                            selected: _statusFilter == status,
                            onSelected: (selected) => setState(
                              () => _statusFilter = selected ? status : null,
                            ),
                          ),
                        ],
                      ],
                    ),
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
                      icon: AppIcons.products,
                      title: context.tr(
                        'لا توجد أوامر تشغيل مطابقة',
                        'No matching work orders',
                      ),
                      hint: context.tr(
                        'أنشئ أمر تشغيل من وصفة أو خامات مباشرة لتصنيع منتج تام',
                        'Create a work order from a recipe or custom materials',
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
                      itemBuilder: (context, index) {
                        final order = filtered[index];
                        final semantic = AppSemanticColors.of(context);
                        return AppCard(
                          key: Key('wo-card-${order.id}'),
                          onTap: () => _openDetail(order.id),
                          padding: const EdgeInsets.all(14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Expanded(
                                    child: Text(
                                      '${order.orderNumber} • ${order.outputProductName ?? order.outputProductId}',
                                      style: const TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 15,
                                      ),
                                    ),
                                  ),
                                  StatusPill(
                                    label: order.status.localizedName(
                                      context.isEnglish,
                                    ),
                                    tone: _toneFor(order.status),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              Wrap(
                                spacing: 6,
                                runSpacing: 6,
                                children: [
                                  StatusPill(
                                    label: context.tr(
                                      'المخطط: ${order.plannedQuantity.toDisplayString()} ${order.outputUnitSymbol ?? ''}',
                                      'Planned: ${order.plannedQuantity.toDisplayString()} ${order.outputUnitSymbol ?? ''}',
                                    ),
                                    tone: AppTone.neutral,
                                  ),
                                  if (order.producedQuantity.isPositive)
                                    StatusPill(
                                      label: context.tr(
                                        'المنتج: ${order.producedQuantity.toDisplayString()} ${order.outputUnitSymbol ?? ''}',
                                        'Produced: ${order.producedQuantity.toDisplayString()} ${order.outputUnitSymbol ?? ''}',
                                      ),
                                      tone: AppTone.success,
                                    ),
                                  if (order.scrapQuantity.isPositive)
                                    StatusPill(
                                      label: context.tr(
                                        'الهالك: ${order.scrapQuantity.toDisplayString()} ${order.outputUnitSymbol ?? ''}',
                                        'Scrap: ${order.scrapQuantity.toDisplayString()} ${order.outputUnitSymbol ?? ''}',
                                      ),
                                      tone: AppTone.warning,
                                    ),
                                  if (order.batchCode != null)
                                    StatusPill(
                                      label: context.tr(
                                        'تشغيلة: ${order.batchCode}',
                                        'Batch: ${order.batchCode}',
                                      ),
                                      tone: AppTone.info,
                                    ),
                                  if (order.totalCost.isPositive)
                                    StatusPill(
                                      label: context.tr(
                                        'الإجمالي: ${context.formatMoney(order.totalCost)}',
                                        'Total: ${context.formatMoney(order.totalCost)}',
                                      ),
                                      tone: AppTone.info,
                                    ),
                                  if (order.unitCost.isPositive)
                                    StatusPill(
                                      label: context.tr(
                                        'تكلفة الوحدة: ${context.formatMoney(order.unitCost)}',
                                        'Unit: ${context.formatMoney(order.unitCost)}',
                                      ),
                                      tone: AppTone.success,
                                    ),
                                ],
                              ),
                              if (order.isDraft && order.hasShortages)
                                Padding(
                                  padding: const EdgeInsets.only(top: 6),
                                  child: Text(
                                    context.tr(
                                      'تنبيه: يوجد عجز في بعض الخامات المطلوبة',
                                      'Warning: shortages detected for some materials',
                                    ),
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: semantic.warning,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
