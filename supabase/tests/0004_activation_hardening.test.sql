-- pgTAP tests for A2 activation hardening: typed single-use codes, branch
-- serialized activation, owner/writer separation, writer replacement, and
-- direct SQL guards. Run with: supabase test db.

begin;
select plan(45);

create extension if not exists pgtap with schema extensions;

create function pg_temp.issue(
  p_merchant uuid,
  p_branch uuid,
  p_kind text default 'operational',
  p_max integer default 5
) returns jsonb
language sql
as $$
  select public.admin_issue_activation_code(
    'operator@mbos.test', p_merchant, p_branch, 48,
    p_kind::public.activation_code_kind, p_max, null
  );
$$;

create function pg_temp.redeem(
  p_code text,
  p_fp text,
  p_idem text,
  p_kind text
) returns jsonb
language sql
as $$
  select public.redeem_activation_code_v2(
    p_code, 'Till', p_fp, 'android', p_idem,
    p_kind::public.activation_code_kind
  );
$$;

create temp table fx (key text primary key, merchant_id uuid, branch_id uuid);
insert into fx
select 'a', (r ->> 'merchant_id')::uuid, (r ->> 'branch_id')::uuid
from (
  select public.admin_create_merchant(
    'operator@mbos.test', 'متجر أ', null, '0100000001',
    'general_trade', 'EGP', 'الفرع الرئيسي', 'Africa/Cairo', 30, 7
  ) as r
) s;
insert into fx
select 'a2', (select merchant_id from fx where key = 'a'),
       (r ->> 'branch_id')::uuid
from (
  select public.admin_create_branch(
    'operator@mbos.test', (select merchant_id from fx where key = 'a'),
    'فرع ثان'
  ) as r
) s;
insert into fx
select 'b', (r ->> 'merchant_id')::uuid, (r ->> 'branch_id')::uuid
from (
  select public.admin_create_merchant(
    'operator@mbos.test', 'متجر ب', null, '0100000002',
    'general_trade', 'EGP', 'الفرع الرئيسي', 'Africa/Cairo', 30, 7
  ) as r
) s;

create temp table issued (name text primary key, code text, code_id uuid, payload jsonb);

-- 1-3: Issuance is typed and stores only a hash plus display suffix.
insert into issued
select 'op1', r ->> 'code', (r ->> 'code_id')::uuid, r
from (select pg_temp.issue(
  (select merchant_id from fx where key = 'a'),
  (select branch_id from fx where key = 'a')
) as r) s;
select ok(
  (select code ~ '^MBOS-' and payload ->> 'kind' = 'operational'
     and code :: text = payload ->> 'qr_payload'
     and right(code, 4) = payload ->> 'code_last4'
   from issued where name = 'op1'),
  'issuance returns a typed operational code once with a QR payload'
);
select ok(
  not exists (
    select 1 from information_schema.columns
    where table_schema = 'public' and table_name = 'activation_codes'
      and column_name = 'code'
  ),
  'the plaintext activation code column is removed'
);
select is(
  (select c.code_hash from public.activation_codes c
   where c.id = (select code_id from issued where name = 'op1')),
  public.activation_code_hash((select code from issued where name = 'op1')),
  'only the normalized code hash is stored'
);

-- 4-6: The first operational redemption creates the branch writer epoch.
select is(
  (pg_temp.redeem(
    (select code from issued where name = 'op1'), 'fp-w1', 'idem-op1', 'operational'
  ) -> 'registration' ->> 'role'),
  'writer',
  'operational redemption registers a writer device'
);
select is(
  (select d.role || ':' || coalesce(d.writer_id::text, 'null') || ':' || d.status
   from public.devices d where d.fingerprint = 'fp-w1'),
  (select 'writer:' || w.id::text || ':active'
   from public.writer_identities w
   where w.merchant_id = (select merchant_id from fx where key = 'a')
     and w.branch_id = (select branch_id from fx where key = 'a')),
  'the writer device is bound to one active writer identity'
);
select ok(
  (select b.writer_epoch = 1 from public.branches b
   where b.id = (select branch_id from fx where key = 'a'))
  and exists (
    select 1 from sync.writer_epochs e
    where e.device_id = (select id from public.devices where fingerprint = 'fp-w1')
      and e.branch_id = (select branch_id from fx where key = 'a')
      and e.epoch = 1 and e.status = 'active'
  ),
  'the branch epoch advances and the first epoch is active'
);

