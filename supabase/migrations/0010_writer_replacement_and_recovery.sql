-- 0010: Writer replacement hardening, branch watermarks, and quarantine
-- recovery imports (Milestone A4).
--
-- Forward-only migration. Does not alter 0001-0009.
--
-- * Records every planned and emergency writer replacement with the retired
--   writer/epoch, the last acknowledged sequence/time, actor and reason.
-- * Fixes owner.replace_writer so it locks the branch row, retires old
--   identities before inserting replacements (matching 0008 unique indexes),
--   and allocates a monotonic branch-scoped writer_epoch instead of 1.
-- * Adds sync.get_branch_watermark for cloud restore reconciliation before a
--   restored cloud-linked branch may resume posting.
-- * Tracks one-time approved imports of quarantined recovery bundles with
--   original provenance and emits a control event for audit visibility.

create table sync.writer_replacement_events (
  id uuid primary key default gen_random_uuid(),
  merchant_id uuid not null,
  branch_id uuid not null,
  retired_device_id uuid not null,
  retired_writer_id uuid,
  retired_epoch integer not null,
  replacement_device_id uuid,
  replacement_writer_id uuid,
  new_epoch integer,
  mode text not null check (mode in ('planned', 'emergency')),
  last_acked_sequence bigint not null default 0,
  last_acked_at timestamptz,
  reason text not null,
  actor text not null,
  created_at timestamptz not null default now()
);

create index writer_replacement_events_scope
  on sync.writer_replacement_events (merchant_id, branch_id, created_at desc);

create table sync.recovery_imports (
  id uuid primary key default gen_random_uuid(),
  merchant_id uuid not null,
  branch_id uuid not null,
  recovery_event_id uuid not null,
  source_device_id uuid not null,
  source_epoch integer not null,
  original_transaction_id text not null,
  compensating_event_id uuid not null default gen_random_uuid(),
  approved_by text not null,
  reason text not null,
  imported_at timestamptz not null default now(),
  unique (merchant_id, recovery_event_id)
);

create index recovery_imports_scope
  on sync.recovery_imports (merchant_id, branch_id, imported_at desc);

