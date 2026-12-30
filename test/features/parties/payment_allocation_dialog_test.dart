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
import 'package:mini_business_os/features/parties/presentation/screens/dialogs/payment_schedule_dialog.dart';

class _Repository implements PartyRepository {
  _Repository({this.hasInstallment = true});

  final bool hasInstallment;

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
      installmentId: hasInstallment ? 'installment' : null,
      dueDate: DateTime(2026, 12, 1),
      outstanding: const Money(5000),
    ),
  ];
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  testWidgets(
    'installments remain editable with a compact on-screen keyboard',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 568);
      addTearDown(tester.view.reset);
      final cubit = PartiesCubit(_Repository(hasInstallment: false));
      addTearDown(cubit.close);
      await tester.pumpWidget(
        MaterialApp(
          home: BlocProvider.value(
            value: cubit,
            child: const PaymentScheduleDialog(
              merchantId: 'm',
              branchId: 'b',
              partyId: 'c',
              partyType: PartyType.customer,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final amounts = find.byType(TextField);
      expect(amounts, findsNWidgets(2));
      await tester.enterText(amounts.last, '25');
      tester.view.viewInsets = const FakeViewPadding(bottom: 220);
      await tester.pumpAndSettle();
      await tester.ensureVisible(amounts.last);
      await tester.pumpAndSettle();
      expect(amounts.last.hitTestable(), findsOneWidget);
      final remove = find.byTooltip('حذف القسط').first;
      await tester.ensureVisible(remove);
      await tester.pumpAndSettle();
      await tester.tap(remove);
      await tester.pumpAndSettle();
      expect(amounts, findsOneWidget);
      expect(find.text('25'), findsOneWidget);
    },
  );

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
