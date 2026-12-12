import 'package:equatable/equatable.dart';

/// Fresh credentials returned by the gateway licence endpoint during sync.
class LicenceRefreshResult extends Equatable {
  const LicenceRefreshResult({required this.licenceToken, this.deviceToken});

  final String licenceToken;
  final String? deviceToken;

  @override
  List<Object?> get props => [licenceToken, deviceToken];
}
