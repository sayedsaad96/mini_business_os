import '../../../../core/money/money.dart';
import 'party_transaction.dart';

enum PaymentChequeStatus { pending, cleared, reversed, cancelled }

class PaymentCheque {
  final String id;
  final String merchantId;
  final String branchId;
  final PartyType partyType;
  final String partyId;
  final String partyName;
  final String accountId;
  final String accountName;
  final Money amount;
  final String chequeNumber;
  final String? notes;
  final PaymentChequeStatus status;
  final DateTime registeredAt;
  final DateTime? clearedAt;
  final DateTime? reversedAt;
  final DateTime? cancelledAt;

  const PaymentCheque({
    required this.id,
    required this.merchantId,
    required this.branchId,
    required this.partyType,
    required this.partyId,
    required this.partyName,
    required this.accountId,
    required this.accountName,
    required this.amount,
    required this.chequeNumber,
    this.notes,
    required this.status,
    required this.registeredAt,
    this.clearedAt,
    this.reversedAt,
    this.cancelledAt,
  });
}
