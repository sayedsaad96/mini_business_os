import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:uuid/uuid.dart';

import '../../../../core/database/app_database.dart';
import '../../../../core/posting/posting_context.dart';
import '../../domain/models/operator_control_models.dart';
import '../../domain/services/cloud_sync_client.dart';
import '../../domain/services/operator_control_client.dart';
import '../../domain/services/operator_control_service.dart';
import 'operator_control_cache.dart';

class OperatorControlServiceImpl implements OperatorControlService {
  OperatorControlServiceImpl(
    AppDatabase db, {
    this._client,
    OperatorControlCache? cache,
    Uuid? uuid,
    DateTime Function()? now,
    this.appVersion = '1.0.0',
    this.platform = 'unknown',
  }) : _cache = cache ?? OperatorControlCache(db),
       _uuid = uuid ?? const Uuid(),
       _now = now ?? DateTime.now;

  final CloudSyncClient? _client;
  final OperatorControlCache _cache;
  final Uuid _uuid;
  final DateTime Function() _now;

  /// Version and platform stamped on error reports.
  final String appVersion;
  final String platform;

  static const _maxQueuedReports = 20;
  static const _maxQueuedEvents = 100;

  /// Attempts a queued item gets before it is dropped as undeliverable.
  static const _maxAttempts = 3;

  /// Distinct failures reported inside this window beyond the first few are
  /// dropped: one broken screen must not flood the operator.
  static const _reportWindow = Duration(minutes: 10);
  static const _maxReportsPerWindow = 5;

  static final _uuidPattern = RegExp(
    r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
  );

  final _changes = StreamController<void>.broadcast();
  FeatureFlagSet _flags = const FeatureFlagSet({});
  Set<String> _dismissed = {};
  String? _branchId;
  Future<void>? _loading;
  Future<void> _queueWork = Future<void>.value();
  final _attempts = <String, int>{};
  final _reportTimes = <DateTime>[];

  OperatorControlClient? get _control => _client is OperatorControlClient
      ? _client as OperatorControlClient
      : null;

  @override
  Stream<void> get changes => _changes.stream;

  /// Completes once every queued change and send has finished.
  @visibleForTesting
  Future<void> get idle => _queueWork;

  @override
  Future<void> refresh({
    required String merchantId,
    required String branchId,
  }) async {
    await _loadLocal();
    final scopeChanged = branchId != _branchId;
    if (scopeChanged) {
      _branchId = branchId;
      _flags = await _cache.loadFeatureFlags(branchId);
      _dismissed = await _cache.dismissedMessageIds(branchId);
    }
    await _cache.saveScope(branchId);
    final control = _control;
    // Offline or unprovisioned: the last values stay in effect.
    if (control == null) {
      if (scopeChanged) _changes.add(null);
      return;
    }

    var changed = scopeChanged;
    if (control.supportsFeatureFlags) {
      try {
        _flags = await control.fetchFeatureFlags();
        await _cache.saveFeatureFlags(branchId, _flags);
        changed = true;
      } catch (_) {
        // A failed read keeps the last approved flags.
      }
    }
    if (control.supportsOperatorMessages) {
      try {
        final messages = await control.fetchOperatorMessages();
        await _cache.saveMessages(branchId, messages);
        // Dismissals of messages the operator withdrew are forgotten.
        final kept = _dismissed.intersection(messages.map((m) => m.id).toSet());
        if (kept.length != _dismissed.length) {
          _dismissed = kept;
          await _cache.saveDismissedMessageIds(branchId, kept);
        }
        changed = true;
      } catch (_) {
        // A failed read keeps the last received messages.
      }
    }
    if (changed) _changes.add(null);
    await _quiet(_drain);
  }

  @override
  Future<List<OperatorMessage>> activeMessages() async {
    await _loadLocal();
    final branchId = _branchId;
    if (branchId == null || branchId.isEmpty) return const [];
    return [
      for (final message in await _cache.loadActiveMessages(
        branchId,
        now: _now(),
      ))
        if (!_dismissed.contains(message.id)) message,
    ];
  }

  @override
  Future<void> dismissMessage(String id) async {
    await _loadLocal();
    final branchId = _branchId;
    if (branchId == null || branchId.isEmpty) return;
    _dismissed = {..._dismissed, id};
    await _cache.saveDismissedMessageIds(branchId, _dismissed);
    _changes.add(null);
  }

  @override
  Future<bool> isEnabled(String key, {bool defaultValue = false}) async {
    await _loadLocal();
    return _flags.isEnabled(key, defaultValue: defaultValue);
  }

  @override
  Future<void> reportError(
    Object error,
    StackTrace stackTrace, {
    String severity = 'medium',
  }) async {
    // A failing reporter must not become the next uncaught error.
    await _quiet(() async {
      // Scrubbed before it is stored: the queue only ever holds safe text.
      final message = PiiSanitizer.scrubText(error.toString());
      final stack = PiiSanitizer.scrubText(stackTrace.toString());
      final fingerprint = sha256
          .convert(utf8.encode('${error.runtimeType}:$message'))
          .toString();
      await _exclusive(() async {
        final now = _now();
        _reportTimes.removeWhere((t) => now.difference(t) > _reportWindow);
        if (_reportTimes.length >= _maxReportsPerWindow) return;
        final reports = await _cache.loadErrorReports();
        if (reports.any((r) => r.fingerprintHash == fingerprint)) return;
        _reportTimes.add(now);
        reports.add(
          SanitizedErrorReport(
            fingerprintHash: fingerprint,
            appVersion: appVersion,
            platform: platform,
            severity: severity,
            message: message,
            stackTrace: stack,
          ),
        );
        await _cache.saveErrorReports(_tail(reports, _maxQueuedReports));
      });
      await _drain();
    });
  }

