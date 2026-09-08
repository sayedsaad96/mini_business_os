import 'package:equatable/equatable.dart';

import '../../domain/models/purchase_invoice.dart';
import '../../domain/models/purchase_item.dart';
import '../../domain/models/purchase_payment.dart';

enum PurchasesStatus { initial, loading, loaded, error }

class PurchasesState extends Equatable {
  final PurchasesStatus status;
  final List<PurchaseInvoice> purchases;
  final PurchaseInvoice? selectedPurchase;
  final List<PurchaseItem> selectedPurchaseItems;
  final List<PurchasePayment> selectedPurchasePayments;
  final String searchQuery;
  final DateTime? fromDate;
  final DateTime? toDate;
  final String? selectedSupplierId;
  final String? errorMessage;

  const PurchasesState({
    this.status = PurchasesStatus.initial,
    this.purchases = const [],
    this.selectedPurchase,
    this.selectedPurchaseItems = const [],
    this.selectedPurchasePayments = const [],
    this.searchQuery = '',
    this.fromDate,
    this.toDate,
    this.selectedSupplierId,
    this.errorMessage,
  });

  PurchasesState copyWith({
    PurchasesStatus? status,
    List<PurchaseInvoice>? purchases,
    PurchaseInvoice? selectedPurchase,
    bool clearSelectedPurchase = false,
    List<PurchaseItem>? selectedPurchaseItems,
    List<PurchasePayment>? selectedPurchasePayments,
    String? searchQuery,
    DateTime? fromDate,
    DateTime? toDate,
    String? selectedSupplierId,
    bool clearSupplier = false,
    String? errorMessage,
  }) {
    return PurchasesState(
      status: status ?? this.status,
      purchases: purchases ?? this.purchases,
      selectedPurchase: clearSelectedPurchase ? null : (selectedPurchase ?? this.selectedPurchase),
      selectedPurchaseItems: selectedPurchaseItems ?? this.selectedPurchaseItems,
      selectedPurchasePayments: selectedPurchasePayments ?? this.selectedPurchasePayments,
      searchQuery: searchQuery ?? this.searchQuery,
      fromDate: fromDate ?? this.fromDate,
      toDate: toDate ?? this.toDate,
      selectedSupplierId: clearSupplier ? null : (selectedSupplierId ?? this.selectedSupplierId),
      errorMessage: errorMessage,
    );
  }

  @override
  List<Object?> get props => [
        status,
        purchases,
        selectedPurchase,
        selectedPurchaseItems,
        selectedPurchasePayments,
        searchQuery,
        fromDate,
        toDate,
        selectedSupplierId,
        errorMessage,
      ];
}