-- 7-8: Idempotent replay returns the original identity; one device row exists.
select is(
  (pg_temp.redeem(
    (select code from issued where name = 'op1'), 'fp-w1', 'idem-op1', 'operational'
  ) -> 'registration' ->> 'device_id'),
  (select id::text from public.devices where fingerprint = 'fp-w1'),
  'a retry with the same device-bound idempotency key returns the original registration'
);
select is(
  (select count(*) from public.devices where fingerprint = 'fp-w1'),
  1::bigint,
  'idempotent replay never creates a duplicate device'
);

-- 9-11: A second operational code cannot create a second active writer.
insert into issued
select 'op2', r ->> 'code', (r ->> 'code_id')::uuid, r
from (select pg_temp.issue(
  (select merchant_id from fx where key = 'a'),
  (select branch_id from fx where key = 'a')
) as r) s;
select is(
  pg_temp.redeem(
    (select code from issued where name = 'op2'), 'fp-w2', 'idem-op2', 'operational'
  ) ->> 'error_code',
  'branch_writer_exists',
  'a second operational code for the same branch is refused'
);
select is(
  (select count(*) from public.devices
   where merchant_id = (select merchant_id from fx where key = 'a')
     and branch_id = (select branch_id from fx where key = 'a')
     and status = 'active' and role = 'writer'),
  1::bigint,
  'the branch keeps exactly one active writer'
);
select throws_ok(
  $$
    insert into public.devices
      (merchant_id, branch_id, fingerprint, device_name, platform, writer_id)
    values (
      (select merchant_id from fx where key = 'a'),
      (select branch_id from fx where key = 'a'),
      'fp-direct',
      'Direct',
      'windows',
      (select id from public.writer_identities
       where merchant_id = (select merchant_id from fx where key = 'a')
         and branch_id = (select branch_id from fx where key = 'a')
         and status = 'active')
    )
  $$,
  '23505',
  null,
  'direct SQL cannot insert a second active writer device for the branch'
);

-- 12-17: Owner pairing is typed, branch-scoped, and separate from writers.
insert into issued
select 'owner1', r ->> 'code', (r ->> 'code_id')::uuid, r
from (select pg_temp.issue(
  (select merchant_id from fx where key = 'a'),
  (select branch_id from fx where key = 'a'),
  'owner_pairing'
) as r) s;
select ok(
  (select code like 'OWN-%' and payload ->> 'kind' = 'owner_pairing'
   from issued where name = 'owner1'),
  'owner pairing issuance uses the OWN prefix and owner_pairing kind'
);
select is(
  pg_temp.redeem(
    (select code from issued where name = 'owner1'), 'fp-wrong-kind', 'idem-wk', 'operational'
  ) ->> 'error_code',
  'wrong_kind',
  'an owner pairing code presented to the operational flow is refused'
);
select ok(
  (select attempt_count = 1 and kind = 'owner_pairing' from public.activation_codes
   where id = (select code_id from issued where name = 'owner1'))
  and exists (
    select 1 from public.activation_attempts a
    where a.code_id = (select code_id from issued where name = 'owner1')
      and a.fingerprint = 'fp-wrong-kind' and a.outcome = 'wrong_kind'
  ),
  'a wrong-kind attempt increments the counter and is audited'
);
select ok(
  (pg_temp.redeem(
    (select code from issued where name = 'owner1'), 'fp-owner', 'idem-owner', 'owner_pairing'
  ) -> 'registration') @> '{"role": "owner", "writer_id": null, "writer_epoch": 0}'::jsonb,
  'owner pairing registers an owner device without a writer identity'
);
select ok(
  (select public.get_device_licence(id) ->> 'subscription_status' = 'active'
     and public.get_device_licence(id) ->> 'device_role' = 'owner'
     and (public.get_device_licence(id) ->> 'writer_epoch')::integer = 0
   from public.devices where fingerprint = 'fp-owner'),
  'the owner device licence is active with role owner and epoch zero'
);
select ok(
  (select count(*) from public.devices
   where merchant_id = (select merchant_id from fx where key = 'a')
     and branch_id = (select branch_id from fx where key = 'a')
     and status = 'active' and role = 'writer') = 1
  and (select writer_epoch from public.branches
       where id = (select branch_id from fx where key = 'a')) = 1,
  'owner pairing leaves the branch writer slot and epoch untouched'
);
select ok(
  not exists (
    select 1 from information_schema.columns
    where table_schema = 'public' and table_name = 'activation_attempts'
      and column_name in ('code', 'code_hash', 'secret')
  )
  and not exists (
    select 1 from public.activation_attempts a
    where coalesce(a.detail, '') like '%' || (select code from issued where name = 'op1') || '%'
  ),
  'attempt audit rows never store the plaintext code or its hash'
);

