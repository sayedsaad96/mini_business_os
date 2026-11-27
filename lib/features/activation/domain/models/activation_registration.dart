import 'package:equatable/equatable.dart';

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
    required this.merchantCode,
    required this.businessName,
    required this.branchCode,
    required this.branchName,
    required this.businessPresetCode,
    required this.entitlementExpiresAt,
    required this.entitlementSignature,
  });

  final String merchantId;
  final String branchId;
  final String deviceId;

  /// Server identity of the writer epoch authorized on this device.
  final String writerId;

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

  static DateTime _parseDate(Object? value) {
    if (value is String) return DateTime.parse(value);
    throw const FormatException('entitlement expiry is missing');
  }

  factory ActivationRegistration.fromJson(Map<String, dynamic> json) {
    final registration = json['registration'] as Map<String, dynamic>? ?? json;
    final entitlement =
        json['entitlement'] as Map<String, dynamic>? ?? const {};
    return ActivationRegistration(
      merchantId: registration['merchant_id'] as String,
      branchId: registration['branch_id'] as String,
      deviceId: registration['device_id'] as String,
      writerId: registration['writer_id'] as String,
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
    ).requireValid();
  }

  Map<String, dynamic> toJson() => {
    'registration': {
      'merchant_id': merchantId,
      'branch_id': branchId,
      'device_id': deviceId,
      'writer_id': writerId,
      'merchant_code': merchantCode,
      'business_name': businessName,
      'branch_code': branchCode,
      'branch_name': branchName,
      'business_preset': businessPresetCode,
      'entitlement_expires_at': entitlementExpiresAt.toIso8601String(),
      'entitlement_signature': entitlementSignature,
    },
  };

  /// Guards against accepting a malformed payload that would leave the device
  /// half-registered.
  ActivationRegistration requireValid() {
    final invalid = <String>[];
    void require(String name, String value) {
      if (value.trim().isEmpty) invalid.add(name);
    }

    require('merchant_id', merchantId);
    require('branch_id', branchId);
    require('device_id', deviceId);
    require('writer_id', writerId);
    require('merchant_code', merchantCode);
    require('business_name', businessName);
    require('branch_code', branchCode);
    require('branch_name', branchName);
    require('business_preset', businessPresetCode);
    require('entitlement_signature', entitlementSignature);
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
    writerId,
    merchantCode,
    businessName,
    branchCode,
    branchName,
    businessPresetCode,
    entitlementExpiresAt,
    entitlementSignature,
  ];
}
