import '../../domain/models/device_licence.dart';
import '../../domain/services/device_licence_store.dart';
import 'http_activation_client.dart';

/// Only device-authenticated requests carry the local bearer token.
/// Onboarding uses a separately verified phone session.
class CommercialClient {
  CommercialClient(
    this.baseUrl,
    this.store,
    this.verifier, {
    this.transport = defaultActivationTransport,
  });
  final String baseUrl;
  final DeviceLicenceStore store;
  final DeviceLicenceVerifier? verifier;
  final ActivationTransport transport;

  DeviceLicence? get licence {
    final token = store.cached?.licenceToken;
    if (token == null) return null;
    try {
      return verifier?.verify(token);
    } on FormatException {
      return null;
    }
  }

  Future<Map<String, dynamic>> _post(
    String path,
    Map<String, dynamic> body, {
    String? token,
  }) {
    final base = Uri.parse(baseUrl);
    return transport(
      base.replace(path: '${base.path.replaceFirst(RegExp(r'/$'), '')}/$path'),
      {if (token != null) 'Authorization': 'Bearer $token'},
      body,
    ).timeout(const Duration(seconds: 25));
  }

  Future<Map<String, dynamic>> deviceRequest(
    String path,
    Map<String, dynamic> body,
  ) async {
    final token = (store.cached ?? await store.load())?.deviceToken;
    if (token == null || token.isEmpty) {
      throw StateError('Missing device session');
    }
    return _post('commercial/$path', body, token: token);
  }

  Future<String> requestRenewal() async =>
      (await deviceRequest('renewal', {}))['id'] as String;

  Future<void> sendCode(String phone, {required bool recovery}) async {
    await _post('trial/otp', {'phone': phone, 'recovery': recovery});
  }

  Future<Map<String, dynamic>> verifyPhone(String phone, String otp) =>
      _post('trial/verify', {'phone': phone, 'otp': otp});

  Future<Map<String, dynamic>> provision(
    String token,
    String name,
    String branch, {
    required bool recovery,
  }) => _post('trial/enrol', {
    'business_name': name,
    'branch_name': branch,
    'recovery': recovery,
  }, token: token);
}
