/// The one rule that decides whether a staff member belongs to a branch.
///
/// An explicit membership row grants exactly the branches it lists. A member
/// with no explicit rows belongs to their primary branch only, and a member
/// with neither belongs nowhere. Every SQL check that scopes a staff member to
/// a branch must use this fragment, so the posting gateway, the posting
/// authorizer and the access checks can never disagree about a member.
///
/// [user] is the table or alias of the `users` row, [branch] the expression
/// for the branch id and [merchant] the expression for the merchant id that
/// scopes the membership rows.
String branchMembershipSql({
  required String user,
  required String branch,
  required String merchant,
}) =>
    '('
    'EXISTS ('
    'SELECT 1 FROM user_branch_memberships membership '
    'WHERE membership.user_id = $user.id '
    'AND membership.merchant_id = $merchant '
    'AND membership.branch_id = $branch'
    ') '
    'OR ('
    'NOT EXISTS ('
    'SELECT 1 FROM user_branch_memberships membership '
    'WHERE membership.user_id = $user.id '
    'AND membership.merchant_id = $merchant'
    ') '
    'AND $user.branch_id IS NOT NULL '
    'AND $user.branch_id = $branch'
    ')'
    ')';
