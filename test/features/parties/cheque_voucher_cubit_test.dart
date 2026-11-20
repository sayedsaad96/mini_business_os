import 'package:flutter_test/flutter_test.dart';
import 'package:mini_business_os/core/money/money.dart';
import 'package:mini_business_os/features/parties/domain/models/customer.dart';
import 'package:mini_business_os/features/parties/domain/models/money_account.dart';
import 'package:mini_business_os/features/parties/domain/models/supplier.dart';
import 'package:mini_business_os/features/parties/domain/repositories/party_repository.dart';
import 'package:mini_business_os/features/parties/presentation/cubit/disbursement_voucher_cubit.dart';
import 'package:mini_business_os/features/parties/presentation/cubit/receipt_voucher_cubit.dart';

class _Repository implements PartyRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  final cash = MoneyAccount(id: 'cash', merchantId: 'm', name: 'Cash');
  final bank = MoneyAccount(
    id: 'bank',
    merchantId: 'm',
    name: 'Bank',
    type: MoneyAccountType.bank,
  );

  test('receipt cheque requires a bank account and cheque number', () async {
    final cubit = ReceiptVoucherCubit(_Repository());
    addTearDown(cubit.close);
    cubit.selectCustomer(Customer(id: 'c', merchantId: 'm', name: 'Customer'));
    cubit.selectAccount(cash);
    cubit.setAmount(const Money(100));
    cubit.setPaymentMethod('cheque');
    expect(cubit.state.selectedAccount, isNull);
    expect(await cubit.submitVoucher(merchantId: 'm', branchId: 'b'), isFalse);
    cubit.selectAccount(bank);
    expect(await cubit.submitVoucher(merchantId: 'm', branchId: 'b'), isFalse);
    expect(cubit.state.errorMessage, contains('رقم الشيك'));
  });

  test(
    'disbursement cheque requires a bank account and cheque number',
    () async {
      final cubit = DisbursementVoucherCubit(_Repository());
      addTearDown(cubit.close);
      cubit.selectSupplier(
        Supplier(id: 's', merchantId: 'm', name: 'Supplier'),
      );
      cubit.selectAccount(cash);
      cubit.setAmount(const Money(100));
      cubit.setPaymentMethod('cheque');
      expect(cubit.state.selectedAccount, isNull);
      expect(
        await cubit.submitVoucher(merchantId: 'm', branchId: 'b'),
        isFalse,
      );
      cubit.selectAccount(bank);
      expect(
        await cubit.submitVoucher(merchantId: 'm', branchId: 'b'),
        isFalse,
      );
      expect(cubit.state.errorMessage, contains('رقم الشيك'));
    },
  );
}
