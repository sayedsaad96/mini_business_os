import '../../../../core/posting/posting_context.dart';
import 'user_role.dart';

class PostingApprovalRequired extends StateError {
  PostingApprovalRequired(
    super.message, {
    required this.request,
    required this.context,
    required this.requiredRole,
    required this.policyRevision,
    this.emergency = false,
  });

  final PostingRequest request;
  final PostingContext context;
  final UserRole requiredRole;
  final String policyRevision;
  final bool emergency;
}
