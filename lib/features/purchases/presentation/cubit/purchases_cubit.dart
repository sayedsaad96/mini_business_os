import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/l10n/app_locale_state.dart';
import '../../domain/repositories/purchase_repository.dart';
import 'purchases_state.dart';

class PurchasesCubit extends Cubit<PurchasesState> {
  final PurchaseRepository _purchaseRepo;

  PurchasesCubit(this._purchaseRepo) : super(const PurchasesState());

  Future<void> loadPurchases({
    String? merchantId,
    String? branchId,
    DateTime? fromDate,
    DateTime? toDate,
    String? supplierId,
    String? query,
  }) async {
    emit(state.copyWith(status: PurchasesStatus.loading));
    try {
      final purchases = await _purchaseRepo.getPurchases(
        merchantId: merchantId,
        branchId: branchId,
        fromDate: fromDate ?? state.fromDate,
        toDate: toDate ?? state.toDate,
        supplierId: supplierId ?? state.selectedSupplierId,
        searchQuery: query ?? state.searchQuery,
      );

      emit(state.copyWith(
        status: PurchasesStatus.loaded,
        purchases: purchases,
        searchQuery: query ?? state.searchQuery,
        fromDate: fromDate ?? state.fromDate,
        toDate: toDate ?? state.toDate,
        selectedSupplierId: supplierId ?? state.selectedSupplierId,
      ));
    } catch (e) {
      emit(state.copyWith(
        status: PurchasesStatus.error,
        errorMessage: l10n(
          'فشل تحميل سجل المشتريات: $e',
          'Failed to load purchases log: $e',
        ),
      ));
    }
  }

  Future<void> search(String query, {String? merchantId, String? branchId}) async {
    await loadPurchases(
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
    await loadPurchases(
      merchantId: merchantId,
      branchId: branchId,
      fromDate: fromDate,
      toDate: toDate,
    );
  }

  Future<void> setSupplierFilter(String? supplierId, {String? merchantId, String? branchId}) async {
    await loadPurchases(
      merchantId: merchantId,
      branchId: branchId,
      supplierId: supplierId,
    );
  }

  Future<void> loadPurchaseDetails(String purchaseId) async {
    emit(state.copyWith(status: PurchasesStatus.loading));
    try {
      final purchase = await _purchaseRepo.getPurchaseById(purchaseId);
      final items = await _purchaseRepo.getPurchaseItems(purchaseId);
      final payments = await _purchaseRepo.getPurchasePayments(purchaseId);

      emit(state.copyWith(
        status: PurchasesStatus.loaded,
        selectedPurchase: purchase,
        selectedPurchaseItems: items,
        selectedPurchasePayments: payments,
      ));
    } catch (e) {
      emit(state.copyWith(
        status: PurchasesStatus.error,
        errorMessage: l10n(
          'فشل تحميل تفاصيل فاتورة الشراء: $e',
          'Failed to load purchase invoice details: $e',
        ),
      ));
    }
  }

  void clearSelectedPurchase() {
    emit(state.copyWith(
      clearSelectedPurchase: true,
      selectedPurchaseItems: [],
      selectedPurchasePayments: [],
    ));
  }
}
