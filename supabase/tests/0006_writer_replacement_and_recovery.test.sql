-- pgTAP tests for A4 writer replacement hardening, branch watermarks, and
-- one-time quarantine recovery imports. Run with: supabase test db.

begin;
select plan(20);

create extension if not exists pgtap with schema extensions;

insert into public.merchants (id, code, business_name, business_preset)
values
  ('31111111-1111-1111-1111-111111111111', 'MER-A4-A', 'متجر استبدال أ', 'general_trade'),
  ('41111111-1111-1111-1111-111111111111', 'MER-A4-B', 'متجر استبدال ب', 'general_trade');

insert into public.branches (id, merchant_id, code, name)
values
  ('31111111-1111-1111-1111-111111111112', '31111111-1111-1111-1111-111111111111', 'B1', 'فرع 1'),
  ('31111111-1111-1111-1111-111111111113', '31111111-1111-1111-1111-111111111111', 'B2', 'فرع 2'),
  ('41111111-1111-1111-1111-111111111112', '41111111-1111-1111-1111-111111111111', 'BX', 'فرع ب');

insert into public.writer_identities (id, merchant_id, branch_id)
values
  ('31111111-1111-1111-1111-111111111114', '31111111-1111-1111-1111-111111111111', '31111111-1111-1111-1111-111111111112'),
  ('31111111-1111-1111-1111-111111111115', '31111111-1111-1111-1111-111111111111', '31111111-1111-1111-1111-111111111113');

insert into public.devices (
  id, merchant_id, branch_id, fingerprint, device_name, platform, writer_id, role, status
) values
  ('31111111-1111-1111-1111-111111111116', '31111111-1111-1111-1111-111111111111', '31111111-1111-1111-1111-111111111112', 'fp-a4-1', 'جهاز 1', 'windows', '31111111-1111-1111-1111-111111111114', 'writer', 'active'),
  ('31111111-1111-1111-1111-111111111117', '31111111-1111-1111-1111-111111111111', '31111111-1111-1111-1111-111111111113', 'fp-a4-2', 'جهاز 2', 'android', '31111111-1111-1111-1111-111111111115', 'writer', 'active');

insert into sync.writer_epochs (merchant_id, branch_id, device_id, epoch, status)
values
  ('31111111-1111-1111-1111-111111111111', '31111111-1111-1111-1111-111111111112', '31111111-1111-1111-1111-111111111116', 1, 'active'),
  ('31111111-1111-1111-1111-111111111111', '31111111-1111-1111-1111-111111111113', '31111111-1111-1111-1111-111111111117', 1, 'active');

create function pg_temp.seal(p_bundle jsonb) returns jsonb
language sql
immutable
as $$
  select (p_bundle - 'payload_hash')
    || jsonb_build_object('payload_hash', sync.bundle_hash(p_bundle - 'payload_hash'));
$$;

create function pg_temp.make_bundle(
  p_event uuid,
  p_tx text,
  p_device uuid,
  p_branch uuid,
  p_epoch integer,
  p_sequence bigint,
  p_action text default 'sale.checkout',
  p_shift_states jsonb default null
) returns jsonb
language plpgsql
as $$
declare
  v_bundle jsonb;
begin
  v_bundle := jsonb_build_object(
    'schema_version', 2,
    'event_id', p_event,
    'transaction_id', p_tx,
    'merchant_id', '31111111-1111-1111-1111-111111111111',
    'branch_id', p_branch,
    'device_id', p_device,
    'writer_epoch', p_epoch,
    'device_sequence', p_sequence,
    'action', p_action,
    'effects', jsonb_build_object(
      'sale', jsonb_build_object(
        'id', p_tx,
        'merchant_id', '31111111-1111-1111-1111-111111111111',
        'branch_id', p_branch,
        'total_amount', 250
      )
    )
  );
  if p_shift_states is not null then
    v_bundle := v_bundle || jsonb_build_object('shift_states', p_shift_states);
  end if;
  return pg_temp.seal(v_bundle);
