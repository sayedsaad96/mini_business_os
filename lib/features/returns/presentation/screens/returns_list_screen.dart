import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart' hide TextDirection;

import '../../../../app/app_theme.dart';
import '../../../../core/di/injection.dart';
import '../../../activation/domain/repositories/activation_repository.dart';
import '../../../auth/domain/models/user_role.dart';
import '../../../auth/domain/services/staff_auth_service.dart';
import '../../domain/models/return_enums.dart';
import '../../domain/models/return_record.dart';
import '../../domain/repositories/return_repository.dart';
import '../cubit/returns_list_cubit.dart';
import '../cubit/returns_list_state.dart';
import '../widgets/historical_return_credit_dialog.dart';

class ReturnsListScreen extends StatelessWidget {
  const ReturnsListScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocProvider<ReturnsListCubit>(
      create: (_) => getIt<ReturnsListCubit>(),
      child: const _ReturnsListScreenView(),
    );
  }
}

class _ReturnsListScreenView extends StatefulWidget {
  const _ReturnsListScreenView();

  @override
  State<_ReturnsListScreenView> createState() => _ReturnsListScreenViewState();
}

class _ReturnsListScreenViewState extends State<_ReturnsListScreenView> {
  String? _merchantId;
  ReturnType? _selectedFilter;

  @override
  void initState() {
    super.initState();
    _loadInitialData();
  }

  Future<void> _loadInitialData() async {
    final actRepo = getIt<ActivationRepository>();
    final merchant = await actRepo.getActiveMerchant();
    if (!mounted || merchant == null) return;

    setState(() => _merchantId = merchant.id);
    _fetchReturns();
  }

  void _fetchReturns([ReturnType? type]) {
    if (_merchantId == null) return;
    context.read<ReturnsListCubit>().loadReturns(
          merchantId: _merchantId!,
          returnType: type,
        );
  }

  void _onFilterChanged(ReturnType? type) {
    setState(() => _selectedFilter = type);
    _fetchReturns(type);
  }

