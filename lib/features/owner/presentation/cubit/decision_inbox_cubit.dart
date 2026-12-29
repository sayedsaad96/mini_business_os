import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/l10n/app_locale_state.dart';
import '../../../auth/domain/models/pin_temporarily_blocked.dart';
import '../../../auth/presentation/pin_cooldown_message.dart';
import '../../domain/models/decision_item.dart';
import '../../domain/repositories/owner_remote_repository.dart';
import 'decision_inbox_state.dart';

class DecisionInboxCubit extends Cubit<DecisionInboxState> {
  final OwnerRemoteRepository repository;
  final String merchantId;
  final String? branchId;
  StreamSubscription<List<DecisionItem>>? _pendingSub;
  bool _closing = false;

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
    _pendingSub = _repository
        .watchPendingDecisions(_merchantId, branchId: _branchId)
        .listen((pending) {
          if (!_closing && !isClosed) {
            emit(
              state.copyWith(
                status: DecisionInboxStatus.loaded,
                pendingDecisions: pending,
              ),
            );
          }
        });
  }

  Future<void> loadDecisions() async {
    if (_closing || isClosed) return;
    emit(state.copyWith(status: DecisionInboxStatus.loading, clearError: true));
    try {
      final pending = await _repository.getPendingDecisions(
        _merchantId,
        branchId: _branchId,
      );
      final resolved = await _repository.getResolvedDecisions(
        _merchantId,
        branchId: _branchId,
      );

      if (!isClosed) {
        emit(
          state.copyWith(
            status: DecisionInboxStatus.loaded,
            pendingDecisions: pending,
            resolvedDecisions: resolved,
            clearError: true,
          ),
        );
      }
    } catch (_) {
      if (!isClosed) {
        emit(
          state.copyWith(
            status: DecisionInboxStatus.error,
            errorMessage: l10n(
              'تعذّر قراءة طلبات المراجعة.',
              'Unable to load review requests.',
            ),
          ),
        );
      }
    }
  }

  Future<bool> approve(String decisionId, {String? pin, String? note}) =>
      _resolve(
        decisionId,
        () => _repository.approveDecision(
          merchantId: _merchantId,
          decisionId: decisionId,
          pin: pin,
          note: note,
        ),
        l10n(
          'تم تسجيل الموافقة على هذا الجهاز',
          'Approval recorded on this device',
        ),
      );

  Future<bool> reject(String decisionId, {required String reason}) => _resolve(
    decisionId,
    () => _repository.rejectDecision(
      merchantId: _merchantId,
      decisionId: decisionId,
      reason: reason,
    ),
    l10n(
      'تم تسجيل الرفض وسببه على هذا الجهاز',
      'Rejection and reason recorded on this device',
    ),
  );

  Future<bool> _resolve(
    String decisionId,
    Future<void> Function() record,
    String success,
  ) async {
    if (_closing || isClosed || state.actionLoadingId != null) return false;
    emit(
      state.copyWith(
        actionLoadingId: decisionId,
        clearError: true,
        clearSuccess: true,
      ),
    );

    try {
      await record();
    } on PinTemporarilyBlocked catch (error) {
      return _actionError(pinCooldownMessage(error.retryAfter));
    } on StateError catch (error) {
      return _actionError(error.message);
    } catch (_) {
      return _actionError(
        l10n('تعذّر تسجيل القرار.', 'Unable to record decision.'),
      );
    }

    if (!_closing && !isClosed) {
      final pending = state.pendingDecisions.where(
        (item) => item.id != decisionId,
      );
      emit(
        state.copyWith(
          pendingDecisions: pending.toList(),
          clearActionLoading: true,
          successMessage: success,
        ),
      );
      await loadDecisions();
    }
    return true;
  }

  bool _actionError(String message) {
    if (!_closing && !isClosed) {
      emit(state.copyWith(clearActionLoading: true, errorMessage: message));
    }
    return false;
  }

  @override
  Future<void> close() async {
    _closing = true;
    final pending = _pendingSub;
    await Future.wait<void>([
      super.close(),
      if (pending != null) pending.cancel(),
    ]);
  }
}
