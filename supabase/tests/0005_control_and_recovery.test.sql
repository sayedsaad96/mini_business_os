-- pgTAP tests for A3 control plane, trusted sync reference, and restricted
-- recovery intake. Run with: supabase test db.

begin;
select plan(48);

create extension if not exists pgtap with schema extensions;

-- Fixtures: one merchant with two branches, an active writer per branch, a
-- revoked writer device with a retired epoch, and an active owner device.
-- A second merchant supplies a foreign branch for direct SQL guards.
insert into public.merchants (id, code, business_name, business_preset)
values
  ('11111111-1111-1111-1111-111111111111', 'MER-A3-A', 'متجر أ', 'general_trade'),
  ('22222222-2222-2222-2222-222222222222', 'MER-A3-B', 'متجر ب', 'general_trade');

insert into public.branches (id, merchant_id, code, name)
values
  ('11111111-1111-1111-1111-111111111112', '11111111-1111-1111-1111-111111111111', 'B1', 'فرع أول'),
  ('11111111-1111-1111-1111-111111111113', '11111111-1111-1111-1111-111111111111', 'B2', 'فرع ثان'),
  ('22222222-2222-2222-2222-222222222223', '22222222-2222-2222-2222-222222222222', 'BX', 'فرع ب');

insert into public.writer_identities (id, merchant_id, branch_id)
values
  ('11111111-1111-1111-1111-111111111114', '11111111-1111-1111-1111-111111111111', '11111111-1111-1111-1111-111111111112'),
  ('11111111-1111-1111-1111-111111111115', '11111111-1111-1111-1111-111111111111', '11111111-1111-1111-1111-111111111113');

insert into public.devices (id, merchant_id, branch_id, fingerprint, device_name, platform, writer_id, role, status)
values
  ('11111111-1111-1111-1111-111111111116', '11111111-1111-1111-1111-111111111111', '11111111-1111-1111-1111-111111111112', 'fp-a3-w1', 'كاشير 1', 'windows', '11111111-1111-1111-1111-111111111114', 'writer', 'active'),
  ('11111111-1111-1111-1111-111111111117', '11111111-1111-1111-1111-111111111111', '11111111-1111-1111-1111-111111111113', 'fp-a3-w2', 'كاشير 2', 'windows', '11111111-1111-1111-1111-111111111115', 'writer', 'active'),
  ('11111111-1111-1111-1111-111111111118', '11111111-1111-1111-1111-111111111111', '11111111-1111-1111-1111-111111111112', 'fp-a3-revoked', 'كاشير ملغى', 'windows', '11111111-1111-1111-1111-111111111114', 'writer', 'revoked'),
  ('11111111-1111-1111-1111-111111111119', '11111111-1111-1111-1111-111111111111', '11111111-1111-1111-1111-111111111112', 'fp-a3-owner', 'المالك', 'windows', null, 'owner', 'active');

insert into sync.writer_epochs (merchant_id, branch_id, device_id, epoch, status, retired_at)
values
  ('11111111-1111-1111-1111-111111111111', '11111111-1111-1111-1111-111111111112', '11111111-1111-1111-1111-111111111116', 1, 'active', null),
  ('11111111-1111-1111-1111-111111111111', '11111111-1111-1111-1111-111111111113', '11111111-1111-1111-1111-111111111117', 1, 'active', null),
  ('11111111-1111-1111-1111-111111111111', '11111111-1111-1111-1111-111111111112', '11111111-1111-1111-1111-111111111118', 2, 'retired', '2026-12-20T00:00:00Z');

insert into public.subscriptions (merchant_id, status, current_period_end, grace_days)
values ('11111111-1111-1111-1111-111111111111', 'active', '2027-06-01T00:00:00Z', 7);

create function pg_temp.seal(p_bundle jsonb) returns jsonb
language sql
immutable
as $$
  select (p_bundle - 'payload_hash')
    || jsonb_build_object(
      'payload_hash', sync.bundle_hash(p_bundle - 'payload_hash')
    );
$$;

