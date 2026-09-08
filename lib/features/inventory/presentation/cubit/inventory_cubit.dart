import 'package:flutter_bloc/flutter_bloc.dart';
import '../../../../core/quantity/quantity.dart';
import '../../domain/repositories/inventory_repository.dart';
import 'inventory_state.dart';

class InventoryCubit extends Cubit<InventoryState> {
  final InventoryRepository _inventoryRepo;

  InventoryCubit(this._inventoryRepo) : super(InventoryInitial());

  Future<void> loadInventory(String branchId, {String? categoryId, String? query}) async {
    emit(InventoryLoading());
    try {
      final stockLevels = await _inventoryRepo.getStockLevels(
        branchId,
        categoryId: categoryId,
        query: query,
      );
      final movements = await _inventoryRepo.getMovements(branchId);
      final totalValuation = await _inventoryRepo.getTotalInventoryValuation(branchId);

      emit(InventoryLoaded(
        stockLevels: stockLevels,
        movements: movements,
        totalValuation: totalValuation,
        selectedCategoryId: categoryId,
        searchQuery: query ?? '',
      ));
    } catch (e) {
      emit(InventoryError(e.toString()));
    }
  }

  Future<void> adjustStock({
    required String branchId,
    required String productId,
    required Quantity actualQuantity,
    required String reason,
    required String userId,
  }) async {
    try {
      await _inventoryRepo.adjustStock(
        branchId: branchId,
        productId: productId,
        actualQuantity: actualQuantity,
        reason: reason,
        userId: userId,
      );

      final currentState = state;
      final catId = currentState is InventoryLoaded ? currentState.selectedCategoryId : null;
      final q = currentState is InventoryLoaded ? currentState.searchQuery : null;
      await loadInventory(branchId, categoryId: catId, query: q);
    } catch (e) {
      emit(InventoryError(e.toString()));
    }
  }

  Future<void> recordDamage({
    required String branchId,
    required String productId,
    required Quantity damagedQuantity,
    required String reason,
    required String userId,
  }) async {
    try {
      await _inventoryRepo.recordDamage(
        branchId: branchId,
        productId: productId,
        damagedQuantity: damagedQuantity,
        reason: reason,
        userId: userId,
      );

      final currentState = state;
      final catId = currentState is InventoryLoaded ? currentState.selectedCategoryId : null;
      final q = currentState is InventoryLoaded ? currentState.searchQuery : null;
      await loadInventory(branchId, categoryId: catId, query: q);
    } catch (e) {
      emit(InventoryError(e.toString()));
    }
  }
}
