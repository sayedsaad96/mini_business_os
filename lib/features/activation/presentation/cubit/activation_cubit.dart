import 'package:flutter_bloc/flutter_bloc.dart';
import '../../../../core/database/app_database.dart';
import '../../../../core/l10n/app_locale_state.dart';
import '../../../auth/domain/repositories/staff_repository.dart';
import '../../../auth/domain/services/staff_auth_service.dart';
import '../../../sync/domain/models/operator_control_models.dart';
import '../../../sync/domain/services/operator_control_service.dart';
import '../../data/repositories/activation_repository_impl.dart';
import '../../domain/models/activation_registration.dart';
import '../../domain/models/business_preset.dart';
import '../../domain/repositories/activation_repository.dart';
import 'activation_state.dart';

class ActivationCubit extends Cubit<ActivationState> {
  final ActivationRepository _repository;
  final StaffRepository? _staffRepository;
  final StaffAuthService? _staffAuthService;

  /// Receives the activation milestone; absent in tests that never sync.
  final OperatorControlService? _telemetry;

  ActivationCubit(
    this._repository, {
    this._staffRepository,
    this._staffAuthService,
    this._telemetry,
  }) : super(const ActivationInitial());

  Future<void> _signInOwnerAfterActivation(
    Merchant merchant,
    Branch branch,
    String ownerPin,
  ) async {
    final staffRepository = _staffRepository;
    final staffAuthService = _staffAuthService;
    if (staffRepository == null || staffAuthService == null) return;
    try {
      final staff = await staffRepository.getStaffMembers(
        merchantId: merchant.id,
        branchId: branch.id,
      );
      final owner = staff.where((u) => u.isOwner).firstOrNull;
      if (owner != null) {
        await staffAuthService.switchActiveUser(
          userId: owner.id,
          pin: ownerPin,
        );
      }
    } catch (_) {
      // Keep activation successful even if automatic sign-in cannot run.
    }
  }

  /// Checks whether this device is already activated.
  Future<void> checkStatus() async {
    try {
      if (await _repository.isSessionAuthorized()) {
        final merchant = await _repository.getActiveMerchant();
        final branch = await _repository.getActiveBranch();
        final device = await _repository.getActiveDevice();

        if (merchant != null && branch != null && device != null) {
          emit(ActivationSuccess(merchant: merchant, branch: branch, device: device));
          return;
        }
      }
      emit(const ActivationInitial());
    } catch (_) {
      emit(
        ActivationFailure(
          l10n(
            'تعذر فحص حالة تفعيل الجهاز',
            'Unable to check device activation status',
          ),
        ),
      );
    }
  }

  /// Updates the selected preset in initial state.
  void selectPreset(BusinessPreset preset) {
    if (state is ActivationInitial) {
      emit((state as ActivationInitial).copyWith(selectedPreset: preset));
    }
  }

  /// Step 1 of production/owner pairing: validates the activation or `OWN-`
  /// code with the server before asking for a local owner PIN.
  Future<void> authorizeCode({
    required String code,
    required String deviceName,
  }) async {
    final repo = _repository;
    if (repo is! TwoStepActivationRepository) {
      emit(
        ActivationFailure(
          l10n(
            'التحقق المسبق غير متاح لهذا البناء',
            'Pre-authorization is not available in this build',
          ),
        ),
      );
      return;
    }
    emit(
      ActivationLoading(
        message: l10n(
          'جاري التحقق من الرمز لدى الخادم...',
          'Verifying code with server...',
        ),
      ),
    );
    try {
      final registration = await (repo as TwoStepActivationRepository)
          .authorizeCode(activationCode: code, deviceName: deviceName);
      emit(
        ActivationAuthorizedPendingPin(
          registration: registration,
          deviceName: deviceName,
        ),
      );
    } on FormatException catch (e) {
      emit(ActivationFailure(e.message));
    } catch (_) {
      emit(
        ActivationFailure(
          l10n(
            'تعذر التحقق من رمز التفعيل',
            'Unable to verify activation code',
          ),
        ),
      );
    }
  }

  /// Step 2 of production/owner pairing: creates the local owner PIN after
  /// server authorization without transmitting the PIN.
  Future<void> completeLocalPinEnrollment({
    required ActivationRegistration registration,
    required String deviceName,
    required String ownerPin,
  }) async {
    final repo = _repository;
    if (repo is! TwoStepActivationRepository) {
      emit(
        ActivationFailure(
          l10n(
            'إتمام التفعيل المحلي غير متاح',
            'Local activation completion is unavailable',
          ),
        ),
      );
      return;
    }
    emit(
      ActivationLoading(
        message: l10n(
          'جاري حفظ رمز PIN وإتمام التفعيل...',
          'Saving PIN and completing activation...',
        ),
      ),
    );
    try {
      await (repo as TwoStepActivationRepository).completeLocalEnrollment(
        registration: registration,
        deviceName: deviceName,
        ownerPin: ownerPin,
      );
      final merchant = await _repository.getActiveMerchant();
      final branch = await _repository.getActiveBranch();
      final device = await _repository.getActiveDevice();
      if (merchant == null || branch == null || device == null) {
        emit(
          ActivationFailure(
            l10n(
              'فشل استرجاع بيانات النشاط بعد الحفظ',
              'Failed to load business data after saving',
            ),
          ),
        );
        return;
      }
      await _signInOwnerAfterActivation(merchant, branch, ownerPin);
      _repository.notifyStatusChanged();
      emit(
        ActivationSuccess(
          merchant: merchant,
          branch: branch,
          device: device,
        ),
      );
    } on ArgumentError {
      emit(
        ActivationFailure(
          l10n('تحقق من رمز PIN للمالك', 'Check the owner PIN'),
        ),
      );
    } catch (_) {
      emit(
        ActivationFailure(
          l10n(
            'تعذر إتمام التفعيل المحلي',
            'Unable to complete local activation',
          ),
        ),
      );
    }
  }

  /// Submits the activation token and executes registration.
  Future<void> activate({
    required String code,
    required String deviceName,
    BusinessPreset? preset,
    required String ownerPin,
  }) async {
    emit(const ActivationLoading());

    try {
      await _repository.activateDevice(
        activationCode: code,
        deviceName: deviceName,
        customPreset: preset,
        ownerPin: ownerPin,
      );

      final merchant = await _repository.getActiveMerchant();
      final branch = await _repository.getActiveBranch();
      final device = await _repository.getActiveDevice();

      if (merchant == null || branch == null || device == null) {
        emit(
          ActivationFailure(
            l10n(
              'فشل استرجاع بيانات النشاط بعد الحفظ',
              'Failed to load business data after saving',
            ),
          ),
        );
        return;
      }

      await _signInOwnerAfterActivation(merchant, branch, ownerPin);
      // The business preset is a category, never a name: safe to send.
      _telemetry?.track(TelemetryEventNames.merchantActivated, {
        'preset': merchant.businessPreset,
      });
      _repository.notifyStatusChanged();
      emit(ActivationSuccess(
        merchant: merchant,
        branch: branch,
        device: device,
      ));
    } on ArgumentError {
      emit(
        ActivationFailure(
          l10n(
            'تحقق من رمز العرض ورقم PIN للمالك',
            'Check the demo code and owner PIN',
          ),
        ),
      );
    } catch (_) {
      emit(
        ActivationFailure(
          l10n('تعذر تفعيل الجهاز', 'Unable to activate device'),
        ),
      );
    }
  }
}