create function pg_temp.make_bundle(
  p_event uuid,
  p_tx text,
  p_device uuid default '11111111-1111-1111-1111-111111111116',
  p_branch uuid default '11111111-1111-1111-1111-111111111112',
  p_epoch integer default 1,
  p_sequence bigint default 1,
  p_version integer default 2,
  p_tx_effect text default null,
  p_scope_branch uuid default null
) returns jsonb
language plpgsql
as $$
declare
  v_bundle jsonb;
begin
  v_bundle := jsonb_build_object(
    'schema_version', p_version,
    'event_id', p_event,
    'transaction_id', p_tx,
    'merchant_id', '11111111-1111-1111-1111-111111111111',
    'branch_id', p_branch,
    'device_id', p_device,
    'writer_epoch', p_epoch,
    'device_sequence', p_sequence,
    'action', 'sale.checkout',
    'effects', jsonb_build_object(
      'payments', '[]'::jsonb,
      'sale', jsonb_build_object(
        'id', coalesce(p_tx_effect, p_tx),
        'merchant_id', '11111111-1111-1111-1111-111111111111',
        'branch_id', coalesce(p_scope_branch, p_branch),
        'total_amount', 100
      ),
      'sale_items', '[]'::jsonb
    )
  );
  return pg_temp.seal(v_bundle);
end;
$$;

-- 1: Inserting staff enqueues a versioned user upsert for their branch.
insert into public.staff_members (id, merchant_id, branch_id, name, role)
values (
  '11111111-1111-1111-1111-111111111120',
  '11111111-1111-1111-1111-111111111111',
  '11111111-1111-1111-1111-111111111112',
  'موظف أ',
  'cashier'
);
select ok(
  exists (
    select 1 from sync.control_events
    where merchant_id = '11111111-1111-1111-1111-111111111111'
      and branch_id = '11111111-1111-1111-1111-111111111112'
      and entity_type = 'user'
      and entity_id = '11111111-1111-1111-1111-111111111120'
      and action = 'upsert'
      and payload ->> 'user_id' = '11111111-1111-1111-1111-111111111120'
      and payload ->> 'role' = 'cashier'
      and payload ->> 'is_active' = 'true'
      and payload -> 'branch_ids' = jsonb_build_array('11111111-1111-1111-1111-111111111112')
  ),
  'inserting staff enqueues a user upsert with branch and policy metadata'
);

-- 2: A membership row emits its own control event with the branch subset.
insert into public.staff_branch_memberships (staff_id, merchant_id, branch_id)
values (
  '11111111-1111-1111-1111-111111111120',
  '11111111-1111-1111-1111-111111111111',
  '11111111-1111-1111-1111-111111111112'
);
select ok(
  exists (
    select 1 from sync.control_events
    where merchant_id = '11111111-1111-1111-1111-111111111111'
      and branch_id = '11111111-1111-1111-1111-111111111112'
      and entity_type = 'user_membership'
      and entity_id = '11111111-1111-1111-1111-111111111120'
      and action = 'upsert'
      and payload ->> 'active' = 'true'
      and payload -> 'branch_ids' = jsonb_build_array('11111111-1111-1111-1111-111111111112')
  ),
  'a branch membership enqueues a membership upsert'
);

-- 3: Adding a second branch fans the membership event out to both branches.
insert into public.staff_branch_memberships (staff_id, merchant_id, branch_id)
values (
  '11111111-1111-1111-1111-111111111120',
  '11111111-1111-1111-1111-111111111111',
  '11111111-1111-1111-1111-111111111113'
);
select is(
  (select count(*) from sync.control_events
   where merchant_id = '11111111-1111-1111-1111-111111111111'
     and entity_type = 'user_membership'
     and entity_id = '11111111-1111-1111-1111-111111111120'
     and payload -> 'branch_ids' = jsonb_build_array(
       '11111111-1111-1111-1111-111111111112',
       '11111111-1111-1111-1111-111111111113'
     )),
  2::bigint,
  'a two-branch membership is delivered once per branch with the full subset'
);

-- 4-5: Disabling staff emits revocations on every branch with the disabled
-- timestamp and bumped role policy version.
update public.staff_members
set status = 'disabled',
    disabled_at = '2026-12-24T10:00:00Z',
    policy_version = 2