-- Read open shift markers defensively for both object and string array items.
create or replace function sync.pull_shifts(p_merchant uuid, p_branch uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  return coalesce((
    select jsonb_agg(
      case
        when jsonb_typeof(x) = 'object' then x ->> 'status'
        else x #>> '{}'
      end
    )
    from (
      select b.payload -> 'shift_states' as states
      from sync.bundles b
      where b.merchant_id = p_merchant
        and b.branch_id = p_branch
        and b.action in ('shift.open', 'shift.close')
      order by b.delivery_position desc
      limit 1
    ) latest,
    jsonb_array_elements(coalesce(latest.states, '[]'::jsonb)) x
  ), '[]'::jsonb);
end;
$$;

-- Hardened branch-serialized writer replacement (planned or emergency).
create or replace function sync.replace_branch_writer(
  p_merchant uuid,
  p_branch uuid,
  p_old_device uuid,
  p_new_fingerprint text,
  p_new_device_name text,
  p_new_platform text,
  p_emergency boolean default false,
  p_reason text default null,
  p_actor text default 'system',
  p_expected_final_sequence bigint default null
) returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_branch public.branches;
  v_old_device public.devices;
  v_old_epoch integer;
  v_last_acked_sequence bigint := 0;
  v_last_acked_at timestamptz;
  v_open_shifts integer := 0;
  v_pending_bundles bigint := 0;
  v_reason text := nullif(pg_catalog.btrim(coalesce(p_reason, '')), '');
  v_actor text := coalesce(nullif(pg_catalog.btrim(coalesce(p_actor, '')), ''), 'system');
  v_mode text := case when p_emergency then 'emergency' else 'planned' end;
  v_next_epoch integer;
  v_new_writer uuid;
  v_new_device public.devices;
  v_replacement_id uuid;
begin
  if p_emergency and v_reason is null then
    raise exception 'emergency replacement requires a reason';
  end if;
  if nullif(pg_catalog.btrim(coalesce(p_new_fingerprint, '')), '') is null
     or nullif(pg_catalog.btrim(coalesce(p_new_device_name, '')), '') is null
     or nullif(pg_catalog.btrim(coalesce(p_new_platform, '')), '') is null then
    raise exception 'replacement device identity is incomplete';
  end if;
  if v_reason is null then
    v_reason := 'planned replacement';
  end if;

  -- Serialize writer replacement with activation and epoch transitions.
  select * into v_branch
  from public.branches
  where id = p_branch and merchant_id = p_merchant
  for update;
  if not found then
    raise exception 'branch not found for merchant';
  end if;

  select * into v_old_device
  from public.devices
  where id = p_old_device
    and merchant_id = p_merchant
    and branch_id = p_branch
    and role = 'writer'
    and status = 'active'
  for update;
  if not found then
    raise exception 'old device is not the active writer for this branch';
  end if;

  select max(epoch) into v_old_epoch
  from sync.writer_epochs
  where merchant_id = p_merchant
    and branch_id = p_branch
    and device_id = p_old_device;
  v_old_epoch := coalesce(v_old_epoch, 0);

  select
    greatest(
      coalesce((
        select r.last_sequence
        from sync.device_sync_refs r
        where r.merchant_id = p_merchant and r.device_id = p_old_device
      ), 0),
      coalesce((
        select max(b.sequence)
        from sync.bundles b
        where b.merchant_id = p_merchant
          and b.branch_id = p_branch
          and b.device_id = p_old_device
      ), 0)
    ),
    greatest(
      (
        select r.last_sync_at
        from sync.device_sync_refs r
        where r.merchant_id = p_merchant and r.device_id = p_old_device
      ),
      (
        select max(b.received_at)
        from sync.bundles b
        where b.merchant_id = p_merchant
          and b.branch_id = p_branch
          and b.device_id = p_old_device
      )
    )
  into v_last_acked_sequence, v_last_acked_at;

  if not p_emergency then
    select count(*) into v_open_shifts
    from jsonb_array_elements_text(
      coalesce(sync.pull_shifts(p_merchant, p_branch), '[]'::jsonb)
    ) s
    where s = 'open';
    if v_open_shifts > 0 then
      raise exception 'close the branch shift before replacing the writer';
    end if;

    if p_expected_final_sequence is not null
       and p_expected_final_sequence <> v_last_acked_sequence then
      raise exception 'final device sequence does not match server acknowledgement';
    end if;

    select count(*) into v_pending_bundles
    from sync.bundles b
    where b.merchant_id = p_merchant
      and b.branch_id = p_branch
      and b.device_id = p_old_device
      and b.sequence > coalesce((
        select rp.last_sequence
        from sync.read_pointers rp
        where rp.merchant_id = p_merchant and rp.branch_id = p_branch
      ), 0);
    if v_pending_bundles > 0 then
      raise exception 'drain the pending outbox before replacing the writer';
    end if;
  end if;

  -- Retire old epoch, device, and writer identity before creating replacements
  -- so the single-active-writer unique indexes from 0008 stay satisfied.
  update sync.writer_epochs
  set status = 'retired',
      retired_at = pg_catalog.now(),
      retired_reason = v_mode || '_replacement'
  where merchant_id = p_merchant
    and branch_id = p_branch
    and device_id = p_old_device
    and status = 'active';

  update public.devices
  set status = 'replaced',
      retired_at = pg_catalog.now(),
      retired_reason = v_mode || '_replacement'
  where id = p_old_device and merchant_id = p_merchant;

  update public.writer_identities
  set status = 'retired',
      retired_at = pg_catalog.now(),
      retired_reason = v_mode || '_replacement'
  where id = v_old_device.writer_id
    and merchant_id = p_merchant
    and branch_id = p_branch
    and status = 'active';

  v_next_epoch := greatest(
    v_branch.writer_epoch,
    coalesce((
      select max(epoch)
      from sync.writer_epochs
      where merchant_id = p_merchant and branch_id = p_branch
    ), 0)
  ) + 1;

  insert into public.writer_identities (merchant_id, branch_id, status)
  values (p_merchant, p_branch, 'active')
  returning id into v_new_writer;

  insert into public.devices (
    merchant_id, branch_id, fingerprint, device_name, platform,
    writer_id, role, status
  ) values (
    p_merchant, p_branch, pg_catalog.btrim(p_new_fingerprint),
    pg_catalog.btrim(p_new_device_name), pg_catalog.btrim(p_new_platform),
    v_new_writer, 'writer', 'active'
  )
  returning * into v_new_device;

  update public.devices
  set replaced_by_device_id = v_new_device.id
  where id = p_old_device and merchant_id = p_merchant;

  update public.writer_identities
  set replaced_by_writer_id = v_new_writer
  where id = v_old_device.writer_id and merchant_id = p_merchant;

  update public.branches
  set writer_epoch = v_next_epoch
  where id = p_branch and merchant_id = p_merchant;

  insert into sync.writer_epochs (
    merchant_id, branch_id, device_id, epoch, status
  ) values (
    p_merchant, p_branch, v_new_device.id, v_next_epoch, 'active'
  );

  insert into sync.writer_replacement_events (
    merchant_id, branch_id, retired_device_id, retired_writer_id,
    retired_epoch, replacement_device_id, replacement_writer_id, new_epoch,
    mode, last_acked_sequence, last_acked_at, reason, actor
  ) values (
    p_merchant, p_branch, p_old_device, v_old_device.writer_id,
    v_old_epoch, v_new_device.id, v_new_writer, v_next_epoch,
    v_mode, v_last_acked_sequence, v_last_acked_at, v_reason, v_actor
  )
  returning id into v_replacement_id;

  return jsonb_build_object(
    'device_id', v_new_device.id,
    'writer_id', v_new_writer,
    'writer_epoch', v_next_epoch,
    'retired_device', p_old_device,
    'retired_epoch', v_old_epoch,
    'last_acked_sequence', v_last_acked_sequence,
    'last_acked_at', v_last_acked_at,
    'emergency', p_emergency,
    'mode', v_mode,
    'reason', v_reason,
    'replacement_event_id', v_replacement_id
  );
end;
$$;

-- Keep legacy owner.replace_writer signature backed by the hardened helper.
create or replace function owner.replace_writer(
  p_merchant uuid,
  p_branch uuid,
  p_old_device uuid,
  p_new_fingerprint text,
  p_new_device_name text,
  p_new_platform text,
  p_emergency boolean default false
) returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_caller uuid;
  v_result jsonb;
begin
  select d.merchant_id into v_caller
    from public.devices d
    where d.id = (nullif(pg_catalog.current_setting('request.jwt.claims', true)::jsonb ->> 'device_id', '')::uuid)
      and d.status = 'active'
      and d.role = 'owner';
  if v_caller is null or v_caller <> p_merchant then
    raise exception 'an active owner device is required';
  end if;

  v_result := sync.replace_branch_writer(
    p_merchant => p_merchant,
    p_branch => p_branch,
    p_old_device => p_old_device,
    p_new_fingerprint => p_new_fingerprint,
    p_new_device_name => p_new_device_name,
    p_new_platform => p_new_platform,
    p_emergency => p_emergency,
    p_reason => case
      when p_emergency then 'emergency replacement'
      else 'planned replacement'
    end,
    p_actor => 'owner.replace_writer',
    p_expected_final_sequence => null
  );

  update public.devices
  set retired_reason = case
    when p_emergency then 'owner_emergency_replacement'
    else 'owner_replacement'
  end
  where id = p_old_device and merchant_id = p_merchant;

  update public.writer_identities
  set retired_reason = case
    when p_emergency then 'owner_emergency_replacement'
    else 'owner_replacement'
  end
  where replaced_by_writer_id = (v_result ->> 'writer_id')::uuid
    and merchant_id = p_merchant;

  return v_result;
end;
$$;

-- Authoritative branch & device watermark for restore reconciliation.
create or replace function sync.get_branch_watermark(
  p_merchant uuid,
  p_branch uuid,
  p_device uuid
) returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_device public.devices;
  v_epoch integer;
  v_epoch_status text;
  v_ref sync.device_sync_refs;
  v_branch_last_seq bigint := 0;
  v_branch_last_event uuid;
  v_branch_last_received timestamptz;
  v_policy integer := 1;
begin
  select * into v_device
  from public.devices
  where id = p_device
    and merchant_id = p_merchant
    and branch_id = p_branch;
  if not found then
    raise exception 'device does not belong to this branch';
  end if;

  if v_device.role = 'writer' then
    select epoch, status into v_epoch, v_epoch_status
    from sync.writer_epochs
    where merchant_id = p_merchant
      and branch_id = p_branch
      and device_id = p_device
    order by epoch desc
    limit 1;
  else
    v_epoch := 0;
    v_epoch_status := 'active';
  end if;

  select * into v_ref
  from sync.device_sync_refs
  where merchant_id = p_merchant and device_id = p_device;

  select b.sequence, b.event_id, b.received_at
  into v_branch_last_seq, v_branch_last_event, v_branch_last_received
  from sync.bundles b
  where b.merchant_id = p_merchant and b.branch_id = p_branch
  order by b.delivery_position desc
  limit 1;

  select policy_version into v_policy
  from public.merchant_policy_state
  where merchant_id = p_merchant;

  return jsonb_build_object(
    'merchant_id', v_device.merchant_id,
    'branch_id', v_device.branch_id,
    'device_id', v_device.id,
    'device_role', v_device.role,
    'device_status', v_device.status,
    'writer_id', v_device.writer_id,
    'writer_epoch', coalesce(v_epoch, 0),
    'writer_epoch_status', coalesce(v_epoch_status, 'missing'),
    'server_last_sequence', coalesce(v_ref.last_sequence, 0),
    'server_last_sync_at', v_ref.last_sync_at,
    'branch_last_sequence', coalesce(v_branch_last_seq, 0),
    'branch_last_event_id', v_branch_last_event,
    'branch_last_received_at', v_branch_last_received,
    'policy_version', coalesce(v_policy, 1),
    'server_time', pg_catalog.now()
  );
end;
$$;

-- Operator view of quarantined recovery bundles with import status.
create or replace function sync.list_recovery_bundles(
  p_merchant uuid,
  p_branch uuid default null
) returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(jsonb_agg(row_json order by received_at desc), '[]'::jsonb)
  from (
    select
      rb.received_at,
      jsonb_build_object(
        'event_id', rb.event_id,
        'merchant_id', rb.merchant_id,
        'branch_id', rb.branch_id,
        'device_id', rb.device_id,
        'writer_epoch', rb.writer_epoch,
        'sequence', rb.sequence,
        'transaction_id', rb.transaction_id,
        'action', rb.action,
        'payload_hash', rb.payload_hash,
        'reason', rb.reason,
        'received_at', rb.received_at,
        'imported', ri.id is not null,
        'compensating_event_id', ri.compensating_event_id,
        'approved_by', ri.approved_by,
        'import_reason', ri.reason,
        'imported_at', ri.imported_at
      ) as row_json
    from sync.recovery_bundles rb
    left join sync.recovery_imports ri
      on ri.merchant_id = rb.merchant_id
     and ri.recovery_event_id = rb.event_id
    where rb.merchant_id = p_merchant
      and (p_branch is null or rb.branch_id = p_branch)
  ) items;
$$;

-- Explicit, one-time approved import of a quarantined bundle as a compensating
-- record retaining original provenance.
create or replace function sync.import_recovery_bundle(
  p_merchant uuid,
  p_branch uuid,
  p_recovery_event_id uuid,
  p_actor text,
  p_reason text
) returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_actor text := nullif(pg_catalog.btrim(coalesce(p_actor, '')), '');
  v_reason text := nullif(pg_catalog.btrim(coalesce(p_reason, '')), '');
  v_bundle sync.recovery_bundles;
  v_existing sync.recovery_imports;
  v_import sync.recovery_imports;
begin
  if v_actor is null then
    raise exception 'recovery import actor is required';
  end if;
  if v_reason is null then
    raise exception 'recovery import reason is required';
  end if;

  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended(
      concat_ws(':', p_merchant, p_recovery_event_id, 'recovery_import'), 0
    )
  );

  select * into v_bundle
  from sync.recovery_bundles
  where merchant_id = p_merchant
    and branch_id = p_branch
    and event_id = p_recovery_event_id;
  if not found then
    return jsonb_build_object(
      'ok', false,
      'error_code', 'not_found',
      'error', 'recovery bundle not found for this branch'
    );
  end if;

  select * into v_existing
  from sync.recovery_imports
  where merchant_id = p_merchant
    and recovery_event_id = p_recovery_event_id;
  if found then
    return jsonb_build_object(
      'ok', false,
      'error_code', 'already_imported',
      'error', 'recovery bundle was already imported',
      'compensating_event_id', v_existing.compensating_event_id,
      'imported_at', v_existing.imported_at
    );
  end if;

  insert into sync.recovery_imports (
    merchant_id, branch_id, recovery_event_id, source_device_id,
    source_epoch, original_transaction_id, approved_by, reason
  ) values (
    p_merchant, p_branch, v_bundle.event_id, v_bundle.device_id,
    v_bundle.writer_epoch, v_bundle.transaction_id, v_actor, v_reason
  )
  returning * into v_import;

  perform sync.enqueue_control_event(
    p_merchant,
    p_branch,
    'recovery_import',
    v_bundle.event_id::text,
    'upsert',
    jsonb_build_object(
      'recovery_event_id', v_bundle.event_id,
      'compensating_event_id', v_import.compensating_event_id,
      'original_transaction_id', v_bundle.transaction_id,
      'source_device_id', v_bundle.device_id,
      'source_epoch', v_bundle.writer_epoch,
      'payload_hash', v_bundle.payload_hash,
      'approved_by', v_actor,
      'reason', v_reason,
      'imported_at', v_import.imported_at
    )
  );

  return jsonb_build_object(
    'ok', true,
    'recovery_event_id', v_bundle.event_id,
    'compensating_event_id', v_import.compensating_event_id,
    'original_transaction_id', v_bundle.transaction_id,
    'source_device_id', v_bundle.device_id,
    'source_epoch', v_bundle.writer_epoch,
    'approved_by', v_actor,
    'reason', v_reason,
    'imported_at', v_import.imported_at
  );
