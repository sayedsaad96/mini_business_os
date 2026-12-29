import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/l10n/app_locale_state.dart';
import '../../domain/models/approval_action.dart';
import '../../domain/repositories/approval_repository.dart';
import 'approval_audit_state.dart';

class ApprovalAuditCubit extends Cubit<ApprovalAuditState> {
  final ApprovalRepository _approvalRepository;

  ApprovalAuditCubit(this._approvalRepository)
    : super(const ApprovalAuditState());

  Future<void> loadLogs({
    required String merchantId,
    String? branchId,
    ApprovalActionType? filter,
    DateTime? fromDate,
    DateTime? toDate,
  }) async {
    emit(
      state.copyWith(
        isLoading: true,
        errorMessage: null,
        selectedFilter: filter,
      ),
    );
    try {
      final list = await _approvalRepository.getApprovalLogs(
        merchantId: merchantId,
        branchId: branchId,
        actionType: filter,
        fromDate: fromDate,
        toDate: toDate,
      );
      emit(state.copyWith(logs: list, isLoading: false));
    } catch (e) {
      emit(
        state.copyWith(
          isLoading: false,
          errorMessage: l10n(
            'فشل تحميل سجل التدقيق: $e',
            'Failed to load audit log: $e',
          ),
        ),
      );
    }
  }

  void setFilter(ApprovalActionType? filter) {
    if (filter == null) {
      emit(state.copyWith(clearFilter: true));
    } else {
      emit(state.copyWith(selectedFilter: filter));
    }
  }
}