where id = '11111111-1111-1111-1111-111111111120';
select is(
  (select count(*) from sync.control_events
   where merchant_id = '11111111-1111-1111-1111-111111111111'
     and entity_type = 'user'
     and action = 'revocation'),
  2::bigint,
  'disabling staff enqueues a revocation for each branch'
);
select ok(
  exists (
    select 1 from sync.control_events
    where merchant_id = '11111111-1111-1111-1111-111111111111'
      and branch_id = '11111111-1111-1111-1111-111111111112'
      and entity_type = 'user'
      and entity_id = '11111111-1111-1111-1111-111111111120'
      and action = 'revocation'
      and payload ->> 'is_active' = 'false'
      and payload ->> 'status' = 'disabled'
      and payload -> 'disabled_at' <> 'null'::jsonb
      and (payload ->> 'policy_version')::integer = 2
      and payload ->> 'role' = 'cashier'
      and payload -> 'branch_ids' = jsonb_build_array(
        '11111111-1111-1111-1111-111111111112',
        '11111111-1111-1111-1111-111111111113'
      )
  ),
  'the revocation event carries is_active false, disabled_at and policy version'
);

-- 6-8: Role policy defaults bump the merchant policy version and fan out.
insert into public.role_policy_defaults (merchant_id, role, limits)
values (
  '11111111-1111-1111-1111-111111111111',
  'cashier',
  '{"max_discount": 10}'::jsonb
);
select is(
  (select policy_version from public.merchant_policy_state
   where merchant_id = '11111111-1111-1111-1111-111111111111'),
  2,
  'inserting a role policy default bumps the merchant policy version'
);
select is(
  (select count(*) from sync.control_events
   where merchant_id = '11111111-1111-1111-1111-111111111111'
     and entity_type = 'policy'
     and entity_id = 'cashier'
     and action = 'upsert'),
  2::bigint,
  'a role policy event is delivered to every branch'
);
select ok(
  exists (
    select 1 from sync.control_events
    where merchant_id = '11111111-1111-1111-1111-111111111111'
      and branch_id = '11111111-1111-1111-1111-111111111112'
      and entity_type = 'policy'
      and entity_id = 'cashier'
      and action = 'upsert'
      and (payload ->> 'policy_version')::integer = 2
      and payload ->> 'role' = 'cashier'
      and payload -> 'staff_id' = 'null'::jsonb
      and (payload -> 'limits' ->> 'max_discount')::integer = 10
  ),
  'the role policy event carries version, role, null staff_id and limits'
);

-- 9-10: Per-staff policy overrides bump the version and target the staff id.
insert into public.staff_policy_overrides (merchant_id, staff_id, limits)
values (
  '11111111-1111-1111-1111-111111111111',
  '11111111-1111-1111-1111-111111111120',
  '{"max_discount": 5}'::jsonb
);
select is(
  (select policy_version from public.merchant_policy_state
   where merchant_id = '11111111-1111-1111-1111-111111111111'),
  3,
  'a staff policy override bumps the merchant policy version again'
);
select ok(
  exists (
    select 1 from sync.control_events
    where merchant_id = '11111111-1111-1111-1111-111111111111'
      and branch_id = '11111111-1111-1111-1111-111111111112'
      and entity_type = 'policy'
      and entity_id = '11111111-1111-1111-1111-111111111120'
      and action = 'upsert'
      and (payload ->> 'policy_version')::integer = 3
      and payload ->> 'role' = 'cashier'
      and payload ->> 'staff_id' = '11111111-1111-1111-1111-111111111120'
      and (payload -> 'limits' ->> 'max_discount')::integer = 5
  ),
  'the staff policy event carries version 3, the staff id and its role'
);

-- 11-12: The complete control stream count per branch.
select is(
  (select count(*) from sync.control_events
   where merchant_id = '11111111-1111-1111-1111-111111111111'
     and branch_id = '11111111-1111-1111-1111-111111111112'),
  6::bigint,
  'branch 1 received all staff, membership and policy control events'
);
select is(
  (select count(*) from sync.control_events
   where merchant_id = '11111111-1111-1111-1111-111111111111'
     and branch_id = '11111111-1111-1111-1111-111111111113'),
  4::bigint,
  'branch 2 received only branch-2-scoped control events'
);

