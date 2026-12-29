import 'package:material_ui/material_ui.dart';

import '../../../../app/app_strings.dart';
import '../../../../core/design/app_icons.dart';
import '../../../../core/design/app_tone.dart';
import '../../../../core/design/design_tokens.dart';
import '../../../../core/di/injection.dart';
import '../../../../core/motion/motion.dart';
import '../../../../core/ui/app_card.dart';
import '../../../../core/ui/app_snack_bar.dart';
import '../../../../core/ui/loading_view.dart';
import '../../../../core/ui/page_layout.dart';
import '../../../../core/ui/state_views.dart';
import '../../../../core/ui/status_pill.dart';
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
    final strings = context.l10n;
    final (dialogTitle, dialogBody) = switch (action) {
      _ChequeAction.clear => (
        strings.tr('تأكيد تصفية الشيك', 'Confirm Cheque Clearance'),
        strings.tr(
          'هل تريد تصفية الشيك رقم ${cheque.chequeNumber}؟',
          'Do you want to clear cheque #${cheque.chequeNumber}?',
        ),
      ),
      _ChequeAction.cancel => (
        strings.tr('تأكيد إلغاء الشيك', 'Confirm Cheque Cancellation'),
        strings.tr(
          'هل تريد إلغاء الشيك رقم ${cheque.chequeNumber}؟',
          'Do you want to cancel cheque #${cheque.chequeNumber}?',
        ),
      ),
      _ChequeAction.reverse => (
        strings.tr('تأكيد عكس الشيك', 'Confirm Cheque Reversal'),
        strings.tr(
          'هل تريد عكس الشيك رقم ${cheque.chequeNumber}؟',
          'Do you want to reverse cheque #${cheque.chequeNumber}?',
        ),
      ),
    };
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(dialogTitle),
        content: Text(dialogBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(strings.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(strings.confirm),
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
        showAppSnackBar(
          context,
          context.tr('تعذر تحديث الشيك: $e', 'Failed to update cheque: $e'),
          type: AppSnackBarType.error,
        );
      }
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.l10n;
    return Scaffold(
      appBar: AppBar(
        title: AppBarTitle(
          icon: AppIcons.cheques,
          title: strings.tr('الشيكات', 'Cheques'),
          tone: AppTone.info,
        ),
        actions: [
          IconButton(
            tooltip: strings.tr('تحديث', 'Refresh'),
            onPressed: _working ? null : () => setState(_reload),
            icon: const Icon(AppIcons.refresh),
          ),
        ],
      ),
      body: PageContainer(
        maxWidth: 960,
        child: FutureBuilder<List<PaymentCheque>>(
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
              child: ErrorStateView(
                message: strings.tr(
                  'تعذر تحميل الشيكات: ${snapshot.error}',
                  'Failed to load cheques: ${snapshot.error}',
                ),
              ),
            );
          } else if ((snapshot.data ?? const []).isEmpty) {
            content = KeyedSubtree(
              key: const ValueKey('empty'),
              child: EmptyStateView(
                icon: AppIcons.cheques,
                title: strings.tr(
                  'لا توجد شيكات لهذا الفرع',
                  'No cheques for this branch',
                ),
                hint: strings.tr(
                  'شيكات العملاء والموردين المسجلة ستظهر هنا',
                  'Registered customer and supplier cheques will appear here',
                ),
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
                  final (status, statusTone) = switch (cheque.status) {
                    PaymentChequeStatus.pending => (strings.tr('معلق', 'Pending'), AppTone.warning),
                    PaymentChequeStatus.cleared => (strings.tr('تمت التصفية', 'Cleared'), AppTone.success),
                    PaymentChequeStatus.reversed => (strings.tr('معكوس', 'Reversed'), AppTone.danger),
                    PaymentChequeStatus.cancelled => (strings.tr('ملغى', 'Cancelled'), AppTone.neutral),
                  };
                  return StaggeredEntrance(
                    index: index,
                    child: AppCard(
                      margin: const EdgeInsets.only(bottom: AppSpacing.sm),
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                      child: ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Row(
                          children: [
                            Expanded(
                              child: Text(
                                strings.tr(
                                  'شيك ${cheque.chequeNumber} — ${cheque.partyName}',
                                  'Cheque ${cheque.chequeNumber} — ${cheque.partyName}',
                                ),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontWeight: FontWeight.w700),
                              ),
                            ),
                            const SizedBox(width: 8),
                            StatusPill(label: status, tone: statusTone, showDot: true),
                          ],
                        ),
                        subtitle: Text(
                          '${cheque.accountName} • ${strings.formatMoney(cheque.amount)} • $status',
                          style: const TextStyle(
                            fontFeatures: AppTypography.tabularFigures,
                          ),
                        ),
                        trailing:
                            cheque.status == PaymentChequeStatus.reversed ||
                                cheque.status == PaymentChequeStatus.cancelled
                            ? null
                            : Wrap(
                                children: [
                                  if (cheque.status == PaymentChequeStatus.pending)
                                    IconButton(
                                      tooltip: strings.tr('تصفية', 'Clear'),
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
                                      tooltip: strings.tr('إلغاء الشيك', 'Cancel cheque'),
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
                                      tooltip: strings.tr('عكس', 'Reverse'),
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
      ),
    );
  }
}
