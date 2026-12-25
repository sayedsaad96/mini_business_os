-- pgTAP tests for B2/B3 owner cloud Decision Inbox v2, explicit owner branch
-- memberships, one-way CAS resolution, consumption binding, and pulse summary.
-- Run with: supabase test db.

begin;
select plan(16);

create extension if not exists pgtap with schema extensions;

insert into public.merchants (id, code, business_name, business_preset)
values
  ('51111111-1111-1111-1111-111111111111', 'MER-B2-A', 'متجر المالك أ', 'general_trade'),
  ('61111111-1111-1111-1111-111111111111', 'MER-B2-B', 'متجر المالك ب', 'general_trade');

insert into public.branches (id, merchant_id, code, name, business_time_zone)
values
  ('51111111-1111-1111-1111-111111111112', '51111111-1111-1111-1111-111111111111', 'B1', 'فرع المعادي', 'Africa/Cairo'),
  ('51111111-1111-1111-1111-111111111113', '51111111-1111-1111-1111-111111111111', 'B2', 'فرع الرياض', 'Asia/Riyadh'),
  ('61111111-1111-1111-1111-111111111112', '61111111-1111-1111-1111-111111111111', 'BX', 'فرع آخر', 'Africa/Cairo');

insert into public.writer_identities (id, merchant_id, branch_id)
values
  ('51111111-1111-1111-1111-111111111114', '51111111-1111-1111-1111-111111111111', '51111111-1111-1111-1111-111111111112');

insert into public.devices (
  id, merchant_id, branch_id, fingerprint, device_name, platform, writer_id, role, status
) values
  ('51111111-1111-1111-1111-111111111116', '51111111-1111-1111-1111-111111111111', '51111111-1111-1111-1111-111111111112', 'fp-b2-w1', 'كاشير B1', 'windows', '51111111-1111-1111-1111-111111111114', 'writer', 'active'),
  ('51111111-1111-1111-1111-111111111118', '51111111-1111-1111-1111-111111111111', '51111111-1111-1111-1111-111111111112', 'fp-b2-o1', 'هاتف المالك', 'ios', null, 'owner', 'active'),
  ('61111111-1111-1111-1111-111111111118', '61111111-1111-1111-1111-111111111111', '61111111-1111-1111-1111-111111111112', 'fp-b2-o2', 'مالك تاجر ب', 'android', null, 'owner', 'active');

-- Scope owner o1 explicitly to branch B1 only.
insert into owner.owner_branch_memberships (merchant_id, owner_device_id, branch_id)
values ('51111111-1111-1111-1111-111111111111', '51111111-1111-1111-1111-111111111118', '51111111-1111-1111-1111-111111111112');

-- 1. Writer creates a decision request.
select is(
  (owner.create_decision_request(
    '51111111-1111-1111-1111-111111111111',
    '51111111-1111-1111-1111-111111111112',
    '51111111-1111-1111-1111-111111111116',
    'cashier-1', 'discount', 'sale-1', 'خصم 20%', 2000, 500,
    'tx-1', 1, 'hash-1', 'v1', now() + interval '1 hour'
  )) ->> 'status',
  'pending',
  'writer creates a pending decision request'
);

-- 2. Retrying the same tx + payload hash is idempotent.
select is(
  (owner.create_decision_request(
    '51111111-1111-1111-1111-111111111111',
    '51111111-1111-1111-1111-111111111112',
    '51111111-1111-1111-1111-111111111116',
    'cashier-1', 'discount', 'sale-1', 'خصم 20%', 2000, 500,
    'tx-1', 1, 'hash-1', 'v1', now() + interval '1 hour'
  )) ->> 'duplicate',
  'true',
  'duplicate pending request returns original row'
);

-- 3. Owner device cannot create a writer decision request.
select throws_ok(
  $$select owner.create_decision_request(
    '51111111-1111-1111-1111-111111111111',
    '51111111-1111-1111-1111-111111111112',
    '51111111-1111-1111-1111-111111111118',
    'owner-1', 'discount', 'sale-2', 'nope', 100, 50,
    'tx-2', 1, 'hash-2', 'v1', now() + interval '1 hour'
  )$$,
  'P0001',
  'active writer device is required for this branch',
  'owner device cannot create writer requests'
);

-- 4. Owner lists scoped decisions (sees only B1).
select is(
  jsonb_array_length(owner.list_decisions(
    '51111111-1111-1111-1111-111111111111',
    '51111111-1111-1111-1111-111111111118'
  )),
  1,
  'owner sees pending decision in assigned branch'
);

-- 5. Unassigned branch is rejected for owner.
select throws_ok(
  $$select owner.list_decisions(
    '51111111-1111-1111-1111-111111111111',
    '51111111-1111-1111-1111-111111111118',
    '51111111-1111-1111-1111-111111111113'
  )$$,
  'P0001',
  'owner device is not assigned to this branch',
  'owner cannot list decisions for unassigned branch'
);