-- 13: Direct SQL refuses a membership whose branch belongs to another merchant.
select throws_ok(
  $$
    insert into public.staff_branch_memberships (staff_id, merchant_id, branch_id)
    values (
      '11111111-1111-1111-1111-111111111120',
      '11111111-1111-1111-1111-111111111111',
      '22222222-2222-2222-2222-222222222223'
    )
  $$,
  'P0001',
  'staff membership branch belongs to another merchant',
  'a membership cannot reference a branch of another merchant'
);

-- 14-16: Control pulls advance only the control cursor and replay the page.
create temp table control_page as
select sync.pull_delta(
  '11111111-1111-1111-1111-111111111111',
  '11111111-1111-1111-1111-111111111112',
  null,
  'control'
) as page;
select ok(
  (select page ->> 'scope' = 'control'
      and jsonb_array_length(page -> 'updates') = 6
      and page ->> 'next_cursor' is not null
   from control_page),
  'the control pull returns the six branch events and a cursor'
);
select ok(
  (select delta ->> 'scope' = 'control'
      and jsonb_array_length(delta -> 'updates') = 0
      and delta ->> 'next_cursor' = (select page ->> 'next_cursor' from control_page)
   from (
     select sync.pull_delta(
       '11111111-1111-1111-1111-111111111111',
       '11111111-1111-1111-1111-111111111112',
       (select page ->> 'next_cursor' from control_page),
       'control'
     ) as delta
   ) d),
  'a control pull from the saved cursor is empty and keeps the cursor'
);
select ok(
  (select delta ->> 'scope' = 'posting'
      and jsonb_array_length(delta -> 'updates') = 0
      and delta -> 'next_cursor' = 'null'::jsonb
   from (
     select sync.pull_delta(
       '11111111-1111-1111-1111-111111111111',
       '11111111-1111-1111-1111-111111111112'
     ) as delta
   ) d),
  'the default posting pull stays on the posting scope and sees no control rows'
);

-- 17-18: New RPCs are service-role only.
select ok(
  not has_function_privilege('anon', 'sync.push_recovery_bundle(jsonb)', 'EXECUTE')
  and not has_function_privilege('anon', 'public.get_device_sync_status(uuid)', 'EXECUTE')
  and not has_function_privilege('authenticated', 'sync.push_recovery_bundle(jsonb)', 'EXECUTE')
  and not has_function_privilege('authenticated', 'public.get_device_sync_status(uuid)', 'EXECUTE'),
  'anon and authenticated cannot execute recovery intake or device status'
);
select ok(
  has_function_privilege('service_role', 'sync.push_recovery_bundle(jsonb)', 'EXECUTE')
  and has_function_privilege('service_role', 'public.get_device_sync_status(uuid)', 'EXECUTE'),
  'service_role can execute recovery intake and device status'
);

-- 19-21: Device status reports writer epoch, subscription window and no
-- trusted sync reference before the first accepted bundle.
select ok(
  (select s ->> 'device_id' = '11111111-1111-1111-1111-111111111116'
      and s ->> 'device_status' = 'active'
      and s ->> 'device_role' = 'writer'
      and s ->> 'writer_id' = '11111111-1111-1111-1111-111111111114'
      and (s ->> 'writer_epoch')::integer = 1
      and s ->> 'writer_epoch_status' = 'active'
      and s ->> 'subscription_status' = 'active'
      and (s ->> 'policy_version')::integer = 3
   from (select public.get_device_sync_status(
     '11111111-1111-1111-1111-111111111116'
   ) as s) d),
  'active writer status carries device, epoch, subscription and policy version'
);
select ok(
  (select (s ->> 'recovery_allowed')::boolean = false
      and s ->> 'last_sync_at' is null
      and (s ->> 'last_sequence')::bigint = 0
      and s ->> 'server_time' is not null
   from (select public.get_device_sync_status(
     '11111111-1111-1111-1111-111111111116'
   ) as s) d),
  'an active writer reports no recovery flag and no trusted reference yet'
);
select ok(
  (select (s ->> 'valid_until')::timestamptz = '2027-06-01T00:00:00Z'::timestamptz
      and (s ->> 'offline_grace_until')::timestamptz = '2027-06-08T00:00:00Z'::timestamptz
   from (select public.get_device_sync_status(
     '11111111-1111-1111-1111-111111111116'
   ) as s) d),
  'status derives licence validity and the grace window from the subscription'
);

