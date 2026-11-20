import '../../../../core/posting/posting_context.dart';
import 'user_role.dart';

class CheckoutApprovalRequired extends StateError {
  CheckoutApprovalRequired({
    required this.request,
    required this.context,
    required this.requiredRole,
    required this.policyRevision,
    required this.emergency,
  }) : super('يتطلب هذا البيع موافقة ${requiredRole.arabicName}');

  final PostingRequest request;
  final PostingContext context;
  final UserRole requiredRole;
  final String policyRevision;
  final bool emergency;
}
