import 'package:flutter/foundation.dart';

import '../../../../core/database/app_database.dart';
import '../models/business_preset.dart';

/// Contract for checking and activating merchant operational devices.
abstract class ActivationRepository {
  /// Notifies listeners (such as the app router) when activation or
  /// entitlement authorization state changes.
  Listenable get statusChanges;

  /// Triggers router/listeners to re-evaluate [isSessionAuthorized].
  void notifyStatusChanged();

  /// Checks whether this local device is bound to an active merchant and branch.
  Future<bool> isDeviceActivated();

  /// Checks whether this device is enrolled and holds a currently valid,
  /// non-revoked session entitlement suitable for production routing.
  Future<bool> isSessionAuthorized();

  /// Whether this device is paired strictly as a read-only owner companion
  /// device (`DeviceRole.owner`) rather than an operational branch writer.
  Future<bool> isOwnerOnlyDevice() async => false;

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