-- 22: A suspended subscription removes the grace window.
update public.subscriptions
set status = 'suspended'
where merchant_id = '11111111-1111-1111-1111-111111111111';
select ok(
  (select s ->> 'subscription_status' = 'suspended'
      and (s ->> 'offline_grace_until')::timestamptz = (s ->> 'valid_until')::timestamptz
   from (select public.get_device_sync_status(
     '11111111-1111-1111-1111-111111111116'
   ) as s) d),
  'a suspended subscription is reported without offline grace'
);
update public.subscriptions
set status = 'active'
where merchant_id = '11111111-1111-1111-1111-111111111111';

-- 23-24: Revoked devices and owner devices report distinct status.
select ok(
  (select s ->> 'device_status' = 'revoked'
      and (s ->> 'writer_epoch')::integer = 2
      and s ->> 'writer_epoch_status' = 'retired'
      and (s ->> 'recovery_allowed')::boolean = true
   from (select public.get_device_sync_status(
     '11111111-1111-1111-1111-111111111118'
   ) as s) d),
  'a revoked device with a retired epoch is routed to recovery'
);
select ok(
  (select s ->> 'device_role' = 'owner'
      and s -> 'writer_id' = 'null'::jsonb
      and (s ->> 'writer_epoch')::integer = 0
      and s ->> 'writer_epoch_status' = 'active'
      and (s ->> 'recovery_allowed')::boolean = false
   from (select public.get_device_sync_status(
     '11111111-1111-1111-1111-111111111119'
   ) as s) d),
  'an active owner reports epoch zero and no recovery flag'
);

-- 25-32: Accepted posting bundles move the trusted reference; duplicates do not
-- duplicate rows, and posting pulls never include control rows.
create temp table push_e1 as
select sync.push_bundle(pg_temp.make_bundle(
  '11111111-1111-1111-1111-111111111201', 'tx-e1',
  '11111111-1111-1111-1111-111111111116',
  '11111111-1111-1111-1111-111111111112', 1, 1
)) as res;
select ok(
  (select (res ->> 'ok')::boolean and not (res ->> 'duplicate')::boolean from push_e1),
  'a sealed v2 bundle is accepted with a fresh event identity'
);
select ok(
  (select last_sequence = 1
      and policy_version = 3
      and last_sync_at = (select received_at from sync.bundles
                          where event_id = '11111111-1111-1111-1111-111111111201')
   from sync.device_sync_refs
   where merchant_id = '11111111-1111-1111-1111-111111111111'
     and device_id = '11111111-1111-1111-1111-111111111116'),
  'an accepted bundle records trusted last_sync_at and last_sequence'
);
select is(
  sync.push_bundle(pg_temp.make_bundle(
    '11111111-1111-1111-1111-111111111201', 'tx-e1',
    '11111111-1111-1111-1111-111111111116',
    '11111111-1111-1111-1111-111111111112', 1, 1
  )) ->> 'duplicate',
  'true',
  'a retry of the same event id is acknowledged as a duplicate'
);
select is(
  (select count(*) from sync.bundles
   where event_id = '11111111-1111-1111-1111-111111111201'),
  1::bigint,
  'replaying an accepted event keeps a single bundle row'
);
select ok(
  (sync.push_bundle(pg_temp.make_bundle(
    '11111111-1111-1111-1111-111111111202', 'tx-e2',
    '11111111-1111-1111-1111-111111111116',
    '11111111-1111-1111-1111-111111111112', 1, 2
  )) ->> 'ok')::boolean,
  'a second bundle advances the device sequence'
);
select ok(
  (select last_sequence = 2
      and last_sync_at = (select received_at from sync.bundles
                          where event_id = '11111111-1111-1111-1111-111111111202')
   from sync.device_sync_refs
   where merchant_id = '11111111-1111-1111-1111-111111111111'
     and device_id = '11111111-1111-1111-1111-111111111116'),
  'the trusted reference tracks the newest accepted bundle'
);
select ok(
  (select (s ->> 'last_sequence')::bigint = 2
      and (s ->> 'last_sync_at')::timestamptz = (
        select last_sync_at from sync.device_sync_refs
        where merchant_id = '11111111-1111-1111-1111-111111111111'
          and device_id = '11111111-1111-1111-1111-111111111116'
      )
   from (select public.get_device_sync_status(
     '11111111-1111-1111-1111-111111111116'
   ) as s) d),
  'device status exposes the trusted last-sync reference'
);
select ok(
  (select delta ->> 'scope' = 'posting'
      and jsonb_array_length(delta -> 'updates') = 2
      and not exists (
        select 1 from jsonb_array_elements(delta -> 'updates') u
        where u ->> 'entity_type' in ('user', 'user_membership', 'policy')
      )
   from (
     select sync.pull_delta(
       '11111111-1111-1111-1111-111111111111',
       '11111111-1111-1111-1111-111111111112',
       null,
       'posting'
     ) as delta
   ) d),
  'the posting pull delivers bundles only and never mixes control events'
);

