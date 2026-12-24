import 'package:equatable/equatable.dart';

/// Fresh credentials returned by the gateway licence endpoint during sync.
class LicenceRefreshResult extends Equatable {
  const LicenceRefreshResult({
    required this.licenceToken,
    this.deviceToken,
    this.serverTime,
  });

  final String licenceToken;
  final String? deviceToken;
  final DateTime? serverTime;

  @override
  List<Object?> get props => [licenceToken, deviceToken, serverTime];
}