-- 18-25: Typed replacement rotates the writer epoch and retires the old one.
insert into issued
select 'rep1', r ->> 'code', (r ->> 'code_id')::uuid, r
from (select pg_temp.issue(
  (select merchant_id from fx where key = 'a'),
  (select branch_id from fx where key = 'a'),
  'replacement'
) as r) s;
select is(
  (select payload ->> 'target_device_id' from issued where name = 'rep1')::uuid,
  (select id from public.devices where fingerprint = 'fp-w1'),
  'replacement issuance targets the active writer device'
);
select is(
  pg_temp.redeem(
    (select code from issued where name = 'rep1'), 'fp-w1', 'idem-op1', 'replacement'
  ) ->> 'error_code',
  'idempotency_conflict',
  'an idempotency key bound to another code is refused'
);
select ok(
  (pg_temp.redeem(
    (select code from issued where name = 'rep1'), 'fp-w2', 'idem-rep1', 'replacement'
  ) -> 'registration') @> jsonb_build_object(
    'role', 'writer',
    'writer_epoch', 2
  ),
  'replacement by a new fingerprint succeeds with the next epoch'
);
select ok(
  (select d.status = 'replaced' and d.retired_reason = 'replacement'
     and d.replaced_by_device_id = (select id from public.devices where fingerprint = 'fp-w2')
   from public.devices d where d.fingerprint = 'fp-w1'),
  'the replaced writer device records its successor'
);
select ok(
  (select b.writer_epoch = 2 from public.branches b
   where b.id = (select branch_id from fx where key = 'a'))
  and exists (
    select 1 from sync.writer_epochs e
    where e.device_id = (select id from public.devices where fingerprint = 'fp-w2')
      and e.epoch = 2 and e.status = 'active'
  )
  and exists (
    select 1 from sync.writer_epochs e
    where e.device_id = (select id from public.devices where fingerprint = 'fp-w1')
      and e.status = 'retired'
  )
  and exists (
    select 1 from public.writer_identities w
    where w.merchant_id = (select merchant_id from fx where key = 'a')
      and w.branch_id = (select branch_id from fx where key = 'a')
      and w.status = 'active'
  ),
  'replacement retires the old epoch and advances the branch epoch'
);
select ok(
  (select public.get_device_licence(id) ->> 'subscription_status' = 'suspended'
     and (public.get_device_licence(id) ->> 'writer_epoch')::integer = 0
   from public.devices where fingerprint = 'fp-w1'),
  'the replaced device licence is suspended with no active epoch'
);
insert into issued
select 'op3', r ->> 'code', (r ->> 'code_id')::uuid, r
from (select pg_temp.issue(
  (select merchant_id from fx where key = 'a'),
  (select branch_id from fx where key = 'a')
) as r) s;
select is(
  pg_temp.redeem(
    (select code from issued where name = 'op3'), 'fp-w1', 'idem-op3', 'operational'
  ) ->> 'error_code',
  'device_conflict',
  'a retired device cannot be reactivated by an operational code'
);
insert into issued
select 'rep2', r ->> 'code', (r ->> 'code_id')::uuid, r
from (select pg_temp.issue(
  (select merchant_id from fx where key = 'a'),
  (select branch_id from fx where key = 'a'),
  'replacement'
) as r) s;
select is(
  pg_temp.redeem(
    (select code from issued where name = 'rep2'), 'fp-w1', 'idem-rep2', 'replacement'
  ) ->> 'error_code',
  'device_conflict',
  'a replacement code cannot be applied to an existing device fingerprint'
);

