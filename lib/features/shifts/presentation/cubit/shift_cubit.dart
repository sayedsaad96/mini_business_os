import '../../../auth/domain/models/posting_approval_required.dart';

import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/l10n/app_locale_state.dart';
import '../../../../core/money/money.dart';
import '../../domain/models/cash_shift.dart';
import '../../domain/repositories/shift_repository.dart';
import 'shift_state.dart';

class ShiftCubit extends Cubit<ShiftState> {
  final ShiftRepository _shiftRepo;
  String? _branchId;

  ShiftCubit(this._shiftRepo) : super(const ShiftState());

  Future<void> loadActiveShift({required String branchId}) async {
    _branchId = branchId;
    emit(
      state.copyWith(
        isLoading: true,
        errorMessage: null,
        clearJustClosedShift: true,
      ),
    );

    try {
      final active = await _shiftRepo.getActiveShift(branchId);
      final history = await _shiftRepo.getShiftsHistory(branchId: branchId);

      if (active != null) {
        final summary = await _shiftRepo.calculateShiftSummary(active.id);
        emit(
          state.copyWith(
            isLoading: false,
            activeShift: active,
            summary: summary,
            history: history,
          ),
        );
      } else {
        emit(
          state.copyWith(
            isLoading: false,
            clearActiveShift: true,
            clearSummary: true,
            history: history,
          ),
        );
      }
    } catch (e) {
      emit(
        state.copyWith(
          isLoading: false,
          errorMessage: l10n(
            'تعذر تحميل بيانات الوردية: $e',
            'Failed to load shift data: $e',
          ),
        ),
      );
    }
  }

  Future<bool> openShift({
    required String merchantId,
    required String branchId,
    String? userId,
    String? deviceId,
    required Money openingCash,
  }) async {
    emit(state.copyWith(isSubmitting: true, errorMessage: null));

    try {
      final opened = await _shiftRepo.openShift(
        merchantId: merchantId,
        branchId: branchId,
        userId: userId,
        deviceId: deviceId,
        openingCash: openingCash,
      );

      final summary = await _shiftRepo.calculateShiftSummary(opened.id);
      final history = await _shiftRepo.getShiftsHistory(branchId: branchId);

      emit(
        state.copyWith(
          isSubmitting: false,
          activeShift: opened,
          summary: summary,
          history: history,
        ),
      );
      return true;
    } catch (e) {
      emit(
        state.copyWith(
          isSubmitting: false,
          errorMessage: l10n(
            'فشل بدء الوردية: $e',
            'Failed to open shift: $e',
          ),
        ),
      );
      return false;
    }
  }

  Future<void> refreshSummary() async {
    if (state.activeShift == null) return;

    try {
      final summary = await _shiftRepo.calculateShiftSummary(
        state.activeShift!.id,
      );
      emit(state.copyWith(summary: summary));
    } catch (e) {
      emit(
        state.copyWith(
          errorMessage: l10n(
            'تعذر تحديث إجماليات الوردية: $e',
            'Failed to refresh shift totals: $e',
          ),
        ),
      );
    }
  }

  Future<CashShift?> closeShift({
    required Money actualCash,
    String? closingNotes,
    Future<String?> Function(PostingApprovalRequired)? requestApproval,
  }) async {
    if (state.activeShift == null) return null;

    emit(state.copyWith(isSubmitting: true, errorMessage: null));

    try {
      Future<CashShift> post({String? approvalId, String? sessionId}) =>
          _shiftRepo.closeShift(
            shiftId: state.activeShift!.id,
            actualCash: actualCash,
            closingNotes: closingNotes,
            approvalId: approvalId,
            sessionId: sessionId,
          );
      CashShift closed;
      try {
        closed = await post();
      } on PostingApprovalRequired catch (review) {
        final id = await requestApproval?.call(review);
        if (id == null) {
          final active = await _shiftRepo.getActiveShift(
            state.activeShift!.branchId,
          );
          emit(state.copyWith(isSubmitting: false, activeShift: active));
          return null;
        }
        closed = await post(
          approvalId: id,
          sessionId: review.context.sessionId,
        );
      }

      final branchId = _branchId ?? closed.branchId;
      final history = await _shiftRepo.getShiftsHistory(branchId: branchId);

      emit(
        state.copyWith(
          isSubmitting: false,
          clearActiveShift: true,
          clearSummary: true,
          justClosedShift: closed,
          history: history,
        ),
      );
      return closed;
    } catch (e) {
      emit(
        state.copyWith(
          isSubmitting: false,
          errorMessage: l10n(
            'فشل إقفال الوردية: $e',
            'Failed to close shift: $e',
          ),
        ),
      );
      return null;
    }
  }
}
