-- 0008: pgTAP verification for Admin Control Plane v2 (migration 0012).
begin;
select plan(17);

create extension if not exists pgtap with schema extensions;

-- Seed test merchants, branches, operators
insert into admin.operators (user_id, email, display_name, role) values
  ('00000000-0000-0000-0000-000000000001', 'super@mbos.test', 'Super', 'super_admin'),
  ('00000000-0000-0000-0000-000000000002', 'support@mbos.test', 'Support', 'support_admin');

select is(
  (admin.resolve_operator('00000000-0000-0000-0000-000000000001') ->> 'role'),
  'super_admin',
  'resolve_operator returns active operator role'
);

select is(
  admin.resolve_operator('00000000-0000-0000-0000-000000000099'),
  null::jsonb,
  'resolve_operator returns null for unknown user'
);

-- Create merchant A and B
create temp table c2_fx (k text primary key, val jsonb);
insert into c2_fx (k, val) values
  ('m_a', public.admin_create_merchant('super@mbos.test', 'Merchant A', 'Ali', '01001', 'retail', 'EGP', 'Main A', 'Africa/Cairo', 14, 7)),
  ('m_b', public.admin_create_merchant('super@mbos.test', 'Merchant B', 'Sara', '01002', 'supermarket', 'EGP', 'Main B', 'Africa/Cairo', 14, 7));

-- 1. Redaction masks sensitive keys
select is(
  admin.redact_jsonb('{"code":"MBOS-1234","pin":"7416","safe":"ok"}'::jsonb) ->> 'code',
  '[REDACTED]',
  'redact_jsonb masks activation code'
);
select is(
  admin.redact_jsonb('{"code":"MBOS-1234","pin":"7416","safe":"ok"}'::jsonb) ->> 'safe',
  'ok',
  'redact_jsonb preserves non-sensitive fields'
);

-- 2. Append-only audit log refuses UPDATE/DELETE
select throws_ok(
  $$delete from public.admin_audit_logs$$,
  'admin_audit_logs is append-only',
  'admin_audit_logs rejects DELETE'
);
select throws_ok(
  $$update public.admin_audit_logs set action = 'tampered'$$,
  'admin_audit_logs is append-only',
  'admin_audit_logs rejects UPDATE'
);

-- 3. Idempotent payment replay returns duplicate=true; conflict throws
select is(
  (admin.record_payment_idempotent(
    '00000000-0000-0000-0000-000000000001', 'super@mbos.test', 'super_admin',
    (select (val ->> 'merchant_id')::uuid from c2_fx where k = 'm_a'), 50000, 'cash', 30, 'EGP', 'init', 'pay-idem-1', 'req-1'
  ) ->> 'duplicate')::boolean,
  false,
  'first payment succeeds'
);
select is(
  (admin.record_payment_idempotent(
    '00000000-0000-0000-0000-000000000001', 'super@mbos.test', 'super_admin',
    (select (val ->> 'merchant_id')::uuid from c2_fx where k = 'm_a'), 50000, 'cash', 30, 'EGP', 'retry', 'pay-idem-1', 'req-2'
  ) ->> 'duplicate')::boolean,
  true,
  'identical idempotent payment retry deduplicates'
);
select throws_ok(
  format(
    $$select admin.record_payment_idempotent('00000000-0000-0000-0000-000000000001','super@mbos.test','super_admin',%L::uuid,99999,'cash',30,'EGP','tamper','pay-idem-1','req-3')$$,
    (select val ->> 'merchant_id' from c2_fx where k = 'm_a')
  ),
  'P0001',
  'idempotency_conflict: payment key reused with different payload',
  'conflicting payment payload for same idempotency key is rejected'
);

-- 4. Subscription restrict suspends licence
select is(
  (admin.transition_subscription(
    '00000000-0000-0000-0000-000000000001', 'super@mbos.test', 'super_admin',
    (select (val ->> 'merchant_id')::uuid from c2_fx where k = 'm_a'), 'restrict', 'late payment', null, null, null, 'req-4'
  ) ->> 'status'),
  'restricted',
  'subscription transitions to restricted with reason'
);

