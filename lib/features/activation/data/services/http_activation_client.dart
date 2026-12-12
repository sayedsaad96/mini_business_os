import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../../domain/models/activation_registration.dart';
import '../../domain/models/activation_request.dart';
import '../../domain/services/activation_client.dart';

/// Injectable transport so contract tests can drive redemption without
/// opening sockets. The default transport issues one POST per call.
typedef ActivationTransport =
    Future<Map<String, dynamic>> Function(
      Uri uri,
      Map<String, String> headers,
      Map<String, dynamic> body,
    );

Future<Map<String, dynamic>> defaultActivationTransport(
  Uri uri,
  Map<String, String> headers,
  Map<String, dynamic> body,
) async {
  final client = HttpClient()
    ..connectionTimeout = const Duration(seconds: 15);
  try {
    final request = await client.postUrl(uri);
    request.headers.contentType = ContentType.json;
    headers.forEach(request.headers.set);
    request.write(jsonEncode(body));
    final response = await request.close();
    final text = await response.transform(utf8.decoder).join();
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final preview = text.length > 200 ? text.substring(0, 200) : text;
      throw HttpException(
        'activation service returned ${response.statusCode}: $preview',
        uri: uri,
      );
    }
    final decoded = jsonDecode(text);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('activation response is not an object');
    }
    return decoded;
  } finally {
    client.close();
  }
}

/// Redeems activation codes against the server over HTTPS/HTTP.
class HttpActivationClient implements ActivationClient {
  HttpActivationClient({
    required String baseUrl,
    ActivationTransport? transport,
    this._authHeaders,
  }) : _endpoint = _resolveEndpoint(baseUrl),
       _transport = transport ?? defaultActivationTransport;

  final Uri _endpoint;
  final ActivationTransport _transport;
  final Map<String, String> Function()? _authHeaders;

  static Uri _resolveEndpoint(String baseUrl) {
    final base = Uri.parse(baseUrl);
    final path = base.path.endsWith('/')
        ? '${base.path}activation/redeem'
        : '${base.path}/activation/redeem';
    return base.replace(path: path);
  }

  @override
  Future<ActivationRegistration> redeem(ActivationRequest request) async {
    final headers = _authHeaders?.call() ?? const <String, String>{};
    final payload = await _transport(_endpoint, headers, request.toJson());
    return ActivationRegistration.fromJson(payload);
  }
}