-- 26-33: Owner plane authorization and serialized replacement.
select set_config(
  'request.jwt.claims',
  (select jsonb_build_object(
    'device_id', id::text
  )::text from public.devices where fingerprint = 'fp-owner'),
  true
);
select ok(
  (owner.replace_writer(
    (select merchant_id from fx where key = 'a'),
    (select branch_id from fx where key = 'a'),
    (select id from public.devices where fingerprint = 'fp-w2'),
    'fp-w3', 'Till 3', 'windows', false
  ) ->> 'writer_epoch')::integer = 3,
  'an active owner device replaces the writer and increments the branch epoch'
);
select ok(
  (select d.status = 'replaced' and d.retired_reason = 'owner_replacement'
   from public.devices d where d.fingerprint = 'fp-w2')
  and (select b.writer_epoch = 3 from public.branches b
       where b.id = (select branch_id from fx where key = 'a'))
  and exists (
    select 1 from public.devices d
    where d.fingerprint = 'fp-w3' and d.status = 'active' and d.role = 'writer'
  ),
  'owner replacement retires the old device and activates the new writer'
);
select is(
  pg_temp.redeem(
    (select code from issued where name = 'rep2'), 'fp-w4', 'idem-rep2b', 'replacement'
  ) ->> 'error_code',
  'replacement_conflict',
  'a replacement code whose target writer was already replaced is refused'
);
insert into owner.decision_requests
  (id, merchant_id, branch_id, requested_by, action_type, requested_value, policy_limit)
values
  ('aaaaaaaa-1111-1111-1111-111111111111',
   (select merchant_id from fx where key = 'a'),
   (select branch_id from fx where key = 'a'),
   'cashier-1', 'discount', 100, 100),
  ('aaaaaaaa-1111-1111-1111-111111111112',
   (select merchant_id from fx where key = 'a'),
   (select branch_id from fx where key = 'a'),
   'cashier-1', 'discount', 100, 100);
select is(
  owner.resolve_decision(
    'aaaaaaaa-1111-1111-1111-111111111111', 'approved', 'owner-1', 'ok'
  ) ->> 'status',
  'approved',
  'an active owner device may resolve a pending decision'
);
select set_config(
  'request.jwt.claims',
  (select jsonb_build_object(
    'device_id', id::text
  )::text from public.devices where fingerprint = 'fp-w3'),
  true
);
select throws_ok(
  $$select owner.resolve_decision(
    'aaaaaaaa-1111-1111-1111-111111111112', 'approved', 'owner-1', 'ok')$$,
  'an active owner device is required',
  'a writer device cannot resolve owner decisions'
);
select throws_ok(
  $$select owner.replace_writer(
    (select merchant_id from fx where key = 'a'),
    (select branch_id from fx where key = 'a'),
    (select id from public.devices where fingerprint = 'fp-w3'),
    'fp-w9', 'Till 9', 'windows', false)$$,
  'an active owner device is required',
  'a writer device cannot replace the branch writer'
);
select throws_ok(
  $$select pg_temp.issue(
    (select merchant_id from fx where key = 'b'),
    (select branch_id from fx where key = 'b'),
    'replacement')$$,
  'replacement requires an active writer device',
  'a replacement code cannot be issued for a branch without an active writer'
);