  @override
  void track(String eventName, [Map<String, Object?> metadata = const {}]) {
    // Only the canonical milestones are ever queued.
    if (!TelemetryEventNames.isCanonical(eventName)) return;
    unawaited(
      _quiet(
        () => _exclusive(() async {
          if (!await isEnabled(FeatureFlagKeys.telemetry, defaultValue: true)) {
            return;
          }
          final events = await _cache.loadTelemetryEvents();
          events.add(
            TelemetryEvent(
              eventId: _uuid.v4(),
              eventName: eventName,
              metadata: PiiSanitizer.scrubMetadata(metadata),
              occurredAt: _now().toUtc(),
            ),
          );
          await _cache.saveTelemetryEvents(_tail(events, _maxQueuedEvents));
        }),
      ),
    );
    // Chained after the enqueue by the queue lock.
    unawaited(_quiet(_drain));
  }

  /// Milestone for a posted action, or `null` when the action is not one of
  /// the canonical events.
  static String? telemetryNameForPosting(String action) => switch (action) {
    saleCheckoutAction => TelemetryEventNames.saleCompleted,
    purchaseReceiveAction => TelemetryEventNames.purchaseReceived,
    saleReturnAction ||
    purchaseReturnAction => TelemetryEventNames.returnProcessed,
    shiftCloseAction => TelemetryEventNames.shiftClosed,
    _ => null,
  };

  @override
  void trackPosting(String action) {
    final name = telemetryNameForPosting(action);
    if (name != null) track(name);
  }

  /// Sends what the queues hold. Items the server rejects are dropped;
  /// items that fail to reach it are kept for the next session until they
  /// have used up their attempts.
  Future<void> _drain() => _exclusive(() async {
    await _loadLocal();
    final control = _control;
    if (control == null) return;

    if (control.supportsErrorReporting &&
        _flags.isEnabled(FeatureFlagKeys.errorReporting, defaultValue: true)) {
      final reports = await _cache.loadErrorReports();
      final remaining = <SanitizedErrorReport>[];
      for (var i = 0; i < reports.length; i++) {
        final report = reports[i];
        if (await _send(
          control,
          'error:${report.fingerprintHash}',
          () => control.submitSanitizedError(report),
        )) {
          // The server is away: this item and the rest wait for the next
          // session, in order.
          remaining.addAll(reports.skip(i));
          break;
        }
      }
      if (remaining.length != reports.length) {
        await _cache.saveErrorReports(remaining);
      }
    }

    if (control.supportsTelemetry &&
        _flags.isEnabled(FeatureFlagKeys.telemetry, defaultValue: true)) {
      final events = await _cache.loadTelemetryEvents();
      final remaining = <TelemetryEvent>[];
      for (var i = 0; i < events.length; i++) {
        final event = events[i];
        // Anything that is not an allowed event never leaves the device.
        if (!TelemetryEventNames.isCanonical(event.eventName) ||
            !_uuidPattern.hasMatch(event.eventId)) {
          continue;
        }
        if (await _send(
          control,
          'event:${event.eventId}',
          () => control.submitTelemetryEvent(event),
        )) {
          remaining.addAll(events.skip(i));
          break;
        }
      }
      if (remaining.length != events.length) {
        await _cache.saveTelemetryEvents(remaining);
      }
    }
  });

  /// Returns true when the item must stay in the queue.
  Future<bool> _send(
    OperatorControlClient control,
    String key,
    Future<bool> Function() submit,
  ) async {
    try {
      // Delivered, or refused: a refusal cannot become an acceptance by
      // retrying, so either answer takes the item out of the queue.
      await submit();
      return false;
    } catch (_) {
      final attempts = (_attempts[key] ?? 0) + 1;
      _attempts[key] = attempts;
      if (attempts >= _maxAttempts) {
        _attempts.remove(key);
        return false;
      }
      return true;
    }
  }

  Future<void> _loadLocal() =>
      _loading ??= _readLocal().catchError((Object error, StackTrace stack) {
        _loading = null;
        Error.throwWithStackTrace(error, stack);
      });

  Future<void> _readLocal() async {
    final branchId = await _cache.loadScope();
    if (branchId == null || branchId.isEmpty) return;
    _branchId = branchId;
    _flags = await _cache.loadFeatureFlags(branchId);
    _dismissed = await _cache.dismissedMessageIds(branchId);
  }

  /// Runs [action] after every earlier queue change has finished.
  Future<void> _exclusive(Future<void> Function() action) {
    final run = _queueWork.then((_) => action());
    // The chain itself must survive a failing step.
    _queueWork = run.then((_) {}, onError: (Object _) {});
    return run;
  }

  /// Nothing in this service may throw into its caller's error handling.
  Future<void> _quiet(Future<void> Function() action) async {
    try {
      await action();
    } catch (_) {}
  }
}

List<T> _tail<T>(List<T> items, int max) =>
    items.length <= max ? items : items.sublist(items.length - max);