end;
$$;

-- Seed an open shift on B1.
select is(
  sync.push_bundle(pg_temp.make_bundle(
    '31111111-1111-1111-1111-111111111201',
    'tx-shift-open',
    '31111111-1111-1111-1111-111111111116',
    '31111111-1111-1111-1111-111111111112',
    1,
    1,
    'shift.open',
    '["open"]'::jsonb
  )) ->> 'ok',
  'true',
  'pushing shift.open succeeds'
);

-- 2: Planned replacement refuses while shift is open.
select throws_ok(
  $$select sync.replace_branch_writer(
    '31111111-1111-1111-1111-111111111111',
    '31111111-1111-1111-1111-111111111112',
    '31111111-1111-1111-1111-111111111116',
    'fp-a4-1-new', 'جهاز بديل', 'windows', false, 'planned swap', 'ops@admin', 1
  )$$,
  'close the branch shift before replacing the writer',
  'planned replacement refuses while a branch shift is open'
);

-- Close the shift and pull posting delta so read_pointers is drained.
select is(
  sync.push_bundle(pg_temp.make_bundle(
    '31111111-1111-1111-1111-111111111202',
    'tx-shift-close',
    '31111111-1111-1111-1111-111111111116',
    '31111111-1111-1111-1111-111111111112',
    1,
    2,
    'shift.close',
    '["closed"]'::jsonb
  )) ->> 'ok',
  'true',
  'pushing shift.close succeeds'
);
select ok(
  sync.pull_delta(
    '31111111-1111-1111-1111-111111111111',
    '31111111-1111-1111-1111-111111111112',
    null,
    'posting'
  ) ->> 'next_cursor' is not null,
  'draining posting delta advances read pointer'
);

-- 5: Planned replacement refuses when expected final sequence mismatches.
select throws_ok(
  $$select sync.replace_branch_writer(
    '31111111-1111-1111-1111-111111111111',
    '31111111-1111-1111-1111-111111111112',
    '31111111-1111-1111-1111-111111111116',
    'fp-a4-1-new', 'جهاز بديل', 'windows', false, 'planned swap', 'ops@admin', 99
  )$$,
  'final device sequence does not match server acknowledgement',
  'planned replacement refuses mismatched final sequence'
);

-- 6: Planned replacement succeeds once closed & drained and bumps epoch to 2.
create temp table planned_swap as
select sync.replace_branch_writer(
  '31111111-1111-1111-1111-111111111111',
  '31111111-1111-1111-1111-111111111112',
  '31111111-1111-1111-1111-111111111116',
  'fp-a4-1-new', 'جهاز بديل', 'windows', false, 'planned swap', 'ops@admin', 2
) as result;

select is(
  (select (result ->> 'writer_epoch')::integer from planned_swap),
  2,
  'planned replacement increments branch writer epoch monotonically'
);
select is(
  (select (result ->> 'last_acked_sequence')::bigint from planned_swap),
  2::bigint,
  'planned replacement records last acknowledged sequence'
);
select is(
  (select status from public.devices where id = '31111111-1111-1111-1111-111111111116'),
  'replaced',
  'old device is marked replaced'
);
select ok(
  exists (
    select 1 from sync.writer_replacement_events
    where merchant_id = '31111111-1111-1111-1111-111111111111'
      and branch_id = '31111111-1111-1111-1111-111111111112'
      and retired_device_id = '31111111-1111-1111-1111-111111111116'
      and retired_epoch = 1
      and new_epoch = 2
      and mode = 'planned'
      and last_acked_sequence = 2
      and actor = 'ops@admin'
  ),
  'planned replacement writes an audit record'
);

-- 10: Emergency replacement requires a reason.
select throws_ok(
  $$select sync.replace_branch_writer(
    '31111111-1111-1111-1111-111111111111',
    '31111111-1111-1111-1111-111111111113',
    '31111111-1111-1111-1111-111111111117',
    'fp-a4-2-emg', 'طوارئ', 'android', true, '   ', 'ops@admin'
  )$$,
  'emergency replacement requires a reason',
  'emergency replacement requires a non-empty reason'
);

