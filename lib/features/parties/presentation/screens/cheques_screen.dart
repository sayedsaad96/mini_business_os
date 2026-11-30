import 'package:material_ui/material_ui.dart';

import '../../../../core/design/app_icons.dart';
import '../../../../core/design/design_tokens.dart';
import '../../../../core/di/injection.dart';
import '../../../../core/motion/motion.dart';
import '../../../../core/ui/app_card.dart';
import '../../../../core/ui/app_snack_bar.dart';
import '../../../../core/ui/loading_view.dart';
import '../../../../core/ui/state_views.dart';
import '../../domain/models/payment_cheque.dart';
import '../../domain/repositories/party_repository.dart';

enum _ChequeAction { clear, cancel, reverse }

class ChequesScreen extends StatefulWidget {
  const ChequesScreen({
    super.key,
    required this.merchantId,
    required this.branchId,
  });

  final String merchantId;
  final String branchId;

  @override
  State<ChequesScreen> createState() => _ChequesScreenState();
}

class _ChequesScreenState extends State<ChequesScreen> {
  final _repository = getIt<PartyRepository>();
  late Future<List<PaymentCheque>> _cheques;
  bool _working = false;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  void _reload() {
    _cheques = _repository.getCheques(
      merchantId: widget.merchantId,
      branchId: widget.branchId,
    );
  }

  Future<void> _changeStatus(PaymentCheque cheque, _ChequeAction action) async {
    final actionName = switch (action) {
      _ChequeAction.clear => 'تصفية',
      _ChequeAction.cancel => 'إلغاء',
      _ChequeAction.reverse => 'عكس',
    };
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('تأكيد $actionName الشيك'),
        content: Text('هل تريد $actionName الشيك رقم ${cheque.chequeNumber}؟'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('تأكيد'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted || _working) return;
    setState(() => _working = true);
    try {
      final update = switch (action) {
        _ChequeAction.clear => _repository.clearCheque,
        _ChequeAction.cancel => _repository.cancelCheque,
        _ChequeAction.reverse => _repository.reverseCheque,
      };
      await update(
        merchantId: widget.merchantId,
        branchId: widget.branchId,
        chequeId: cheque.id,
      );
      if (mounted) setState(_reload);
    } catch (e) {
      if (mounted) {
        showAppSnackBar(context, 'تعذر تحديث الشيك: $e', type: AppSnackBarType.error);
      }
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('الشيكات'),
        actions: [
          IconButton(
            tooltip: 'تحديث',
            onPressed: _working ? null : () => setState(_reload),
            icon: const Icon(AppIcons.refresh),
          ),
        ],
      ),
      body: FutureBuilder<List<PaymentCheque>>(
        future: _cheques,
        builder: (context, snapshot) {
          Widget content;
          if (snapshot.connectionState != ConnectionState.done) {
            content = const KeyedSubtree(
              key: ValueKey('loading'),
              child: LoadingView(items: 6),
            );
          } else if (snapshot.hasError) {
            content = KeyedSubtree(
              key: const ValueKey('error'),
              child: ErrorStateView(message: 'تعذر تحميل الشيكات: ${snapshot.error}'),
            );
          } else if ((snapshot.data ?? const []).isEmpty) {
            content = const KeyedSubtree(
              key: ValueKey('empty'),
              child: EmptyStateView(
                icon: AppIcons.cheques,
                title: 'لا توجد شيكات لهذا الفرع',
                hint: 'شيكات العملاء والموردين المسجلة ستظهر هنا',
              ),
            );
          } else {
            final cheques = snapshot.data!;
            content = KeyedSubtree(
              key: const ValueKey('content'),
              child: ListView.builder(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.lg,
                  AppSpacing.sm,
                  AppSpacing.lg,
                  AppSpacing.lg,
                ),
                itemCount: cheques.length,
                itemBuilder: (context, index) {
                  final cheque = cheques[index];
                  final status = switch (cheque.status) {
                    PaymentChequeStatus.pending => 'معلق',
                    PaymentChequeStatus.cleared => 'تمت التصفية',
                    PaymentChequeStatus.reversed => 'معكوس',
                    PaymentChequeStatus.cancelled => 'ملغى',
                  };
                  return StaggeredEntrance(
                    index: index,
                    child: AppCard(
                      margin: const EdgeInsets.only(bottom: AppSpacing.sm),
                      child: ListTile(
                        title: Text(
                          'شيك ${cheque.chequeNumber} — ${cheque.partyName}',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text(
                          '${cheque.accountName} • ${cheque.amount.formatArabic()} • $status',
                        ),
                        trailing:
                            cheque.status == PaymentChequeStatus.reversed ||
                                cheque.status == PaymentChequeStatus.cancelled
                            ? null
                            : Wrap(
                                children: [
                                  if (cheque.status == PaymentChequeStatus.pending)
                                    IconButton(
                                      tooltip: 'تصفية',
                                      onPressed: _working
                                          ? null
                                          : () => _changeStatus(
                                              cheque,
                                              _ChequeAction.clear,
                                            ),
                                      icon: const Icon(AppIcons.success),
                                    ),
                                  if (cheque.status == PaymentChequeStatus.pending)
                                    IconButton(
                                      tooltip: 'إلغاء الشيك',
                                      onPressed: _working
                                          ? null
                                          : () => _changeStatus(
                                              cheque,
                                              _ChequeAction.cancel,
                                            ),
                                      icon: const Icon(AppIcons.close),
                                    ),
                                  if (cheque.status == PaymentChequeStatus.cleared)
                                    IconButton(
                                      tooltip: 'عكس',
                                      onPressed: _working
                                          ? null
                                          : () => _changeStatus(
                                              cheque,
                                              _ChequeAction.reverse,
                                            ),
                                      icon: const Icon(AppIcons.undo),
                                    ),
                                ],
                              ),
                      ),
                    ),
                  );
                },
              ),
            );
          }
          return AppSwitcher(child: content);
        },
      ),
    );
  }
}
