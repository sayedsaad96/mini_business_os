import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/l10n/app_locale_state.dart';
import '../../domain/repositories/sale_repository.dart';
import 'sales_state.dart';

class SalesCubit extends Cubit<SalesState> {
  final SaleRepository _saleRepo;

  SalesCubit(this._saleRepo) : super(const SalesState());

  Future<void> loadSales({
    String? merchantId,
    String? branchId,
    DateTime? fromDate,
    DateTime? toDate,
    String? customerId,
    String? query,
  }) async {
    emit(state.copyWith(status: SalesStatus.loading));
    try {
      final sales = await _saleRepo.getSales(
        merchantId: merchantId,
        branchId: branchId,
        fromDate: fromDate ?? state.fromDate,
        toDate: toDate ?? state.toDate,
        customerId: customerId ?? state.selectedCustomerId,
        searchQuery: query ?? state.searchQuery,
      );

      emit(state.copyWith(
        status: SalesStatus.loaded,
        sales: sales,
        searchQuery: query ?? state.searchQuery,
        fromDate: fromDate ?? state.fromDate,
        toDate: toDate ?? state.toDate,
        selectedCustomerId: customerId ?? state.selectedCustomerId,
      ));
    } catch (e) {
      emit(state.copyWith(
        status: SalesStatus.error,
        errorMessage: l10n(
          'فشل تحميل سجل المبيعات: $e',
          'Failed to load sales log: $e',
        ),
      ));
    }
  }

  Future<void> search(String query, {String? merchantId, String? branchId}) async {
    await loadSales(
      merchantId: merchantId,
      branchId: branchId,
      query: query,
    );
  }

  Future<void> setDateFilter({
    DateTime? fromDate,
    DateTime? toDate,
    String? merchantId,
    String? branchId,
  }) async {
    await loadSales(
      merchantId: merchantId,
      branchId: branchId,
      fromDate: fromDate,
      toDate: toDate,
    );
  }

  Future<void> loadSaleDetails(String saleId) async {
    emit(state.copyWith(status: SalesStatus.loading));
    try {
      final sale = await _saleRepo.getSaleById(saleId);
      final items = await _saleRepo.getSaleItems(saleId);
      final payments = await _saleRepo.getSalePayments(saleId);

      emit(state.copyWith(
        status: SalesStatus.loaded,
        selectedSale: sale,
        selectedSaleItems: items,
        selectedSalePayments: payments,
      ));
    } catch (e) {
      emit(state.copyWith(
        status: SalesStatus.error,
        errorMessage: l10n(
          'فشل تحميل تفاصيل الفاتورة: $e',
          'Failed to load invoice details: $e',
        ),
      ));
    }
  }

  void clearSelectedSale() {
    emit(state.copyWith(clearSelectedSale: true, selectedSaleItems: [], selectedSalePayments: []));
  }
}
