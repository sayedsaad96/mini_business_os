import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mini_business_os/core/money/currency.dart';
import 'package:mini_business_os/core/money/money.dart';
import 'package:mini_business_os/features/parties/domain/models/customer.dart';
import 'package:mini_business_os/features/parties/domain/models/money_account.dart';
import 'package:mini_business_os/features/parties/domain/models/payment_allocation.dart';
import 'package:mini_business_os/features/parties/domain/models/party_transaction.dart';
import 'package:mini_business_os/features/parties/domain/repositories/party_repository.dart';
import 'package:mini_business_os/features/parties/presentation/cubit/parties_cubit.dart';
import 'package:mini_business_os/features/parties/presentation/screens/dialogs/payment_collection_dialog.dart';

class _Repository implements PartyRepository {
  @override
  Future<Currency> getPaymentCurrency(String merchantId) async => Currency.egp;
  @override
  Future<List<PaymentTarget>> getPaymentTargets({
    required String merchantId,
    required String branchId,
    required PartyType partyType,
    required String partyId,
  }) async => [
    PaymentTarget(
      invoiceId: 'i',
      invoiceNumber: 'INV-1',
      installmentId: 'installment',
      dueDate: DateTime(2026, 12, 1),
      outstanding: const Money(5000),
    ),
  ];
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  testWidgets('payment defaults to automatic allocation', (tester) async {
    final cubit = PartiesCubit(_Repository());
    addTearDown(cubit.close);
    await tester.pumpWidget(
      MaterialApp(
        home: BlocProvider.value(
          value: cubit,
          child: PaymentCollectionDialog(
            customer: Customer(id: 'c', merchantId: 'm', name: 'عميل'),
            moneyAccounts: [
              MoneyAccount(id: 'a', merchantId: 'm', name: 'خزينة'),
            ],
            merchantId: 'm',
            branchId: 'b',
          ),
        ),
      ),
    );
    expect(find.text('توزيع تلقائي على الأقدم'), findsOneWidget);
    await tester.tap(find.byType(SwitchListTile));
    await tester.pumpAndSettle();
    expect(find.text('توزيع يدوي'), findsOneWidget);
    expect(find.textContaining('فاتورة INV-1'), findsOneWidget);
    expect(find.text('المستحق: 50.00 ج.م'), findsOneWidget);
  });
}
