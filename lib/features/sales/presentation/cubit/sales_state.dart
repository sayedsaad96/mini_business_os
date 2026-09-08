import 'package:equatable/equatable.dart';

import '../../domain/models/sale_invoice.dart';
import '../../domain/models/sale_item.dart';
import '../../domain/models/sale_payment.dart';

enum SalesStatus { initial, loading, loaded, error }

class SalesState extends Equatable {
  final SalesStatus status;
  final List<SaleInvoice> sales;
  final String searchQuery;
  final DateTime? fromDate;
  final DateTime? toDate;
  final String? selectedCustomerId;
  final SaleInvoice? selectedSale;
  final List<SaleItem> selectedSaleItems;
  final List<SalePayment> selectedSalePayments;
  final String? errorMessage;

  const SalesState({
    this.status = SalesStatus.initial,
    this.sales = const [],
    this.searchQuery = '',
    this.fromDate,
    this.toDate,
    this.selectedCustomerId,
    this.selectedSale,
    this.selectedSaleItems = const [],
    this.selectedSalePayments = const [],
    this.errorMessage,
  });

  SalesState copyWith({
    SalesStatus? status,
    List<SaleInvoice>? sales,
    String? searchQuery,
    DateTime? fromDate,
    DateTime? toDate,
    String? selectedCustomerId,
    bool clearCustomer = false,
    SaleInvoice? selectedSale,
    bool clearSelectedSale = false,
    List<SaleItem>? selectedSaleItems,
    List<SalePayment>? selectedSalePayments,
    String? errorMessage,
  }) {
    return SalesState(
      status: status ?? this.status,
      sales: sales ?? this.sales,
      searchQuery: searchQuery ?? this.searchQuery,
      fromDate: fromDate ?? this.fromDate,
      toDate: toDate ?? this.toDate,
      selectedCustomerId: clearCustomer ? null : (selectedCustomerId ?? this.selectedCustomerId),
      selectedSale: clearSelectedSale ? null : (selectedSale ?? this.selectedSale),
      selectedSaleItems: selectedSaleItems ?? this.selectedSaleItems,
      selectedSalePayments: selectedSalePayments ?? this.selectedSalePayments,
      errorMessage: errorMessage,
    );
  }

  @override
  List<Object?> get props => [
        status,
        sales,
        searchQuery,
        fromDate,
        toDate,
        selectedCustomerId,
        selectedSale,
        selectedSaleItems,
        selectedSalePayments,
        errorMessage,
      ];
}
