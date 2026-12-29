import 'package:equatable/equatable.dart';
import '../../../../core/database/app_database.dart';
import '../../../../core/l10n/app_locale_state.dart';
import '../../domain/models/activation_registration.dart';
import '../../domain/models/business_preset.dart';

abstract class ActivationState extends Equatable {
  const ActivationState();

  @override
  List<Object?> get props => [];
}

class ActivationInitial extends ActivationState {
  final BusinessPreset selectedPreset;
  const ActivationInitial({
    this.selectedPreset = BusinessPreset.garmentSupplies,
    this.customDeviceName,
  });

  final String? customDeviceName;

  String get defaultDeviceName =>
      customDeviceName ?? l10n('جهاز الكاشير 1', 'Cashier Device 1');

  ActivationInitial copyWith({
    BusinessPreset? selectedPreset,
    String? defaultDeviceName,
  }) {
    return ActivationInitial(
      selectedPreset: selectedPreset ?? this.selectedPreset,
      customDeviceName: defaultDeviceName ?? customDeviceName,
    );
  }

  @override
  List<Object?> get props => [selectedPreset, customDeviceName];
}

class ActivationLoading extends ActivationState {
  final String? customMessage;

  const ActivationLoading({String? message}) : customMessage = message;

  String get message =>
      customMessage ??
      l10n(
        'جاري تفعيل الجهاز والربط بالفرع...',
        'Activating device and linking to branch...',
      );

  @override
  List<Object?> get props => [message];
}

class ActivationAuthorizedPendingPin extends ActivationState {
  final ActivationRegistration registration;
  final String deviceName;

  const ActivationAuthorizedPendingPin({
    required this.registration,
    required this.deviceName,
  });

  @override
  List<Object?> get props => [registration, deviceName];
}

class ActivationSuccess extends ActivationState {
  final Merchant merchant;
  final Branch branch;
  final Device device;

  const ActivationSuccess({
    required this.merchant,
    required this.branch,
    required this.device,
  });

  @override
  List<Object?> get props => [merchant, branch, device];
}

class ActivationFailure extends ActivationState {
  final String message;

  const ActivationFailure(this.message);

  @override
  List<Object?> get props => [message];
}
