import 'package:flutter_bloc/flutter_bloc.dart';
import '../../data/repositories/activation_repository_impl.dart';
import '../../domain/models/activation_registration.dart';
import '../../domain/models/business_preset.dart';
import '../../domain/repositories/activation_repository.dart';
import 'activation_state.dart';

class ActivationCubit extends Cubit<ActivationState> {
  final ActivationRepository _repository;

  ActivationCubit(this._repository) : super(const ActivationInitial());

  /// Checks whether this device is already activated.
  Future<void> checkStatus() async {
    try {
      final isActivated = await _repository.isDeviceActivated();
      if (isActivated) {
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
      emit(const ActivationFailure('تعذر فحص حالة تفعيل الجهاز'));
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
      emit(const ActivationFailure('التحقق المسبق غير متاح لهذا البناء'));
      return;
    }
    emit(const ActivationLoading(message: 'جاري التحقق من الرمز لدى الخادم...'));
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
      emit(const ActivationFailure('تعذر التحقق من رمز التفعيل'));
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
      emit(const ActivationFailure('إتمام التفعيل المحلي غير متاح'));
      return;
    }
    emit(const ActivationLoading(message: 'جاري حفظ رمز PIN وإتمام التفعيل...'));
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
        emit(const ActivationFailure('فشل استرجاع بيانات النشاط بعد الحفظ'));
        return;
      }
      emit(
        ActivationSuccess(
          merchant: merchant,
          branch: branch,
          device: device,
        ),
      );
    } on ArgumentError {
      emit(const ActivationFailure('تحقق من رمز PIN للمالك'));
    } catch (_) {
      emit(const ActivationFailure('تعذر إتمام التفعيل المحلي'));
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
        emit(const ActivationFailure('فشل استرجاع بيانات النشاط بعد الحفظ'));
        return;
      }

      emit(ActivationSuccess(
        merchant: merchant,
        branch: branch,
        device: device,
      ));
    } on ArgumentError {
      emit(const ActivationFailure('تحقق من رمز العرض ورقم PIN للمالك'));
    } catch (_) {
      emit(const ActivationFailure('تعذر تفعيل الجهاز'));
    }
  }
}