end;
$$;

-- ---------------------------------------------------------------------------
-- Privileges and RLS.
-- ---------------------------------------------------------------------------

alter table sync.writer_replacement_events enable row level security;
alter table sync.recovery_imports enable row level security;

revoke all on sync.writer_replacement_events from public, anon, authenticated;
revoke all on sync.recovery_imports from public, anon, authenticated;
grant select, insert on sync.writer_replacement_events to service_role;
grant select, insert on sync.recovery_imports to service_role;

revoke execute on function sync.pull_shifts(uuid, uuid)
  from public, anon, authenticated;
revoke execute on function sync.replace_branch_writer(
  uuid, uuid, uuid, text, text, text, boolean, text, text, bigint
) from public, anon, authenticated;
revoke execute on function sync.get_branch_watermark(uuid, uuid, uuid)
  from public, anon, authenticated;
revoke execute on function sync.list_recovery_bundles(uuid, uuid)
  from public, anon, authenticated;
revoke execute on function sync.import_recovery_bundle(uuid, uuid, uuid, text, text)
  from public, anon, authenticated;

grant execute on function sync.pull_shifts(uuid, uuid) to service_role;
grant execute on function sync.replace_branch_writer(
  uuid, uuid, uuid, text, text, text, boolean, text, text, bigint
) to service_role;
grant execute on function sync.get_branch_watermark(uuid, uuid, uuid) to service_role;
grant execute on function sync.list_recovery_bundles(uuid, uuid) to service_role;
grant execute on function sync.import_recovery_bundle(uuid, uuid, uuid, text, text) to service_role;
