import 'package:flutter_bloc/flutter_bloc.dart';
import '../../../../core/l10n/app_locale_state.dart';
import '../../domain/models/return_enums.dart';
import '../../domain/repositories/return_repository.dart';
import 'returns_list_state.dart';

class ReturnsListCubit extends Cubit<ReturnsListState> {
  final ReturnRepository _returnRepository;

  ReturnsListCubit(this._returnRepository) : super(const ReturnsListState());

  Future<void> loadReturns({
    required String merchantId,
    String? branchId,
    ReturnType? returnType,
    DateTime? fromDate,
    DateTime? toDate,
  }) async {
    emit(state.copyWith(
      isLoading: true,
      errorMessage: null,
      selectedType: returnType,
      fromDate: fromDate,
      toDate: toDate,
    ));

    try {
      final list = await _returnRepository.getReturns(
        merchantId: merchantId,
        branchId: branchId,
        returnType: returnType,
        fromDate: fromDate,
        toDate: toDate,
      );

      emit(state.copyWith(
        isLoading: false,
        returns: list,
      ));
    } catch (e) {
      emit(
        state.copyWith(
          isLoading: false,
          errorMessage: l10n(
            'فشل تحميل سجل المرتجعات: $e',
            'Failed to load returns history: $e',
          ),
        ),
      );
    }
  }
}
