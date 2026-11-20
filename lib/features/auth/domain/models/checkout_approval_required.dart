import 'posting_approval_required.dart';

class CheckoutApprovalRequired extends PostingApprovalRequired {
  CheckoutApprovalRequired({
    required super.request,
    required super.context,
    required super.requiredRole,
    required super.policyRevision,
    required super.emergency,
  }) : super('يتطلب هذا البيع موافقة ${requiredRole.arabicName}');
}