-- 11: Emergency replacement succeeds and increments B2 epoch to 2.
create temp table emergency_swap as
select sync.replace_branch_writer(
  '31111111-1111-1111-1111-111111111111',
  '31111111-1111-1111-1111-111111111113',
  '31111111-1111-1111-1111-111111111117',
  'fp-a4-2-emg', 'طوارئ', 'android', true, 'جهاز مفقود', 'ops@admin'
) as result;
select is(
  (select (result ->> 'writer_epoch')::integer from emergency_swap),
  2,
  'emergency replacement increments epoch monotonically'
);

-- 12-13: Retired old device is refused live push and accepted in quarantine.
select is(
  sync.push_bundle(pg_temp.make_bundle(
    '31111111-1111-1111-1111-111111111203',
    'tx-retired-live',
    '31111111-1111-1111-1111-111111111116',
    '31111111-1111-1111-1111-111111111112',
    1,
    3
  )) ->> 'error_code',
  'writer_scope_invalid',
  'retired device cannot push live bundles'
);
select is(
  sync.push_recovery_bundle(pg_temp.make_bundle(
    '31111111-1111-1111-1111-111111111203',
    'tx-retired-quarantine',
    '31111111-1111-1111-1111-111111111116',
    '31111111-1111-1111-1111-111111111112',
    1,
    3
  )) ->> 'quarantine',
  'true',
  'retired device bundle is quarantined via recovery intake'
);

-- 14-17: One-time approved recovery import with provenance & cross-tenant block.
select throws_ok(
  $$select sync.import_recovery_bundle(
    '31111111-1111-1111-1111-111111111111',
    '31111111-1111-1111-1111-111111111112',
    '31111111-1111-1111-1111-111111111203',
    'ops@admin', ''
  )$$,
  'recovery import reason is required',
  'recovery import requires a reason'
);
select is(
  sync.import_recovery_bundle(
    '41111111-1111-1111-1111-111111111111',
    '41111111-1111-1111-1111-111111111112',
    '31111111-1111-1111-1111-111111111203',
    'ops@admin', 'attempt cross tenant'
  ) ->> 'error_code',
  'not_found',
  'foreign merchant cannot import another merchant recovery bundle'
);
select is(
  sync.import_recovery_bundle(
    '31111111-1111-1111-1111-111111111111',
    '31111111-1111-1111-1111-111111111112',
    '31111111-1111-1111-1111-111111111203',
    'owner@merchant', 'تعويض بيع متأخر'
  ) ->> 'ok',
  'true',
  'approved recovery bundle imports once with provenance'
);
select is(
  sync.import_recovery_bundle(
    '31111111-1111-1111-1111-111111111111',
    '31111111-1111-1111-1111-111111111112',
    '31111111-1111-1111-1111-111111111203',
    'owner@merchant', 'duplicate attempt'
  ) ->> 'error_code',
  'already_imported',
  'duplicate recovery import is refused'
);

-- 18: Branch watermark reports accurate device and branch sequence state.
select is(
  (sync.get_branch_watermark(
    '31111111-1111-1111-1111-111111111111',
    '31111111-1111-1111-1111-111111111112',
    '31111111-1111-1111-1111-111111111116'
  ) ->> 'branch_last_sequence')::bigint,
  2::bigint,
  'branch watermark reflects last accepted branch sequence'
);

-- 19-20: RLS blocks authenticated client role from reading A4 audit tables.
set local role authenticated;
select throws_ok(
  'select * from sync.writer_replacement_events',
  '42501',
  null,
  'authenticated role cannot read writer_replacement_events'
);
select throws_ok(
  'select * from sync.recovery_imports',
  '42501',
  null,
  'authenticated role cannot read recovery_imports'
);
reset role;

select * from finish();
rollback;
