import '../../../../core/l10n/app_locale_state.dart';
import 'posting_approval_required.dart';

class CheckoutApprovalRequired extends PostingApprovalRequired {
  CheckoutApprovalRequired({
    required super.request,
    required super.context,
    required super.requiredRole,
    required super.policyRevision,
    required super.emergency,
  }) : super(
         l10n(
           'يتطلب هذا البيع موافقة ${requiredRole.arabicName}',
           'This sale requires ${requiredRole.englishName} approval',
         ),
       );
}
