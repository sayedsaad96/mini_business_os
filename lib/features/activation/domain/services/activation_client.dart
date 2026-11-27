import '../models/activation_registration.dart';
import '../models/activation_request.dart';

/// Contract with the production activation service.
///
/// Redemption is a server-side single-use operation: an expired or already
/// consumed code is refused, and a retry of the same device fingerprint after
/// a timeout returns the original registration instead of duplicating it.
/// The signature material stays on the server.
abstract interface class ActivationClient {
  Future<ActivationRegistration> redeem(ActivationRequest request);
}
