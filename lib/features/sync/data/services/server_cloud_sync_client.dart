import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../../../../core/posting/posting_context.dart';
import '../../domain/models/device_sync_status.dart';
import '../../domain/models/licence_refresh_result.dart';
import '../../domain/models/sync_delta.dart';
import '../../domain/models/sync_event.dart';
import '../../domain/models/sync_remote_update.dart';
import '../../domain/models/sync_result.dart';
import '../../domain/models/sync_scope.dart';
import '../../domain/services/cloud_sync_client.dart';

/// Injectable transport so contract tests can drive the server boundary
/// without sockets. The default transport issues one HTTP request per call.
typedef SyncTransport = Future<Map<String, dynamic>> Function(
  Uri uri, {
  String method,
  Map<String, String> headers,
  Map<String, dynamic>? body,
});

Future<Map<String, dynamic>> defaultSyncTransport(
  Uri uri, {
  String method = 'GET',
  Map<String, String> headers = const {},
  Map<String, dynamic>? body,
}) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
  try {
    final request = await client.openUrl(method, uri);
    request.headers.contentType = ContentType.json;
    headers.forEach(request.headers.set);
    if (body != null) request.write(jsonEncode(body));
    final response = await request.close();
    final text = await response.transform(utf8.decoder).join();
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final preview = text.length > 200 ? text.substring(0, 200) : text;
      throw HttpException(
        'sync service returned ${response.statusCode}: $preview',
        uri: uri,
      );
    }
    final decoded = jsonDecode(text);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('sync response is not an object');
    }
    return decoded;
  } finally {
    client.close();
  }
}