-- 5. Feature flag 5-level precedence: branch > merchant > preset > plan > global
select admin.upsert_feature_flag('00000000-0000-0000-0000-000000000001', 'super@mbos.test', 'super_admin', 'new_pos', 'global', '', false, 'default off', 'f1');
select admin.upsert_feature_flag('00000000-0000-0000-0000-000000000001', 'super@mbos.test', 'super_admin', 'new_pos', 'merchant', (select val ->> 'merchant_id' from c2_fx where k = 'm_a'), true, 'merchant pilot', 'f2');
select admin.upsert_feature_flag('00000000-0000-0000-0000-000000000001', 'super@mbos.test', 'super_admin', 'new_pos', 'branch', (select val ->> 'branch_id' from c2_fx where k = 'm_a'), false, 'branch override', 'f3');

select is(
  (admin.resolve_feature_flags((select (val ->> 'merchant_id')::uuid from c2_fx where k = 'm_a'), (select (val ->> 'branch_id')::uuid from c2_fx where k = 'm_a')) ->> 'new_pos')::boolean,
  false,
  'branch flag overrides merchant and global'
);
select is(
  (admin.resolve_feature_flags((select (val ->> 'merchant_id')::uuid from c2_fx where k = 'm_a'), null) ->> 'new_pos')::boolean,
  true,
  'merchant flag overrides global'
);
select is(
  (admin.resolve_feature_flags((select (val ->> 'merchant_id')::uuid from c2_fx where k = 'm_b'), null) ->> 'new_pos')::boolean,
  false,
  'merchant B falls back to global flag'
);

-- 6. Ticket attachment cross-tenant / support grant check
insert into c2_fx (k, val) values (
  't_b',
  admin.create_ticket(
    '00000000-0000-0000-0000-000000000001', 'super@mbos.test', 'super_admin',
    (select (val ->> 'merchant_id')::uuid from c2_fx where k = 'm_b'), null, null, 'Issue', 'Sanitized desc', 'normal',
    '[{"id":"att-1","name":"log.txt"}]'::jsonb, 't1'
  )
);

select throws_ok(
  format(
    $$select admin.get_ticket_attachment('00000000-0000-0000-0000-000000000002','support_admin',%L::uuid,'att-1')$$,
    (select val ->> 'id' from c2_fx where k = 't_b')
  ),
  'support grant required for ticket attachments',
  'support_admin cannot read attachment without active grant'
);

-- 7. Telemetry dedup and PII key rejection
select is(
  (admin.record_telemetry_event((select (val ->> 'merchant_id')::uuid from c2_fx where k = 'm_a'), (select (val ->> 'branch_id')::uuid from c2_fx where k = 'm_a'), null, '11111111-1111-1111-1111-111111111111', 'sale_completed', '{"count":1}'::jsonb) ->> 'duplicate')::boolean,
  false,
  'first telemetry event accepted'
);
select is(
  (admin.record_telemetry_event((select (val ->> 'merchant_id')::uuid from c2_fx where k = 'm_a'), (select (val ->> 'branch_id')::uuid from c2_fx where k = 'm_a'), null, '11111111-1111-1111-1111-111111111111', 'sale_completed', '{"count":1}'::jsonb) ->> 'duplicate')::boolean,
  true,
  'duplicate telemetry event_id ignored'
);
select throws_ok(
  format(
    $$select admin.record_telemetry_event(%L::uuid,null,null,'22222222-2222-2222-2222-222222222222','sale_completed','{"customer_phone":"01000000000"}'::jsonb)$$,
    (select val ->> 'merchant_id' from c2_fx where k = 'm_a')
  ),
  'P0001',
  'telemetry metadata contains forbidden PII key: customer_phone',
  'telemetry rejects forbidden PII key'
);

select * from finish();
rollback;
