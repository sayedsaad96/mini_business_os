import 'package:equatable/equatable.dart';
import '../../../../core/money/money.dart';

class DebtorPartyItem extends Equatable {
  final String partyId;
  final String name;
  final String? phone;
  final Money balance;
  final DateTime? lastTransactionDate;
  final int daysSinceLastTransaction;

  const DebtorPartyItem({
    required this.partyId,
    required this.name,
    this.phone,
    required this.balance,
    this.lastTransactionDate,
    required this.daysSinceLastTransaction,
  });

  @override
  List<Object?> get props => [
        partyId,
        name,
        phone,
        balance,
        lastTransactionDate,
        daysSinceLastTransaction,
      ];
}

class DebtsAgingReport extends Equatable {
  final Money totalCustomerReceivables;
  final Money totalSupplierPayables;

  // Receivables Aging
  final Money receivables0To30;
  final Money receivables31To60;
  final Money receivables60Plus;

  final List<DebtorPartyItem> topDebtorCustomers;
  final List<DebtorPartyItem> topCreditorSuppliers;

  const DebtsAgingReport({
    required this.totalCustomerReceivables,
    required this.totalSupplierPayables,
    required this.receivables0To30,
    required this.receivables31To60,
    required this.receivables60Plus,
    required this.topDebtorCustomers,
    required this.topCreditorSuppliers,
  });

  factory DebtsAgingReport.empty() {
    return DebtsAgingReport(
      totalCustomerReceivables: Money.zero(),
      totalSupplierPayables: Money.zero(),
      receivables0To30: Money.zero(),
      receivables31To60: Money.zero(),
      receivables60Plus: Money.zero(),
      topDebtorCustomers: const [],
      topCreditorSuppliers: const [],
    );
  }

  @override
  List<Object?> get props => [
        totalCustomerReceivables,
        totalSupplierPayables,
        receivables0To30,
        receivables31To60,
        receivables60Plus,
        topDebtorCustomers,
        topCreditorSuppliers,
      ];
}