-- 33-34: An active writer cannot use recovery intake.
select is(
  sync.push_recovery_bundle(pg_temp.make_bundle(
    '11111111-1111-1111-1111-111111111203', 'tx-ra',
    '11111111-1111-1111-1111-111111111116',
    '11111111-1111-1111-1111-111111111112', 1, 3
  )) ->> 'error_code',
  'recovery_not_allowed',
  'an active writer with an active epoch must use the normal push path'
);
select ok(
  exists (
    select 1 from sync.push_rejections
    where event_id = '11111111-1111-1111-1111-111111111203'
      and reason = 'recovery_not_allowed'
  )
  and (select last_sequence = 2 from sync.device_sync_refs
       where merchant_id = '11111111-1111-1111-1111-111111111111'
         and device_id = '11111111-1111-1111-1111-111111111116')
  and not exists (
    select 1 from sync.recovery_bundles
    where event_id = '11111111-1111-1111-1111-111111111203'
  ),
  'a refused recovery is recorded and leaves live state untouched'
);

-- 35-38: A revoked device with a retired epoch is quarantined as recovery
-- evidence without touching live bundles, device sequences or the live cursor.
create temp table rec_r1 as
select sync.push_recovery_bundle(pg_temp.make_bundle(
  '11111111-1111-1111-1111-111111111204', 'tx-r1',
  '11111111-1111-1111-1111-111111111118',
  '11111111-1111-1111-1111-111111111112', 2, 1
)) as res;
select ok(
  (select (res ->> 'ok')::boolean
      and not (res ->> 'duplicate')::boolean
      and (res ->> 'quarantine')::boolean
      and res ->> 'payload_hash' is not null
   from rec_r1),
  'a revoked device with a retired epoch is accepted as quarantine recovery'
);
select ok(
  exists (
    select 1 from sync.recovery_bundles
    where event_id = '11111111-1111-1111-1111-111111111204'
      and device_id = '11111111-1111-1111-1111-111111111118'
      and writer_epoch = 2
      and sequence = 1
      and transaction_id = 'tx-r1'
      and action = 'sale.checkout'
  )
  and not exists (
    select 1 from sync.bundles
    where event_id = '11111111-1111-1111-1111-111111111204'
  ),
  'recovery evidence is stored in quarantine and never inserted as a live bundle'
);
select ok(
  (select last_sequence = 0
      and policy_version = 3
      and last_sync_at = (
        select received_at from sync.recovery_bundles
        where event_id = '11111111-1111-1111-1111-111111111204'
      )
   from sync.device_sync_refs
   where merchant_id = '11111111-1111-1111-1111-111111111111'
     and device_id = '11111111-1111-1111-1111-111111111118'),
  'recovery updates the trusted last sync time without advancing live sequence'
);
select ok(
  not exists (
    select 1 from sync.device_sequences
    where merchant_id = '11111111-1111-1111-1111-111111111111'
      and device_id = '11111111-1111-1111-1111-111111111118'
      and writer_epoch = 2
  ),
  'recovery intake never creates a live writer sequence fence'
);

