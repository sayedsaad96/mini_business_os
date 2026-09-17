import 'package:equatable/equatable.dart';

class SyncPushResult extends Equatable {
  final List<String> successfulEventIds;
  final Map<String, String> failedEventErrors;

  const SyncPushResult({
    this.successfulEventIds = const [],
    this.failedEventErrors = const {},
  });

  bool get isFullSuccess => failedEventErrors.isEmpty;

  @override
  List<Object?> get props => [successfulEventIds, failedEventErrors];
}

class SyncSessionResult extends Equatable {
  final int pushedCount;
  final int failedPushCount;
  final int pulledCount;
  final bool isConnected;
  final String? errorMessage;
  final DateTime timestamp;

  const SyncSessionResult({
    required this.pushedCount,
    required this.failedPushCount,
    required this.pulledCount,
    required this.isConnected,
    this.errorMessage,
    required this.timestamp,
  });

  bool get isSuccess => isConnected && failedPushCount == 0 && errorMessage == null;

  @override
  List<Object?> get props => [
        pushedCount,
        failedPushCount,
        pulledCount,
        isConnected,
        errorMessage,
        timestamp,
      ];
}
