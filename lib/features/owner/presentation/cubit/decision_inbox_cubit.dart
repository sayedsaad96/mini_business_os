import 'dart:async';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../../auth/domain/models/pin_temporarily_blocked.dart';
import '../../../auth/presentation/pin_cooldown_message.dart';
import '../../domain/models/decision_item.dart';
import '../../domain/repositories/owner_remote_repository.dart';
import 'decision_inbox_state.dart';

class DecisionInboxCubit extends Cubit<DecisionInboxState> {
  final OwnerRemoteRepository repository;
  final String merchantId;
  final String? branchId;
  StreamSubscription? _pendingSub;

  OwnerRemoteRepository get _repository => repository;
  String get _merchantId => merchantId;
  String? get _branchId => branchId;

  DecisionInboxCubit({
    required this.repository,
    required this.merchantId,
    this.branchId,
  }) : super(const DecisionInboxState()) {
    _initStream();
  }

  void _initStream() {
    _pendingSub?.cancel();
    _pendingSub = _repository
        .watchPendingDecisions(_merchantId, branchId: _branchId)
        .listen((pending) {
      if (!isClosed) {
        emit(state.copyWith(
          status: DecisionInboxStatus.loaded,
          pendingDecisions: pending,
        ));
      }
    });
  }

  Future<void> loadDecisions() async {
    emit(state.copyWith(status: DecisionInboxStatus.loading, clearError: true));
    try {
      final pending = await _repository.getPendingDecisions(
        _merchantId,
        branchId: _branchId,
      );
      final resolved = await _repository.getResolvedDecisions(_merchantId);

      if (!isClosed) {
        emit(state.copyWith(
          status: DecisionInboxStatus.loaded,
          pendingDecisions: pending,
          resolvedDecisions: resolved,
          clearError: true,
        ));
      }
    } catch (e) {
      if (!isClosed) {
        emit(state.copyWith(
          status: DecisionInboxStatus.error,
          errorMessage: e.toString(),
        ));
      }
    }
  }

  Future<bool> approve(
    String decisionId, {
    String? pin,
    String? note,
    String approvedByUserId = 'owner',
  }) async {
    final item = state.pendingDecisions.firstWhere(
      (d) => d.id == decisionId,
      orElse: () => DecisionItem(
        id: decisionId,
        branchId: '',
        branchName: '',
        requesterId: '',
        requesterName: '',
        category: DecisionCategory.discountOverride,
        title: '',
        description: '',
        requestedValue: 0,
        thresholdLimit: 0,
        createdAt: DateTime.now(),
      ),
    );
    return approveDecision(
      decision: item,
      approvedByUserId: approvedByUserId,
      pin: pin,
      note: note,
    );
  }

  Future<bool> reject(
    String decisionId, {
    required String reason,
    String rejectedByUserId = 'owner',
  }) async {
    return rejectDecision(
      decisionId: decisionId,
      rejectedByUserId: rejectedByUserId,
      reason: reason,
    );
  }

  Future<bool> approveDecision({
    required DecisionItem decision,
    required String approvedByUserId,
    String? pin,
    String? note,
  }) async {
    if (decision.isSensitive) {
      if (pin == null || pin.isEmpty) {
        emit(state.copyWith(errorMessage: 'يتطلب هذا الإجراء إدخال رمز PIN المالك'));
        return false;
      }
      final bool isPinValid;
      try {
        isPinValid = await _repository.verifyOwnerPin(_merchantId, pin);
      } on PinTemporarilyBlocked catch (error) {
        if (!isClosed) {
          emit(state.copyWith(errorMessage: pinCooldownMessage(error.retryAfter)));
        }
        return false;
      } catch (_) {
        if (!isClosed) {
          emit(state.copyWith(errorMessage: 'تعذر التحقق من رمز المالك'));
        }
        return false;
      }
      if (isClosed) return false;
      if (!isPinValid) {
        emit(state.copyWith(errorMessage: 'رمز PIN غير صحيح، تعذر إتمام الموافقة'));
        return false;
      }
    }

    emit(state.copyWith(
      actionLoadingId: decision.id,
      clearError: true,
      clearSuccess: true,
    ));

    try {
      await _repository.approveDecision(
        merchantId: _merchantId,
        decisionId: decision.id,
        approvedByUserId: approvedByUserId,
        note: note,
      );

      final updatedPending = List<DecisionItem>.from(state.pendingDecisions)
        ..removeWhere((d) => d.id == decision.id);

      if (!isClosed) {
        emit(state.copyWith(
          pendingDecisions: updatedPending,
          clearActionLoading: true,
          successMessage: 'تمت الموافقة بنجاح وتم إرسال الإشعار للفرع',
        ));
      }
      return true;
    } catch (e) {
      if (!isClosed) {
        emit(state.copyWith(
          clearActionLoading: true,
          errorMessage: e.toString(),
        ));
      }
      return false;
    }
  }

  Future<bool> rejectDecision({
    required String decisionId,
    required String rejectedByUserId,
    required String reason,
  }) async {
    emit(state.copyWith(
      actionLoadingId: decisionId,
      clearError: true,
      clearSuccess: true,
    ));

    try {
      await _repository.rejectDecision(
        merchantId: _merchantId,
        decisionId: decisionId,
        rejectedByUserId: rejectedByUserId,
        reason: reason,
      );

      final updatedPending = List<DecisionItem>.from(state.pendingDecisions)
        ..removeWhere((d) => d.id == decisionId);

      if (!isClosed) {
        emit(state.copyWith(
          pendingDecisions: updatedPending,
          clearActionLoading: true,
          successMessage: 'تم رفض الطلب وتوثيق السبب',
        ));
      }
      return true;
    } catch (e) {
      if (!isClosed) {
        emit(state.copyWith(
          clearActionLoading: true,
          errorMessage: e.toString(),
        ));
      }
      return false;
    }
  }

  @override
  Future<void> close() async {
    await _pendingSub?.cancel();
    return super.close();
  }
}