-- 39-40: Recovery retries are idempotent by event identity.
select is(
  sync.push_recovery_bundle(pg_temp.make_bundle(
    '11111111-1111-1111-1111-111111111204', 'tx-r1',
    '11111111-1111-1111-1111-111111111118',
    '11111111-1111-1111-1111-111111111112', 2, 1
  )) ->> 'duplicate',
  'true',
  'a retried recovery event is acknowledged as a duplicate'
);
select is(
  (select count(*) from sync.recovery_bundles
   where event_id = '11111111-1111-1111-1111-111111111204'),
  1::bigint,
  'a retried recovery event keeps one quarantine row'
);

-- 41-48: Mutated or malformed recovery evidence is refused with evidence.
select ok(
  (sync.push_recovery_bundle(pg_temp.seal(jsonb_set(
    pg_temp.make_bundle(
      '11111111-1111-1111-1111-111111111204', 'tx-r1',
      '11111111-1111-1111-1111-111111111118',
      '11111111-1111-1111-1111-111111111112', 2, 1
    ),
    '{effects,sale,total_amount}',
    '101'::jsonb
  ))) ->> 'error_code') = 'event_identity_conflict'
  and (
    select payload #>> '{effects,sale,total_amount}'
    from sync.recovery_bundles
    where event_id = '11111111-1111-1111-1111-111111111204'
  ) = '100',
  'a re-sealed mutation of a recovered event is refused and original evidence stays'
);
select is(
  sync.push_recovery_bundle(
    pg_temp.make_bundle(
      '11111111-1111-1111-1111-111111111205', 'tx-rb',
      '11111111-1111-1111-1111-111111111118',
      '11111111-1111-1111-1111-111111111112', 2, 2
    ) || '{"payload_hash":"forged"}'::jsonb
  ) ->> 'error_code',
  'payload_hash_mismatch',
  'a recovery bundle with a forged payload hash is refused'
);
select is(
  sync.push_recovery_bundle(pg_temp.make_bundle(
    '11111111-1111-1111-1111-111111111206', 'tx-rx',
    '11111111-1111-1111-1111-111111111118',
    '11111111-1111-1111-1111-111111111112', 2, 3,
    p_tx_effect => 'another-transaction'
  )) ->> 'error_code',
  'transaction_mismatch',
  'a recovery bundle whose sale effect disagrees with the transaction is refused'
);
select is(
  sync.push_recovery_bundle(pg_temp.make_bundle(
    '11111111-1111-1111-1111-111111111207', 'tx-rs',
    '11111111-1111-1111-1111-111111111118',
    '11111111-1111-1111-1111-111111111112', 2, 4,
    p_scope_branch => '11111111-1111-1111-1111-111111111113'
  )) ->> 'error_code',
  'scope_mismatch',
  'a recovery bundle with a foreign branch effect is refused'
);
select is(
  sync.push_recovery_bundle(pg_temp.make_bundle(
    '11111111-1111-1111-1111-111111111208', 'tx-rv',
    '11111111-1111-1111-1111-111111111118',
    '11111111-1111-1111-1111-111111111112', 2, 5,
    p_version => 3
  )) ->> 'error_code',
  'unsupported_schema_version',
  'a recovery bundle with an unsupported schema version is refused'
);
select is(
  sync.push_recovery_bundle(pg_temp.make_bundle(
    '11111111-1111-1111-1111-111111111209', null,
    '11111111-1111-1111-1111-111111111118',
    '11111111-1111-1111-1111-111111111112', 2, 6
  )) ->> 'error_code',
  'identity_incomplete',
  'a recovery bundle missing its transaction identity is refused'
);
select is(
  sync.push_recovery_bundle(pg_temp.make_bundle(
    '11111111-1111-1111-1111-111111111210', 'tx-rd',
    '11111111-1111-1111-1111-111111111117',
    '11111111-1111-1111-1111-111111111112', 1, 3
  )) ->> 'error_code',
  'writer_scope_invalid',
  'a recovery bundle whose device belongs to another branch is refused'
);
select is(
  sync.push_recovery_bundle(pg_temp.make_bundle(
    '11111111-1111-1111-1111-111111111201', 'tx-reuse',
    '11111111-1111-1111-1111-111111111118',
    '11111111-1111-1111-1111-111111111112', 2, 7
  )) ->> 'error_code',
  'event_identity_conflict',
  'a recovery bundle cannot reuse an accepted live event identity'
);

select * from finish();
rollback;
