import 'package:material_ui/material_ui.dart';

import '../../../../core/di/injection.dart';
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
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('تعذر تحديث الشيك: $e')));
      }
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('الشيكات'),
          actions: [
            IconButton(
              tooltip: 'تحديث',
              onPressed: _working ? null : () => setState(_reload),
              icon: const Icon(Icons.refresh),
            ),
          ],
        ),
        body: FutureBuilder<List<PaymentCheque>>(
          future: _cheques,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return const Center(child: CircularProgressIndicator());
            }
            if (snapshot.hasError) {
              return Center(
                child: Text('تعذر تحميل الشيكات: ${snapshot.error}'),
              );
            }
            final cheques = snapshot.data ?? [];
            if (cheques.isEmpty) {
              return const Center(child: Text('لا توجد شيكات لهذا الفرع'));
            }
            return ListView.builder(
              itemCount: cheques.length,
              itemBuilder: (context, index) {
                final cheque = cheques[index];
                final status = switch (cheque.status) {
                  PaymentChequeStatus.pending => 'معلق',
                  PaymentChequeStatus.cleared => 'تمت التصفية',
                  PaymentChequeStatus.reversed => 'معكوس',
                  PaymentChequeStatus.cancelled => 'ملغى',
                };
                return Card(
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
                                  icon: const Icon(Icons.check_circle_outline),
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
                                  icon: const Icon(Icons.cancel_outlined),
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
                                  icon: const Icon(Icons.undo),
                                ),
                            ],
                          ),
                  ),
                );
              },
            );
          },
        ),
      ),
    );
  }
}
