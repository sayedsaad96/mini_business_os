import '../../../../core/database/app_database.dart';
import '../models/business_preset.dart';

/// Contract for checking and activating merchant operational devices.
abstract class ActivationRepository {
  /// Checks whether this local device is bound to an active merchant and branch.
  Future<bool> isDeviceActivated();

  /// Gets the currently activated local device record.
  Future<Device?> getActiveDevice();

  /// Gets the currently activated merchant record.
  Future<Merchant?> getActiveMerchant();

  /// Gets the currently activated branch record.
  Future<Branch?> getActiveBranch();

  /// Redeems the activation token, binds the device, and persists merchant records atomically.
  Future<void> activateDevice({
    required String activationCode,
    required String deviceName,
    BusinessPreset? customPreset,
    required String ownerPin,
  });
}
