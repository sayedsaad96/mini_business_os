import 'package:equatable/equatable.dart';
import '../../../../core/money/money.dart';
import '../../domain/models/stock_level.dart';
import '../../domain/models/stock_movement.dart';

abstract class InventoryState extends Equatable {
  const InventoryState();

  @override
  List<Object?> get props => [];
}

class InventoryInitial extends InventoryState {}

class InventoryLoading extends InventoryState {}

class InventoryLoaded extends InventoryState {
  final List<StockLevel> stockLevels;
  final List<StockMovement> movements;
  final Money totalValuation;
  final String? selectedCategoryId;
  final String searchQuery;

  const InventoryLoaded({
    required this.stockLevels,
    required this.movements,
    required this.totalValuation,
    this.selectedCategoryId,
    this.searchQuery = '',
  });

  InventoryLoaded copyWith({
    List<StockLevel>? stockLevels,
    List<StockMovement>? movements,
    Money? totalValuation,
    String? selectedCategoryId,
    bool clearCategory = false,
    String? searchQuery,
  }) {
    return InventoryLoaded(
      stockLevels: stockLevels ?? this.stockLevels,
      movements: movements ?? this.movements,
      totalValuation: totalValuation ?? this.totalValuation,
      selectedCategoryId: clearCategory ? null : (selectedCategoryId ?? this.selectedCategoryId),
      searchQuery: searchQuery ?? this.searchQuery,
    );
  }

  @override
  List<Object?> get props => [stockLevels, movements, totalValuation, selectedCategoryId, searchQuery];
}

class InventoryError extends InventoryState {
  final String message;

  const InventoryError(this.message);

  @override
  List<Object?> get props => [message];
}