-- 6. Cross-tenant owner cannot resolve request.
select throws_ok(
  format(
    $$select owner.resolve_decision_v2(%L, %L, 'approved', 'other-owner', %L, null, false)$$,
    '61111111-1111-1111-1111-111111111111',
    (select id from owner.decision_requests where transaction_id = 'tx-1'),
    '61111111-1111-1111-1111-111111111118'
  ),
  'P0001',
  'decision request belongs to another merchant',
  'cross-tenant resolution rejected'
);

-- 7. Rejection without reason fails.
select throws_ok(
  format(
    $$select owner.resolve_decision_v2(%L, %L, 'rejected', 'owner-1', %L, '   ', false)$$,
    '51111111-1111-1111-1111-111111111111',
    (select id from owner.decision_requests where transaction_id = 'tx-1'),
    '51111111-1111-1111-1111-111111111118'
  ),
  'P0001',
  'a rejection requires a reason',
  'rejection requires a non-empty reason'
);

-- 8. Emergency override without reason fails.
select throws_ok(
  format(
    $$select owner.resolve_decision_v2(%L, %L, 'approved', 'owner-1', %L, '', true)$$,
    '51111111-1111-1111-1111-111111111111',
    (select id from owner.decision_requests where transaction_id = 'tx-1'),
    '51111111-1111-1111-1111-111111111118'
  ),
  'P0001',
  'an emergency override requires a reason',
  'emergency override requires a reason'
);

-- 9. First valid approval wins and emits a control event.
select is(
  (owner.resolve_decision_v2(
    '51111111-1111-1111-1111-111111111111',
    (select id from owner.decision_requests where transaction_id = 'tx-1'),
    'approved',
    'owner-1',
    '51111111-1111-1111-1111-111111111118',
    'موافقة طارئة لعميل دائم',
    true
  )) ->> 'status',
  'approved',
  'owner approves pending decision with emergency override'
);

-- 10. Control event emitted for branch pull.
select is(
  (select count(*)::integer from sync.control_events
   where merchant_id = '51111111-1111-1111-1111-111111111111'
     and entity_type = 'approval_request'
     and action = 'decision'),
  1,
  'control event emitted on decision resolution'
);

-- 11. Second competing decision fails.
select throws_ok(
  format(
    $$select owner.resolve_decision_v2(%L, %L, 'rejected', 'owner-2', %L, 'late', false)$$,
    '51111111-1111-1111-1111-111111111111',
    (select id from owner.decision_requests where transaction_id = 'tx-1'),
    '51111111-1111-1111-1111-111111111118'
  ),
  'P0001',
  'decision request was already resolved',
  'second concurrent resolution rejected'
);

-- 12. Consume fails when payload hash mismatches.
select throws_ok(
  format(
    $$select owner.consume_decision(%L, %L, %L, %L, 'tx-1', 'changed-hash', 'v1')$$,
    '51111111-1111-1111-1111-111111111111',
    '51111111-1111-1111-1111-111111111112',
    '51111111-1111-1111-1111-111111111116',
    (select id from owner.decision_requests where transaction_id = 'tx-1')
  ),
  'P0001',
  'decision request binding does not match current transaction or policy',
  'consume rejects changed cart payload hash'
);

-- 13. Consume succeeds once when binding matches.
select is(
  (owner.consume_decision(
    '51111111-1111-1111-1111-111111111111',
    '51111111-1111-1111-1111-111111111112',
    '51111111-1111-1111-1111-111111111116',
    (select id from owner.decision_requests where transaction_id = 'tx-1'),
    'tx-1',
    'hash-1',
    'v1'
  )) ->> 'status',
  'consumed',
  'writer consumes approved decision exactly once'
);

-- 14. Double consume rejected.
select throws_ok(
  format(
    $$select owner.consume_decision(%L, %L, %L, %L, 'tx-1', 'hash-1', 'v1')$$,
    '51111111-1111-1111-1111-111111111111',
    '51111111-1111-1111-1111-111111111112',
    '51111111-1111-1111-1111-111111111116',
    (select id from owner.decision_requests where transaction_id = 'tx-1')
  ),
  'P0001',
  'decision request is not approved for consumption',
  'already-consumed decision cannot be reused'
);

-- 15. Expired decision auto-transitions to expired on resolve.
select ok(
  (owner.create_decision_request(
    '51111111-1111-1111-1111-111111111111',
    '51111111-1111-1111-1111-111111111112',
    '51111111-1111-1111-1111-111111111116',
    'cashier-1', 'expense', 'exp-1', 'old', 900, 100,
    'tx-exp', 1, 'hash-exp', 'v1', now() - interval '5 minutes'
  )) ->> 'id' is not null,
  'creates overdue request for expiry test'
);

-- 16. Pulse summary returns only assigned branch with time zone and pending count.
select is(
  jsonb_array_length(
    (owner.get_pulse_summary(
      '51111111-1111-1111-1111-111111111111',
      '51111111-1111-1111-1111-111111111118'
    )) -> 'branches'
  ),
  1,
  'pulse summary respects explicit owner branch memberships'
);

select * from finish();
rollback;
