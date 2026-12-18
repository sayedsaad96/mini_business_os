import 'package:equatable/equatable.dart';

import 'device_role.dart';

/// Server-issued identities returned by a successful activation redemption.
///
/// These identifiers are authoritative: the client persists merchant, branch,
/// device and writer records with exactly these IDs so local postings carry
/// the same identity the server will acknowledge during sync.
class ActivationRegistration extends Equatable {
  const ActivationRegistration({
    required this.merchantId,
    required this.branchId,
    required this.deviceId,
    required this.writerId,
    this.role = DeviceRole.writer,
    required this.merchantCode,
    required this.businessName,
    required this.branchCode,
    required this.branchName,
    required this.businessPresetCode,
    required this.entitlementExpiresAt,
    required this.entitlementSignature,
    this.writerEpoch,
    this.subscriptionStatus,
    this.offlineGraceUntil,
    this.licenceToken,
    this.deviceToken,
  });

  final String merchantId;
  final String branchId;
  final String deviceId;

  /// `owner` for the owner pairing device; `writer` for an operational till.
  final DeviceRole role;

  /// Server identity of the writer epoch authorized on this device. Null for
  /// owner devices, which are deliberately not part of the writer register.
  final String? writerId;

  final String merchantCode;
  final String businessName;
  final String branchCode;
  final String branchName;

  /// Catalog preset key resolved server-side from the activation code.
  final String businessPresetCode;

  /// Signed entitlement window. Writing is refused once it has lapsed and the
  /// server has not renewed it during sync.
  final DateTime entitlementExpiresAt;

  /// Server signature over the entitlement payload, verifiable with the
  /// public key bound to the merchant.
  final String entitlementSignature;

  /// Active writer epoch issued with this registration, when the server
  /// reports it. Always 0/absent for owner devices.
  final int? writerEpoch;

  /// Subscription status at redemption (`active`, `suspended`, ...).
  final String? subscriptionStatus;

  /// Offline grace deadline from the signed licence, when issued.
  final DateTime? offlineGraceUntil;

  /// Signed offline licence token verified by the device (see
  /// DeviceLicence). Production gateways always issue one; older servers
  /// may omit it.
  final String? licenceToken;

  /// Bearer token authenticating this device to the sync gateway.
  final String? deviceToken;

  static DateTime _parseDate(Object? value) {
    if (value is String) return DateTime.parse(value);
    throw const FormatException('entitlement expiry is missing');
  }

  static int? _optionalInt(Object? value) =>
      value is num ? value.toInt() : null;

  static DateTime? _optionalDate(Object? value) =>
      value is String ? DateTime.parse(value) : null;

  factory ActivationRegistration.fromJson(Map<String, dynamic> json) {
    final registration = json['registration'] as Map<String, dynamic>? ?? json;
    final entitlement =
        json['entitlement'] as Map<String, dynamic>? ?? const {};
    final role = DeviceRole.parse(
      registration['role'] ?? registration['device_role'],
    );
    final rawWriterId = registration['writer_id'];
    final String? writerId;
    if (role == DeviceRole.owner) {
      if (rawWriterId != null) {
        throw const FormatException(
          'owner registration must not carry writer_id',
        );
      }
      writerId = null;
    } else {
      if (rawWriterId is! String || rawWriterId.trim().isEmpty) {
        throw const FormatException('registration missing writer_id');
      }
      writerId = rawWriterId;
    }
    return ActivationRegistration(
      merchantId: registration['merchant_id'] as String,
      branchId: registration['branch_id'] as String,
      deviceId: registration['device_id'] as String,
      role: role,
      writerId: writerId,
      merchantCode: registration['merchant_code'] as String,
      businessName: registration['business_name'] as String,
      branchCode: registration['branch_code'] as String,
      branchName: registration['branch_name'] as String,
      businessPresetCode: registration['business_preset'] as String,
      entitlementExpiresAt: _parseDate(
        entitlement['expires_at'] ?? registration['entitlement_expires_at'],
      ),
      entitlementSignature:
          entitlement['signature'] ?? registration['entitlement_signature'],
      writerEpoch: _optionalInt(
        registration['writer_epoch'] ?? entitlement['writer_epoch'],
      ),
      subscriptionStatus:
          registration['subscription_status'] as String? ??
          entitlement['subscription_status'] as String?,
      offlineGraceUntil: _optionalDate(registration['offline_grace_until']),
      licenceToken:
          registration['licence_token'] as String? ??
          entitlement['licence_token'] as String? ??
          json['licence_token'] as String?,
      deviceToken:
          registration['device_token'] as String? ??
          json['device_token'] as String?,
    ).requireValid();
  }

  Map<String, dynamic> toJson() => {
    'registration': {
      'merchant_id': merchantId,
      'branch_id': branchId,
      'device_id': deviceId,
      'role': role.wireValue,
      'writer_id': writerId,
      'merchant_code': merchantCode,
      'business_name': businessName,
      'branch_code': branchCode,
      'branch_name': branchName,
      'business_preset': businessPresetCode,
      'entitlement_expires_at': entitlementExpiresAt.toIso8601String(),
      'entitlement_signature': entitlementSignature,
      if (writerEpoch != null) 'writer_epoch': writerEpoch,
      if (subscriptionStatus != null) 'subscription_status': subscriptionStatus,
      if (offlineGraceUntil != null)
        'offline_grace_until': offlineGraceUntil!.toIso8601String(),
      if (licenceToken != null) 'licence_token': licenceToken,
      if (deviceToken != null) 'device_token': deviceToken,
    },
  };

  /// Guards against accepting a malformed payload that would leave the device
  /// half-registered.
  ActivationRegistration requireValid() {
    final invalid = <String>[];
    void require(String name, String? value) {
      if (value == null || value.trim().isEmpty) invalid.add(name);
    }

    require('merchant_id', merchantId);
    require('branch_id', branchId);
    require('device_id', deviceId);
    if (role == DeviceRole.writer) {
      require('writer_id', writerId);
      if (writerEpoch == null || writerEpoch! <= 0) {
        invalid.add('writer_epoch');
      }
    } else {
      if (writerId != null) invalid.add('writer_id');
      if (writerEpoch != null && writerEpoch != 0) {
        invalid.add('writer_epoch');
      }
    }
    require('merchant_code', merchantCode);
    require('business_name', businessName);
    require('branch_code', branchCode);
    require('branch_name', branchName);
    require('business_preset', businessPresetCode);
    require('entitlement_signature', entitlementSignature);
    if (licenceToken != null && licenceToken!.split('.').length != 2) {
      invalid.add('licence_token');
    }
    if (invalid.isNotEmpty) {
      throw FormatException('registration missing ${invalid.join(', ')}');
    }
    return this;
  }

  @override
  List<Object?> get props => [
    merchantId,
    branchId,
    deviceId,
    role,
    writerId,
    merchantCode,
    businessName,
    branchCode,
    branchName,
    businessPresetCode,
    entitlementExpiresAt,
    entitlementSignature,
    writerEpoch,
    subscriptionStatus,
    offlineGraceUntil,
    licenceToken,
    deviceToken,
  ];
}