  Future<void> _showReturnDetails(BuildContext context, ReturnRecord record) async {
    final returnRepo = getIt<ReturnRepository>();
    final details = await returnRepo.getReturnDetails(record.id);
    final items = details?.items ?? [];
    final auth = getIt.isRegistered<StaffAuthService>()
        ? getIt<StaffAuthService>()
        : null;
    final canReconcile =
        auth?.activeUser?.role == UserRole.owner &&
        auth?.activeSession?.merchantId == record.merchantId &&
        auth?.activeSession?.branchId == record.branchId &&
        record.returnType == ReturnType.saleReturn &&
        record.sourceInvoiceId != null;

    if (!context.mounted) return;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (ctx) {
        return Directionality(
          textDirection: TextDirection.rtl,
          child: Container(
            height: MediaQuery.of(ctx).size.height * 0.7,
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'تفاصيل المرتجع #${record.returnNumber}',
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                    ),
                    IconButton(icon: const Icon(Icons.close), onPressed: () => Navigator.pop(ctx)),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  'التاريخ: ${DateFormat('yyyy/MM/dd - hh:mm a').format(record.createdAt)}',
                  style: const TextStyle(fontSize: 12, color: AppTheme.slateSecondary),
                ),
                Text(
                  'الطرف: ${record.partyName ?? (record.returnType == ReturnType.saleReturn ? 'عميل نقدي' : 'مورد عام')}',
                  style: const TextStyle(fontSize: 12, color: AppTheme.slateSecondary),
                ),
                if (record.sourceInvoiceNumber != null)
                  Text(
                    'رقم الفاتورة الأصلية: ${record.sourceInvoiceNumber}',
                    style: const TextStyle(fontSize: 12, color: Color(0xFF2563EB), fontWeight: FontWeight.w600),
                  ),
                if (record.notes != null && record.notes!.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      'ملاحظات / سبب الإرجاع: ${record.notes}',
                      style: const TextStyle(fontSize: 12, color: Color(0xFF475569)),
                    ),
                  ),
                const Divider(height: 24),
                const Text('الأصناف المرتجعة:', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                const SizedBox(height: 8),
                Expanded(
                  child: items.isEmpty
                      ? const Center(child: Text('لا توجد تفاصيل أصناف'))
                      : ListView.separated(
                          itemCount: items.length,
                          separatorBuilder: (_, _) => const Divider(height: 12),
                          itemBuilder: (ctx, idx) {
                            final item = items[idx];
                            final isDamaged = item.condition == ReturnCondition.damaged;

                            return Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        item.productName,
                                        style: const TextStyle(
                                          fontWeight: FontWeight.bold,
                                          fontSize: 13,
                                        ),
                                      ),
                                      Text(
                                        '${item.quantity.toDisplayString()} ${item.unitName} × ${item.unitPrice.formatted}',
                                        style: const TextStyle(
                                          fontSize: 11,
                                          color: AppTheme.slateSecondary,
                                        ),
                                      ),
                                      Container(
                                        margin: const EdgeInsets.only(top: 2),
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 6,
                                          vertical: 2,
                                        ),
                                        decoration: BoxDecoration(
                                          color: isDamaged
                                              ? AppTheme.roseLight
                                              : AppTheme.emeraldLight,
                                          borderRadius: BorderRadius.circular(
                                            4,
                                          ),
                                        ),
                                        child: Text(
                                          isDamaged
                                              ? 'تالف / هالك'
                                              : 'صالح للبيع',
                                          style: TextStyle(
                                            fontSize: 10,
                                            fontWeight: FontWeight.bold,
                                            color: isDamaged
                                                ? AppTheme.roseDanger
                                                : AppTheme.emeraldAction,
                                          ),
                                        ),
                                      ),
                                      if (canReconcile &&
                                          !isDamaged &&
                                          item.sourceInvoiceItemId != null)
                                        TextButton(
                                          onPressed: () async {
                                            final done = await showDialog<bool>(
                                              context: ctx,
                                              builder: (_) =>
                                                  HistoricalReturnCreditDialog(
                                                    record: record,
                                                    item: item,
                                                  ),
                                            );
                                            if (done == true && ctx.mounted) {
                                              ScaffoldMessenger.of(ctx)
                                                  .showSnackBar(
                                                    const SnackBar(
                                                      content: Text(
                                                        'تم تسجيل تسوية تكلفة المرتجع',
                                                      ),
                                                    ),
                                                  );
                                            }
                                          },
                                          child: const Text(
                                            'معاينة تسوية التكلفة',
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  item.totalAmount.formatted,
                                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: AppTheme.emeraldAction),
                                ),
                              ],
                            );
                          },
                        ),
                ),
                const Divider(height: 20),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text('الإجمالي المسترد:', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                    Text(
                      record.totalAmount.formatted,
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18, color: AppTheme.emeraldAction),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('سجل المرتجعات والاستبدال', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
          actions: [
            IconButton(
              icon: const Icon(Icons.refresh),
              tooltip: 'تحديث',
              onPressed: () => _fetchReturns(_selectedFilter),
            ),
          ],
        ),
        floatingActionButton: FloatingActionButton.extended(
          icon: const Icon(Icons.add),
          label: const Text('مرتجع / استبدال جديد'),
          backgroundColor: AppTheme.emeraldAction,
          foregroundColor: Colors.white,
          onPressed: () {
            showModalBottomSheet(
              context: context,
              shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(16))),
              builder: (sheetCtx) {
                return Directionality(
                  textDirection: TextDirection.rtl,
                  child: SafeArea(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          ListTile(
                            leading: const CircleAvatar(
                              backgroundColor: Color(0xFFE0F2FE),
                              child: Icon(Icons.assignment_return_rounded, color: Color(0xFF0284C7)),
                            ),
                            title: const Text('تسجيل مرتجع مبيعات أو مشتريات', style: TextStyle(fontWeight: FontWeight.bold)),
                            subtitle: const Text('إرجاع كامل أو جزئي من فاتورة سابقة أو إرجاع مباشر'),
                            onTap: () {
                              Navigator.pop(sheetCtx);
                              context.push('/returns/new').then((_) => _fetchReturns(_selectedFilter));
                            },
                          ),
                          const Divider(),
                          ListTile(
                            leading: const CircleAvatar(
                              backgroundColor: Color(0xFFFEF3C7),
                              child: Icon(Icons.swap_horiz_rounded, color: Color(0xFFD97706)),
                            ),
                            title: const Text('تسجيل عملية استبدال أصناف', style: TextStyle(fontWeight: FontWeight.bold)),
                            subtitle: const Text('استبدال صنف بآخر مع احتساب وتسوية الفارق المالي'),
                            onTap: () {
                              Navigator.pop(sheetCtx);
                              context.push('/exchanges/new').then((_) => _fetchReturns(_selectedFilter));
                            },
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            );
          },
        ),
        body: Column(
          children: [
            _buildFilterBar(),
            Expanded(
              child: BlocBuilder<ReturnsListCubit, ReturnsListState>(
                builder: (context, state) {
                  if (state.isLoading) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  if (state.errorMessage != null) {
                    return Center(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const Icon(Icons.error_outline, size: 48, color: AppTheme.roseDanger),
                          const SizedBox(height: 12),
                          Text(state.errorMessage!),
                          const SizedBox(height: 12),
                          ElevatedButton(
                            onPressed: () => _fetchReturns(_selectedFilter),
                            child: const Text('إعادة المحاولة'),
                          ),
                        ],
                      ),
                    );
                  }
                  if (state.returns.isEmpty) {
                    return Center(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(Icons.keyboard_return_rounded, size: 64, color: Colors.grey.shade400),
                          const SizedBox(height: 12),
                          const Text(
                            'لا توجد عمليات إرجاع أو استبدال مسجلة',
                            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: AppTheme.slateSecondary),
                          ),
                          const SizedBox(height: 6),
                          const Text(
                            'يمكنك تسجيل مرتجع جديد أو بدء استبدال من خلال الزر بالأسفل',
                            style: TextStyle(fontSize: 13, color: AppTheme.slateSecondary),
                          ),
                        ],
                      ),
                    );
                  }

                  return ListView.separated(
                    padding: const EdgeInsets.all(16),
                    itemCount: state.returns.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 12),
                    itemBuilder: (context, index) {
                      final r = state.returns[index];
                      return _buildReturnCard(context, r);
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFilterBar() {
    return Container(
      color: Colors.white,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            FilterChip(
              label: const Text('الكل'),
              selected: _selectedFilter == null,
              onSelected: (_) => _onFilterChanged(null),
            ),
            const SizedBox(width: 8),
            FilterChip(
              label: const Text('مرتجعات مبيعات'),
              selected: _selectedFilter == ReturnType.saleReturn,
              onSelected: (_) => _onFilterChanged(ReturnType.saleReturn),
            ),
            const SizedBox(width: 8),
            FilterChip(
              label: const Text('مرتجعات مشتريات'),
              selected: _selectedFilter == ReturnType.purchaseReturn,
              onSelected: (_) => _onFilterChanged(ReturnType.purchaseReturn),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildReturnCard(BuildContext context, ReturnRecord record) {
    final isSale = record.returnType == ReturnType.saleReturn;
    final isExchange = record.refundMethod == RefundMethod.exchange;
    final dateStr = DateFormat('yyyy/MM/dd - hh:mm a').format(record.createdAt);

    Color badgeBg;
    Color badgeColor;
    String badgeText;

    if (isExchange) {
      badgeBg = const Color(0xFFFEF3C7);
      badgeColor = const Color(0xFFD97706);
      badgeText = 'استبدال';
    } else if (isSale) {
      badgeBg = AppTheme.emeraldLight;
      badgeColor = AppTheme.emeraldAction;
      badgeText = 'مرتجع مبيعات';
    } else {
      badgeBg = const Color(0xFFE0F2FE);
      badgeColor = const Color(0xFF0284C7);
      badgeText = 'مرتجع مشتريات';
    }

    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: Color(0xFFE2E8F0)),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => _showReturnDetails(context, record),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    children: [
                      Text(
                        '#${record.returnNumber}',
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: badgeBg,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          badgeText,
                          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 11, color: badgeColor),
                        ),
                      ),
                    ],
                  ),
                  Text(
                    record.totalAmount.formatted,
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: AppTheme.emeraldAction),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'الطرف: ${record.partyName ?? (isSale ? 'عميل نقدي' : 'مورد عام')}',
                    style: const TextStyle(fontSize: 13, color: AppTheme.slatePrimary),
                  ),
                  Text(
                    dateStr,
                    style: const TextStyle(fontSize: 11, color: AppTheme.slateSecondary),
                  ),
                ],
              ),
              if (record.sourceInvoiceNumber != null) ...[
                const SizedBox(height: 4),
                Text(
                  'فاتورة أصلية: ${record.sourceInvoiceNumber}',
                  style: const TextStyle(fontSize: 12, color: Color(0xFF2563EB)),
                ),
              ],
              if (record.notes != null && record.notes!.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(
                  'ملاحظات: ${record.notes}',
                  style: const TextStyle(fontSize: 12, color: AppTheme.slateSecondary),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