/// Talks to the server sync endpoints.
///
/// Every push must return exactly one acknowledgement per submitted event ID;
/// anything else is treated as an ambiguous failure so the repository retries
/// with the same identities. Pulled batches follow the server-issued cursor
/// until the delta is exhausted, and the final cursor is returned for the
/// caller to persist atomically with the applied batch.
class ServerCloudSyncClient
    implements
        CloudSyncClient,
        PostingBundleTransport,
        LicenceRefreshingClient,
        DeviceStatusClient,
        RecoveryTransport,
        PagedDeltaClient {
  ServerCloudSyncClient({
    required String baseUrl,
    SyncTransport? transport,
    this._authHeaders,
    this._maxDeltaPages = 50,
  }) : _base = Uri.parse(baseUrl),
       _transport = transport ?? defaultSyncTransport;

  final Uri _base;
  final SyncTransport _transport;
  final Map<String, String> Function()? _authHeaders;
  bool _serverSupportsBundles = false;
  bool _serverSupportsDeviceStatus = false;
  bool _serverSupportsRecovery = false;

  /// Safety bound so a misbehaving server cannot loop a pull forever.
  final int _maxDeltaPages;

  static const _maxEventsPerBatch = 50;

  Uri _endpoint(String path, [Map<String, String> query = const {}]) {
    final normalizedPath =
        '${_base.path.endsWith('/') ? _base.path.substring(0, _base.path.length - 1) : _base.path}$path';
    return _base.replace(path: normalizedPath, queryParameters: query);
  }

  Map<String, String> get _headers => {
    'X-Mbos-Client': 'pos-local',
    ...?_authHeaders?.call(),
  };

  @override
  bool get supportsPostingBundles =>
      _serverSupportsBundles && _hasBearer(_headers);

  bool _hasBearer(Map<String, String> headers) => headers.entries.any(
    (header) =>
        header.key.toLowerCase() == HttpHeaders.authorizationHeader &&
        header.value.startsWith('Bearer ') &&
        header.value.substring(7).trim().isNotEmpty,
  );

  @override
  Future<bool> checkConnection() async {
    _serverSupportsBundles = false;
    final headers = _headers;
    final response = await _transport(
      _endpoint('/sync/health'),
      headers: headers,
    );
    final connected = response['ok'] == true || response['status'] != null;
    final capabilities = response['capabilities'];
    final bearer = _hasBearer(headers);
    _serverSupportsBundles =
        connected &&
        bearer &&
        capabilities is List &&
        capabilities.contains('posting_bundles_v2');
    _serverSupportsDeviceStatus =
        connected &&
        bearer &&
        capabilities is List &&
        capabilities.contains('device_status_v1');
    _serverSupportsRecovery =
        connected &&
        bearer &&
        capabilities is List &&
        capabilities.contains('recovery_intake_v1');
    return connected;
  }

  @override
  Future<DeviceSyncStatus?> fetchDeviceStatus() async {
    if (!_serverSupportsDeviceStatus || !_hasBearer(_headers)) return null;
    final response = await _transport(
      _endpoint('/sync/device-status'),
      headers: _headers,
    );
    final deviceId = response['device_id'];
    if (deviceId is! String || deviceId.isEmpty) return null;
    return DeviceSyncStatus.fromJson(response);
  }

  @override
  Future<LicenceRefreshResult?> refreshLicence() async {
    final response = await _transport(
      _endpoint('/sync/licence'),
      headers: _headers,
    );
    final token = response['licence_token'];
    if (token is! String || token.isEmpty) return null;
    final rawServerTime = response['server_time'];
    return LicenceRefreshResult(
      licenceToken: token,
      deviceToken: response['device_token'] as String?,
      serverTime: rawServerTime is String ? DateTime.tryParse(rawServerTime)?.toUtc() : null,
    );
  }

  @override
  Future<SyncPushResult> pushEvents(List<SyncEvent> events) async {
    if (events.isEmpty) return const SyncPushResult();
    final successful = <String>[];
    final failed = <String, String>{};
    for (var start = 0; start < events.length; start += _maxEventsPerBatch) {
      final batch = events.sublist(
        start,
        (start + _maxEventsPerBatch).clamp(0, events.length),
      );
      final headers = _headers;
      if (batch.any((event) => event.entityType == postingBundleEntityType) &&
          (!_serverSupportsBundles || !_hasBearer(headers))) {
        throw StateError(
          'Authenticated posting bundle delivery is unavailable',
        );
      }
      final response = await _transport(
        _endpoint('/sync/push'),
        method: 'POST',
        headers: headers,
        body: {'events': batch.map((event) => event.toJson()).toList()},
      );
      _collectOutcomes(batch, response, successful, failed);
    }
    return SyncPushResult(
      successfulEventIds: successful,
      failedEventErrors: failed,
    );
  }

  @override
  Future<SyncPushResult> pushRecoveryEvents(List<SyncEvent> events) async {
    if (events.isEmpty) return const SyncPushResult();
    final successful = <String>[];
    final failed = <String, String>{};
    for (var start = 0; start < events.length; start += _maxEventsPerBatch) {
      final batch = events.sublist(
        start,
        (start + _maxEventsPerBatch).clamp(0, events.length),
      );
      final headers = _headers;
      if (!_serverSupportsRecovery || !_hasBearer(headers)) {
        throw StateError('Recovery intake is unavailable');
      }
      final response = await _transport(
        _endpoint('/sync/recovery'),
        method: 'POST',
        headers: headers,
        body: {'events': batch.map((event) => event.toJson()).toList()},
      );
      _collectOutcomes(batch, response, successful, failed);
    }
    return SyncPushResult(
      successfulEventIds: successful,
      failedEventErrors: failed,
    );
  }

  void _collectOutcomes(
    List<SyncEvent> batch,
    Map<String, dynamic> response,
    List<String> successful,
    Map<String, String> failed,
  ) {
    final results = response['results'];
    if (results is! List || results.length != batch.length) {
      // The server did not acknowledge every submitted event; the caller must
      // treat the whole batch as unconfirmed and retry with the same IDs.
      throw const FormatException(
        'sync acknowledgement is missing event outcomes',
      );
    }
    final submitted = {for (final event in batch) event.id: event};
    final acknowledgedIds = <String>{};
    for (final entry in results) {
      if (entry is! Map<String, dynamic>) {
        throw const FormatException('sync outcome is not an object');
      }
      final id = entry['id'] as String?;
      final event = submitted[id];
      if (id == null || event == null || acknowledgedIds.contains(id)) {
        throw const FormatException(
          'sync acknowledgement does not match events',
        );
      }
      acknowledgedIds.add(id);
      if (entry['ok'] == true) {
        if (event.entityType == postingBundleEntityType) {
          final hash = event.payload['payload_hash'];
          if (hash is! String ||
              hash.isEmpty ||
              entry['payload_hash'] != hash) {
            throw const FormatException(
              'sync acknowledgement fingerprint does not match the bundle',
            );
          }
        }
        successful.add(id);
      } else {
        final error = entry['error'];
        final code = entry['error_code'];
        final message = error is String && error.isNotEmpty
            ? error
            : 'لم يؤكد الخادم استلام هذه العملية.';
        failed[id] = code is String && code.isNotEmpty
            ? '$code: $message'
            : message;
      }
    }
    if (!acknowledgedIds.containsAll(submitted.keys)) {
      throw const FormatException(
        'sync acknowledgement is missing event outcomes',
      );
    }
  }

  @override
  Future<SyncDelta> pullDeltaPage({
    required String merchantId,
    String? branchId,
    String? after,
    SyncScope scope = SyncScope.control,
  }) async {
    final response = await _transport(
      _endpoint('/sync/delta', {
        'merchant_id': merchantId,
        'branch_id': ?branchId,
        'after': ?after,
        'scope': scope.wireValue,
      }),
      headers: _headers,
    );
    final echoedScope = response['scope'];
    if (echoedScope is String && echoedScope != scope.wireValue) {
      throw const FormatException(
        'sync delta scope does not match the request',
      );
    }
    final rawUpdates = response['updates'];
    if (rawUpdates is! List) {
      throw const FormatException('sync delta is missing updates');
    }
    final updates = rawUpdates
        .map(
          (raw) =>
              SyncRemoteUpdate.fromJson(Map<String, dynamic>.from(raw as Map)),
        )
        .toList();
    return SyncDelta(
      updates: updates,
      nextCursor: response['next_cursor'] as String?,
    );
  }

  @override
  Future<SyncDelta> pullDelta({
    required String merchantId,
    String? branchId,
    String? after,
    SyncScope scope = SyncScope.control,
  }) async {
    final updates = <SyncRemoteUpdate>[];
    var cursor = after;
    String? nextCursor;
    var pages = 0;
    do {
      final page = await pullDeltaPage(
        merchantId: merchantId,
        branchId: branchId,
        after: cursor,
        scope: scope,
      );
      updates.addAll(page.updates);
      nextCursor = page.nextCursor;
      // A server that keeps returning the same cursor would loop forever.
      if (nextCursor != null && nextCursor == cursor) break;
      cursor = nextCursor;
      pages++;
    } while (nextCursor != null && pages < _maxDeltaPages);
    return SyncDelta(updates: updates, nextCursor: nextCursor);
  }
}
