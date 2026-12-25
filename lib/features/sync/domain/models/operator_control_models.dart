import 'package:equatable/equatable.dart';

/// PRD §7 canonical telemetry event names (non-PII operational milestones only).
abstract final class TelemetryEventNames {
  static const merchantActivated = 'merchant_activated';
  static const saleCompleted = 'sale_completed';
  static const purchaseReceived = 'purchase_received';
  static const returnProcessed = 'return_processed';
  static const shiftClosed = 'shift_closed';
  static const backupExported = 'backup_exported';
  static const ownerDashboardViewed = 'owner_dashboard_viewed';
  static const adminMerchantSuspended = 'admin_merchant_suspended';
}

/// Scrubs personal data, tokens, and PINs before error reports or telemetry
/// leave the device.
abstract final class PiiSanitizer {
  static const _forbiddenKeys = {
    'customer_name',
    'customer_phone',
    'phone',
    'address',
    'pin',
    'pin_hash',
    'invoice_items',
    'device_token',
    'access_token',
    'refresh_token',
    'authorization',
    'secret',
    'password',
  };

  static final _emailPattern = RegExp(
    r'[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}',
  );
  static final _bearerPattern = RegExp(
    r'Bearer\s+[A-Za-z0-9._\-]+',
    caseSensitive: false,
  );
  static final _pinPattern = RegExp(
    r'\b(pin|passcode|رمز)\s*[:=]\s*\d{4,8}\b',
    caseSensitive: false,
  );
  static final _phonePattern = RegExp(r'\+?\d[\d\s\-]{8,14}\d');

  static String scrubText(String input) => input
      .replaceAll(_bearerPattern, 'Bearer [REDACTED]')
      .replaceAll(_emailPattern, '[EMAIL_REDACTED]')
      .replaceAllMapped(_pinPattern, (m) => '${m.group(1)}=[REDACTED]')
      .replaceAll(_phonePattern, '[PHONE_REDACTED]');

  static Map<String, Object?> scrubMetadata(Map<String, Object?> metadata) {
    final clean = <String, Object?>{};
    for (final entry in metadata.entries) {
      if (_forbiddenKeys.contains(entry.key.toLowerCase())) continue;
      final value = entry.value;
      if (value is String) {
        clean[entry.key] = scrubText(value);
      } else if (value is Map<String, Object?>) {
        clean[entry.key] = scrubMetadata(value);
      } else {
        clean[entry.key] = value;
      }
    }
    return clean;
  }
}

class OperatorMessage extends Equatable {
  const OperatorMessage({
    required this.id,
    required this.title,
    required this.body,
    this.severity = 'info',
    required this.expiresAt,
    required this.targetScope,
  });

  factory OperatorMessage.fromJson(Map<String, dynamic> json) =>
      OperatorMessage(
        id: json['id'] as String? ?? '',
        title: json['title'] as String? ?? '',
        body: json['body'] as String? ?? '',
        severity: json['severity'] as String? ?? 'info',
        expiresAt:
            DateTime.tryParse(json['expires_at'] as String? ?? '')?.toUtc() ??
            DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
        targetScope: json['target_scope'] as String? ?? 'all',
      );

  final String id;
  final String title;
  final String body;
  final String severity;
  final DateTime expiresAt;
  final String targetScope;

  bool isActiveAt(DateTime now) => expiresAt.isAfter(now.toUtc());

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'body': body,
    'severity': severity,
    'expires_at': expiresAt.toUtc().toIso8601String(),
    'target_scope': targetScope,
  };

  @override
  List<Object?> get props => [id, title, body, severity, expiresAt, targetScope];
}

class SanitizedErrorReport extends Equatable {
  const SanitizedErrorReport({
    required this.fingerprintHash,
    required this.appVersion,
    required this.platform,
    this.severity = 'medium',
    required this.message,
    this.stackTrace,
  });

  final String fingerprintHash;
  final String appVersion;
  final String platform;
  final String severity;
  final String message;
  final String? stackTrace;

  Map<String, dynamic> toSanitizedJson() => {
    'fingerprint_hash': fingerprintHash,
    'app_version': appVersion,
    'platform': platform,
    'severity': severity,
    'message_sanitized': PiiSanitizer.scrubText(message),
    if (stackTrace != null)
      'stack_sanitized': PiiSanitizer.scrubText(stackTrace!),
  };

  @override
  List<Object?> get props => [
    fingerprintHash,
    appVersion,
    platform,
    severity,
    message,
    stackTrace,
  ];
}

class FeatureFlagSet extends Equatable {
  const FeatureFlagSet(this.flags, {this.fetchedAt});

  final Map<String, bool> flags;
  final DateTime? fetchedAt;

  bool isEnabled(String key, {bool defaultValue = false}) =>
      flags[key] ?? defaultValue;

  Map<String, dynamic> toJson() => {
    'flags': flags,
    if (fetchedAt != null) 'fetched_at': fetchedAt!.toUtc().toIso8601String(),
  };

  factory FeatureFlagSet.fromJson(Map<String, dynamic> json) {
    final raw = json['flags'];
    final parsed = <String, bool>{};
    if (raw is Map) {
      for (final entry in raw.entries) {
        if (entry.value is bool) {
          parsed[entry.key.toString()] = entry.value as bool;
        }
      }
    }
    return FeatureFlagSet(
      parsed,
      fetchedAt: DateTime.tryParse(json['fetched_at'] as String? ?? '')?.toUtc(),
    );
  }

  @override
  List<Object?> get props => [flags, fetchedAt];
}

class TelemetryEvent extends Equatable {
  const TelemetryEvent({
    required this.eventId,
    required this.eventName,
    this.metadata = const {},
    this.occurredAt,
  });

  final String eventId;
  final String eventName;
  final Map<String, Object?> metadata;
  final DateTime? occurredAt;

  Map<String, dynamic> toSanitizedJson() => {
    'event_id': eventId,
    'event_name': eventName,
    'metadata': PiiSanitizer.scrubMetadata(metadata),
    'occurred_at': (occurredAt ?? DateTime.now().toUtc())
        .toUtc()
        .toIso8601String(),
  };

  @override
  List<Object?> get props => [eventId, eventName, metadata, occurredAt];
}