-- 34-38: Kind, scope, attempt limit, cancellation, and expiry.
insert into issued
select 'a2-op1', r ->> 'code', (r ->> 'code_id')::uuid, r
from (select pg_temp.issue(
  (select merchant_id from fx where key = 'a'),
  (select branch_id from fx where key = 'a2')
) as r) s;
select is(
  pg_temp.redeem(
    (select code from issued where name = 'a2-op1'), 'fp-w1', 'idem-scope', 'operational'
  ) ->> 'error_code',
  'device_scope_conflict',
  'a device registered to another branch cannot redeem an operational code'
);
insert into issued
select 'b-limit', r ->> 'code', (r ->> 'code_id')::uuid, r
from (select pg_temp.issue(
  (select merchant_id from fx where key = 'b'),
  (select branch_id from fx where key = 'b'),
  'operational', 2
) as r) s;
select is(
  pg_temp.redeem(
    (select code from issued where name = 'b-limit'), 'fp-l1', 'idem-l1', 'owner_pairing'
  ) ->> 'error_code',
  'wrong_kind',
  'the first wrong-kind attempt is audited as wrong_kind'
);
select is(
  pg_temp.redeem(
    (select code from issued where name = 'b-limit'), 'fp-l2', 'idem-l2', 'owner_pairing'
  ) ->> 'error_code',
  'wrong_kind',
  'a second wrong-kind attempt is still under the two-attempt limit'
);
select is(
  pg_temp.redeem(
    (select code from issued where name = 'b-limit'), 'fp-l3', 'idem-l3', 'owner_pairing'
  ) ->> 'error_code',
  'attempt_limit',
  'exceeding the configured attempt limit is refused'
);
select is(
  pg_temp.redeem(
    (select code from issued where name = 'b-limit'), 'fp-l4', 'idem-l4', 'operational'
  ) ->> 'error_code',
  'attempt_limit',
  'a code that reached its attempt limit cannot be redeemed afterwards'
);
insert into issued
select 'b-cancel', r ->> 'code', (r ->> 'code_id')::uuid, r
from (select pg_temp.issue(
  (select merchant_id from fx where key = 'b'),
  (select branch_id from fx where key = 'b')
) as r) s;
select ok(
  (public.admin_cancel_activation_code(
    'operator@mbos.test', (select code_id from issued where name = 'b-cancel'), 'test'
  ) ->> 'status') = 'cancelled'
  and pg_temp.redeem(
    (select code from issued where name = 'b-cancel'), 'fp-cancel', 'idem-cancel', 'operational'
  ) ->> 'error_code' = 'cancelled',
  'a cancelled code is refused with a typed cancelled error'
);
insert into issued
select 'b-expired', r ->> 'code', (r ->> 'code_id')::uuid, r
from (select pg_temp.issue(
  (select merchant_id from fx where key = 'b'),
  (select branch_id from fx where key = 'b')
) as r) s;
update public.activation_codes
  set expires_at = now() - interval '1 minute'
  where id = (select code_id from issued where name = 'b-expired');
select is(
  pg_temp.redeem(
    (select code from issued where name = 'b-expired'), 'fp-expired', 'idem-exp', 'operational'
  ) ->> 'error_code',
  'expired',
  'an expired code is refused with a typed expired error'
);

-- 39-43: Direct SQL guards and operator view hygiene.
select throws_ok(
  $$
    update public.branches set writer_epoch = 1
    where id = (select branch_id from fx where key = 'a')
  $$,
  'branch writer epoch cannot decrease',
  'the branch writer epoch cannot be moved backwards directly'
);
select throws_ok(
  $$
    update public.devices set role = 'owner'
    where fingerprint = 'fp-w3'
  $$,
  'device role is immutable',
  'a writer device cannot be converted into an owner device'
);
select throws_ok(
  $$
    update public.devices set status = 'active'
    where fingerprint = 'fp-w1'
  $$,
  'a retired device cannot be reactivated',
  'a retired device cannot be reactivated directly'
);
select throws_ok(
  $$
    insert into sync.bundles (
      merchant_id, branch_id, device_id, transaction_id, action, payload_hash,
      schema_version, writer_epoch, sequence, event_id, payload
    ) values (
      (select merchant_id from fx where key = 'a'),
      (select branch_id from fx where key = 'a'),
      (select id from public.devices where fingerprint = 'fp-w3'),
      'retired-epoch', 'sale.checkout', 'hash-retired',
      2, 1, 1, gen_random_uuid(), '{}'::jsonb
    )
  $$,
  'bundle writer epoch is not active for the branch',
  'a bundle stamped with a retired writer epoch is refused by the trigger'
);
select ok(
  position('code_hash' in public.admin_get_merchant(
    (select merchant_id from fx where key = 'a')
  )::text) = 0
  and (select bool_and(
      c ? 'code_last4' and c ? 'status' and c ? 'kind'
      and not (c ? 'code') and not (c ? 'code_hash')
    )
    from jsonb_array_elements(
      public.admin_get_merchant((select merchant_id from fx where key = 'a'))
        -> 'activation_codes'
    ) c),
  'the operator merchant view exposes suffix/status/kind without code secrets'
);

select * from finish();
rollback;
