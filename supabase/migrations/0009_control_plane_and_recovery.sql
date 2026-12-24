-- 0009: A3 control plane, trusted sync reference and restricted recovery intake.
--
-- Reconnect order on the device is: device/epoch status, staff/role/policy
-- revocations, entitlement, then the outbox. This migration supplies the
-- server-authoritative inputs for that order:
--
--   * versioned staff/membership/policy control data, delivered through the
--     existing sync.control_events stream so a committed control page advances
--     the control cursor exactly once;
--   * sync.device_sync_refs, the trusted last-sync reference (server time and
--     last accepted device sequence) used to label uncertain revocation windows
--     and to detect a rolled-back device clock;
--   * sync.recovery_bundles + sync.push_recovery_bundle, a quarantined intake
--     for devices/epochs that can no longer use the normal posting path. A
--     recovery bundle never mutates live balances and never advances the live
--     writer sequence; it preserves committed evidence for owner review.

-- ---------------------------------------------------------------------------
-- Versioned control data.
-- ---------------------------------------------------------------------------

create table public.staff_members (
  id uuid primary key,
  merchant_id uuid not null references public.merchants on delete cascade,
  branch_id uuid not null references public.branches on delete cascade,
  name text not null,
  role text not null check (role in ('owner', 'manager', 'cashier', 'accountant', 'viewer')),
  status text not null default 'active' check (status in ('active', 'disabled')),
  disabled_at timestamptz,
  policy_version integer not null default 1 check (policy_version > 0),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index staff_members_scope on public.staff_members (merchant_id, branch_id, status);

-- Explicit branch subset. A missing row never grants all branches.
create table public.staff_branch_memberships (
  staff_id uuid not null references public.staff_members on delete cascade,
  merchant_id uuid not null references public.merchants on delete cascade,
  branch_id uuid not null references public.branches on delete cascade,
  created_at timestamptz not null default now(),
  primary key (staff_id, branch_id)
);

create index staff_branch_memberships_branch
  on public.staff_branch_memberships (merchant_id, branch_id);

create or replace function public.guard_staff_membership() returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not exists (
    select 1 from public.branches
    where id = new.branch_id and merchant_id = new.merchant_id
  ) then
    raise exception 'staff membership branch belongs to another merchant';
  end if;
  return new;
end;
$$;

create trigger guard_staff_membership
  before insert or update on public.staff_branch_memberships
  for each row execute function public.guard_staff_membership();

create table public.merchant_policy_state (
  merchant_id uuid primary key references public.merchants on delete cascade,
  policy_version integer not null default 1 check (policy_version > 0),
  updated_at timestamptz not null default now()
);

insert into public.merchant_policy_state (merchant_id, policy_version)
select id, 1 from public.merchants
on conflict (merchant_id) do nothing;

create or replace function public.seed_merchant_policy_state() returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into public.merchant_policy_state (merchant_id, policy_version)
  values (new.id, 1)
  on conflict (merchant_id) do nothing;
  return new;
end;
$$;

create trigger seed_merchant_policy_state
  after insert on public.merchants
  for each row execute function public.seed_merchant_policy_state();

create table public.role_policy_defaults (
  merchant_id uuid not null references public.merchants on delete cascade,
  role text not null check (role in ('owner', 'manager', 'cashier', 'accountant', 'viewer')),
  limits jsonb not null default '{}'::jsonb,
  policy_version integer not null default 1 check (policy_version > 0),
  updated_at timestamptz not null default now(),
  primary key (merchant_id, role)
);

create table public.staff_policy_overrides (
  merchant_id uuid not null references public.merchants on delete cascade,
  staff_id uuid not null references public.staff_members on delete cascade,
  limits jsonb not null default '{}'::jsonb,
  policy_version integer not null default 1 check (policy_version > 0),
  updated_at timestamptz not null default now(),
  primary key (merchant_id, staff_id)
);

-- ---------------------------------------------------------------------------
-- Control event helpers.
-- ---------------------------------------------------------------------------

create or replace function sync.staff_branch_ids(p_staff_id uuid, p_fallback uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(
    (select jsonb_agg(branch_id order by branch_id)
       from public.staff_branch_memberships
      where staff_id = p_staff_id),
    jsonb_build_array(p_fallback)
  );
$$;

create or replace function sync.enqueue_staff_event(
  p_staff public.staff_members,
  p_action text
) returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_branch uuid;
  v_payload jsonb;
begin
  v_payload := jsonb_build_object(
    'user_id', p_staff.id,
    'name', p_staff.name,
    'role', p_staff.role,
    'is_active', p_staff.status = 'active',
    'status', p_staff.status,
    'disabled_at', p_staff.disabled_at,
    'policy_version', p_staff.policy_version,
    'branch_id', p_staff.branch_id,
    'branch_ids', sync.staff_branch_ids(p_staff.id, p_staff.branch_id),
    'updated_at', p_staff.updated_at
  );

  for v_branch in
    select distinct branch_id
      from (
        select branch_id from public.staff_branch_memberships where staff_id = p_staff.id
        union
        select p_staff.branch_id
      ) scoped
  loop
    perform sync.enqueue_control_event(
      p_staff.merchant_id,
      v_branch,
      'user',
      p_staff.id::text,
      p_action,
      v_payload
    );
  end loop;
end;
$$;

create or replace function sync.record_staff_control_event() returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if tg_op = 'INSERT' then
    perform sync.enqueue_staff_event(new, 'upsert');
  elsif new.status is distinct from old.status
     or new.disabled_at is distinct from old.disabled_at
     or new.role is distinct from old.role
     or new.name is distinct from old.name
     or new.policy_version is distinct from old.policy_version
     or new.branch_id is distinct from old.branch_id then
    perform sync.enqueue_staff_event(
      new,
      case when new.status = 'disabled' then 'revocation' else 'upsert' end
    );
  end if;
  return new;
end;
$$;

create trigger record_staff_control_event
  after insert or update on public.staff_members
  for each row execute function sync.record_staff_control_event();

create or replace function sync.record_membership_control_event() returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_staff public.staff_members;
  v_payload jsonb;
  v_branch uuid;
  v_old_branch uuid;
  v_new_branch uuid;
begin
  if tg_op in ('UPDATE', 'DELETE') then
    v_old_branch := old.branch_id;
  end if;
  if tg_op in ('INSERT', 'UPDATE') then
    v_new_branch := new.branch_id;
  end if;

  select * into v_staff from public.staff_members
    where id = case when tg_op = 'DELETE' then old.staff_id else new.staff_id end;
  if not found then
    if tg_op = 'DELETE' then
      return old;
    end if;
    return new;
  end if;

  v_payload := jsonb_build_object(
    'user_id', v_staff.id,
    'branch_ids', sync.staff_branch_ids(v_staff.id, v_staff.branch_id),
    'active', tg_op <> 'DELETE',
    'policy_version', v_staff.policy_version,
    'updated_at', now()
  );

  for v_branch in
    select distinct branch_id from (
      select v_old_branch as branch_id where v_old_branch is not null
      union
      select v_new_branch as branch_id where v_new_branch is not null
      union
      select v_staff.branch_id as branch_id
    ) scoped
  loop
    perform sync.enqueue_control_event(
      v_staff.merchant_id,
      v_branch,
      'user_membership',
      v_staff.id::text,
      case when tg_op = 'DELETE' then 'revocation' else 'upsert' end,
      v_payload
    );
  end loop;
  if tg_op = 'DELETE' then
    return old;
  end if;
  return new;
end;
$$;

create trigger record_membership_control_event
  after insert or update or delete on public.staff_branch_memberships
  for each row execute function sync.record_membership_control_event();

create or replace function sync.bump_policy_version(p_merchant uuid)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_version integer;
begin
  insert into public.merchant_policy_state (merchant_id, policy_version, updated_at)
  values (p_merchant, 1, now())
  on conflict (merchant_id) do update
    set policy_version = public.merchant_policy_state.policy_version + 1,
        updated_at = now()
  returning policy_version into v_version;
  return v_version;
end;
$$;

create or replace function sync.enqueue_policy_event(
  p_merchant uuid,
  p_role text,
  p_staff uuid,
  p_limits jsonb
) returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_version integer := sync.bump_policy_version(p_merchant);
  v_branch uuid;
  v_payload jsonb;
begin
  v_payload := jsonb_build_object(
    'policy_version', v_version,
    'role', p_role,
    'staff_id', p_staff,
    'limits', coalesce(p_limits, '{}'::jsonb),
    'updated_at', now()
  );
  for v_branch in
    select id from public.branches where merchant_id = p_merchant
  loop
    perform sync.enqueue_control_event(
      p_merchant, v_branch, 'policy',
      coalesce(p_staff::text, p_role),
      'upsert', v_payload
    );
  end loop;
end;
$$;

create or replace function sync.record_role_policy_control_event() returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform sync.enqueue_policy_event(new.merchant_id, new.role, null, new.limits);
  return new;
end;
$$;

create trigger record_role_policy_control_event
  after insert or update on public.role_policy_defaults
  for each row execute function sync.record_role_policy_control_event();

create or replace function sync.record_staff_policy_control_event() returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_role text;
begin
  select role into v_role from public.staff_members where id = new.staff_id;
  perform sync.enqueue_policy_event(
    new.merchant_id, coalesce(v_role, 'cashier'), new.staff_id, new.limits
  );
  return new;
end;
$$;

create trigger record_staff_policy_control_event
  after insert or update on public.staff_policy_overrides
  for each row execute function sync.record_staff_policy_control_event();

-- ---------------------------------------------------------------------------
-- Trusted last-sync reference.
-- ---------------------------------------------------------------------------

create table sync.device_sync_refs (
  merchant_id uuid not null,
  branch_id uuid not null,
  device_id uuid not null,
  last_sync_at timestamptz,
  last_sequence bigint not null default 0,
  policy_version integer not null default 0,
  updated_at timestamptz not null default now(),
  primary key (merchant_id, device_id)
);

create or replace function sync.record_bundle_sync_ref() returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into sync.device_sync_refs (
    merchant_id, branch_id, device_id, last_sync_at, last_sequence,
    policy_version, updated_at
  ) values (
    new.merchant_id, new.branch_id, new.device_id, new.received_at, new.sequence,
    coalesce((select policy_version from public.merchant_policy_state
               where merchant_id = new.merchant_id), 1),
    now()
  )
  on conflict (merchant_id, device_id) do update
    set branch_id = excluded.branch_id,
        last_sync_at = greatest(
          coalesce(sync.device_sync_refs.last_sync_at, excluded.last_sync_at),
          excluded.last_sync_at
        ),
        last_sequence = greatest(
          sync.device_sync_refs.last_sequence, excluded.last_sequence
        ),
        policy_version = greatest(
          sync.device_sync_refs.policy_version, excluded.policy_version
        ),
        updated_at = now();
  return new;
end;
$$;

create trigger record_bundle_sync_ref
  after insert on sync.bundles
  for each row execute function sync.record_bundle_sync_ref();

-- Backfill the trusted reference from history that predates this migration.
insert into sync.device_sync_refs (
  merchant_id, branch_id, device_id, last_sync_at, last_sequence, policy_version
)
select b.merchant_id, b.branch_id, b.device_id, max(b.received_at), max(b.sequence), 1
from sync.bundles b
group by b.merchant_id, b.branch_id, b.device_id
on conflict (merchant_id, device_id) do nothing;

-- ---------------------------------------------------------------------------
-- Restricted recovery intake. Only a revoked/suspended device or a retired
-- epoch may use it; active writers keep the normal push path.
-- ---------------------------------------------------------------------------

create table sync.recovery_bundles (
  merchant_id uuid not null,
  branch_id uuid not null,
  device_id uuid not null,
  event_id uuid not null,
  writer_epoch integer not null,
  sequence bigint not null,
  transaction_id text not null,
  action text not null,
  payload_hash text not null,
  schema_version integer not null,
  payload jsonb not null,
  reason text not null default 'quarantine',
  received_at timestamptz not null default now(),
  primary key (merchant_id, event_id)
);

create index recovery_bundles_scope
  on sync.recovery_bundles (merchant_id, branch_id, received_at desc);

create or replace function sync.record_recovery_sync_ref() returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into sync.device_sync_refs (
    merchant_id, branch_id, device_id, last_sync_at, last_sequence,
    policy_version, updated_at
  ) values (
    new.merchant_id, new.branch_id, new.device_id, new.received_at, 0,
    coalesce((select policy_version from public.merchant_policy_state
               where merchant_id = new.merchant_id), 1),
    now()
  )
  on conflict (merchant_id, device_id) do update
    set last_sync_at = greatest(
          coalesce(sync.device_sync_refs.last_sync_at, excluded.last_sync_at),
          excluded.last_sync_at
        ),
        policy_version = greatest(
          sync.device_sync_refs.policy_version, excluded.policy_version
        ),
        updated_at = now();
  return new;
end;
$$;

create trigger record_recovery_sync_ref
  after insert on sync.recovery_bundles
  for each row execute function sync.record_recovery_sync_ref();

create or replace function sync.push_recovery_bundle(p_bundle jsonb)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_merchant uuid := sync.try_uuid(p_bundle ->> 'merchant_id');
  v_branch uuid := sync.try_uuid(p_bundle ->> 'branch_id');
  v_device uuid := sync.try_uuid(p_bundle ->> 'device_id');
  v_event uuid := sync.try_uuid(p_bundle ->> 'event_id');
  v_epoch integer := case when (p_bundle ->> 'writer_epoch') ~ '^[0-9]+$'
    then (p_bundle ->> 'writer_epoch')::integer end;
  v_sequence bigint := case when (p_bundle ->> 'device_sequence') ~ '^[0-9]+$'
    then (p_bundle ->> 'device_sequence')::bigint end;
  v_version integer := case when (p_bundle ->> 'schema_version') ~ '^[0-9]+$'
    then (p_bundle ->> 'schema_version')::integer end;
  v_transaction text := p_bundle ->> 'transaction_id';
  v_action text := p_bundle ->> 'action';
  v_hash text := p_bundle ->> 'payload_hash';
  v_effects jsonb := p_bundle -> 'effects';
  v_device_status text;
  v_epoch_status text;
  v_live sync.bundles%rowtype;
  v_existing sync.recovery_bundles%rowtype;
begin
  if v_merchant is null or v_branch is null or v_device is null or v_event is null
     or coalesce(v_epoch, 0) <= 0 or coalesce(v_sequence, 0) <= 0
     or nullif(v_transaction, '') is null or nullif(v_action, '') is null
     or nullif(v_hash, '') is null or v_version is null then
    return sync.log_push_rejection(
      p_bundle, 'identity_incomplete', 'recovery bundle identity is incomplete'
    );
  end if;

  if v_version <> 2 then
    return sync.log_push_rejection(
      p_bundle, 'unsupported_schema_version',
      format('schema_version %s is not supported', v_version)
    );
  end if;

  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended(
      concat_ws(':', v_merchant, v_branch, v_device, v_epoch, 'recovery'), 0
    )
  );

  select status into v_device_status
  from public.devices
  where id = v_device and merchant_id = v_merchant and branch_id = v_branch;
  if v_device_status is null then
    return sync.log_push_rejection(
      p_bundle, 'writer_scope_invalid', 'device does not belong to this branch'
    );
  end if;

  select status into v_epoch_status
  from sync.writer_epochs
  where merchant_id = v_merchant and device_id = v_device and epoch = v_epoch;

  if v_device_status = 'active'
     and coalesce(v_epoch_status, 'missing') = 'active' then
    return sync.log_push_rejection(
      p_bundle,
      'recovery_not_allowed',
      'active writer must use the normal posting path'
    );
  end if;

  if v_hash <> sync.bundle_hash(p_bundle) then
    return sync.log_push_rejection(
      p_bundle, 'payload_hash_mismatch',
      'payload_hash does not match the canonical bundle'
    );
  end if;

  if jsonb_typeof(v_effects) is distinct from 'object' then
    return sync.log_push_rejection(
      p_bundle, 'effects_invalid', 'bundle effects must be an object'
    );
  end if;

  if sync.has_foreign_scope(v_effects, v_merchant::text, v_branch::text) then
    return sync.log_push_rejection(
      p_bundle, 'scope_mismatch',
      'bundle effects declare another merchant or branch'
    );
  end if;

  if v_effects ? 'sale'
     and v_effects -> 'sale' ->> 'id' is distinct from v_transaction then
    return sync.log_push_rejection(
      p_bundle, 'transaction_mismatch', 'sale effect does not match transaction_id'
    );
  end if;
  if v_effects ? 'purchase'
     and v_effects -> 'purchase' ->> 'id' is distinct from v_transaction then
    return sync.log_push_rejection(
      p_bundle, 'transaction_mismatch', 'purchase effect does not match transaction_id'
    );
  end if;

  select * into v_live from sync.bundles
    where merchant_id = v_merchant and event_id = v_event;
  if found then
    if v_live.payload_hash = v_hash then
      return jsonb_build_object(
        'event_id', v_event, 'ok', true, 'duplicate', true,
        'quarantine', true, 'payload_hash', v_hash
      );
    end if;
    return sync.log_push_rejection(
      p_bundle, 'event_identity_conflict',
      'event id was already accepted with different content'
    );
  end if;

  select * into v_existing from sync.recovery_bundles
    where merchant_id = v_merchant and event_id = v_event;
  if found then
    if v_existing.payload_hash = v_hash then
      return jsonb_build_object(
        'event_id', v_event, 'ok', true, 'duplicate', true,
        'quarantine', true, 'payload_hash', v_hash
      );
    end if;
    return sync.log_push_rejection(
      p_bundle, 'event_identity_conflict',
      'recovery event id was already accepted with different content'
    );
  end if;

  insert into sync.recovery_bundles (
    merchant_id, branch_id, device_id, event_id, writer_epoch, sequence,
    transaction_id, action, payload_hash, schema_version, payload
  ) values (
    v_merchant, v_branch, v_device, v_event, v_epoch, v_sequence,
    v_transaction, v_action, v_hash, v_version, p_bundle
  );

  return jsonb_build_object(
    'event_id', v_event, 'ok', true, 'duplicate', false,
    'quarantine', true, 'payload_hash', v_hash
  );
exception
  when unique_violation then
    return sync.log_push_rejection(
      p_bundle, 'event_identity_conflict',
      'recovery event id was accepted concurrently'
    );
  when others then
    return sync.log_push_rejection(p_bundle, 'invalid_bundle', sqlerrm);
end;
$$;

-- ---------------------------------------------------------------------------
-- Device status for the reconnect gate.
-- ---------------------------------------------------------------------------

create or replace function public.get_device_sync_status(p_device_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_device public.devices;
  v_epoch integer;
  v_epoch_status text;
  v_policy integer;
  v_ref sync.device_sync_refs;
  v_merchant_status text;
  v_branch_status text;
  v_sub_status text;
  v_period_end timestamptz;
  v_grace_days integer := 7;
  v_valid_until timestamptz;
  v_grace_until timestamptz;
  v_subscription text;
  v_recovery boolean;
begin
  select * into v_device from public.devices where id = p_device_id;
  if not found then
    raise exception 'device not found';
  end if;

  select status into v_merchant_status
  from public.merchants where id = v_device.merchant_id;
  select status into v_branch_status
  from public.branches where id = v_device.branch_id;
  select status, current_period_end, grace_days
    into v_sub_status, v_period_end, v_grace_days
  from public.subscriptions where merchant_id = v_device.merchant_id;

  if v_device.role = 'writer' then
    select epoch, status into v_epoch, v_epoch_status
    from sync.writer_epochs
    where merchant_id = v_device.merchant_id
      and device_id = v_device.id
      and branch_id = v_device.branch_id
    order by epoch desc
    limit 1;
  else
    v_epoch := 0;
    v_epoch_status := 'active';
  end if;

  if v_period_end is null then
    select expires_at into v_period_end
    from public.entitlements where device_id = v_device.id;
  end if;
  v_valid_until := coalesce(v_period_end, pg_catalog.now());

  v_subscription := case
    when v_device.status <> 'active'
      or coalesce(v_branch_status, '') <> 'active'
      or coalesce(v_merchant_status, '') <> 'active'
      or coalesce(v_sub_status, 'active') <> 'active'
    then 'suspended'
    else 'active'
  end;
  v_grace_until := case
    when v_subscription = 'active'
    then v_valid_until + make_interval(days => coalesce(v_grace_days, 7))
    else v_valid_until
  end;

  select policy_version into v_policy
  from public.merchant_policy_state
  where merchant_id = v_device.merchant_id;
  v_policy := coalesce(v_policy, 1);

  select * into v_ref from sync.device_sync_refs
  where merchant_id = v_device.merchant_id and device_id = v_device.id;

  v_recovery := v_device.status <> 'active'
    or (v_device.role = 'writer' and coalesce(v_epoch_status, 'missing') <> 'active');

  return jsonb_build_object(
    'merchant_id', v_device.merchant_id,
    'branch_id', v_device.branch_id,
    'device_id', v_device.id,
    'device_role', v_device.role,
    'device_status', v_device.status,
    'writer_id', v_device.writer_id,
    'writer_epoch', coalesce(v_epoch, 0),
    'writer_epoch_status', coalesce(v_epoch_status, 'missing'),
    'subscription_status', v_subscription,
    'valid_until', v_valid_until,
    'offline_grace_until', v_grace_until,
    'policy_version', v_policy,
    'server_time', pg_catalog.now(),
    'last_sync_at', v_ref.last_sync_at,
    'last_sequence', coalesce(v_ref.last_sequence, 0),
    'recovery_allowed', v_recovery
  );
end;
$$;

-- ---------------------------------------------------------------------------
-- Privileges.
-- ---------------------------------------------------------------------------

alter table public.staff_members enable row level security;
alter table public.staff_branch_memberships enable row level security;
alter table public.merchant_policy_state enable row level security;
alter table public.role_policy_defaults enable row level security;
alter table public.staff_policy_overrides enable row level security;
alter table sync.device_sync_refs enable row level security;
alter table sync.recovery_bundles enable row level security;

revoke all on public.staff_members from public, anon, authenticated;
revoke all on public.staff_branch_memberships from public, anon, authenticated;
revoke all on public.merchant_policy_state from public, anon, authenticated;
revoke all on public.role_policy_defaults from public, anon, authenticated;
revoke all on public.staff_policy_overrides from public, anon, authenticated;
revoke all on sync.device_sync_refs from public, anon, authenticated;
revoke all on sync.recovery_bundles from public, anon, authenticated;

grant select, insert, update, delete on public.staff_members to service_role;
grant select, insert, update, delete on public.staff_branch_memberships to service_role;
grant select, insert, update, delete on public.merchant_policy_state to service_role;
grant select, insert, update, delete on public.role_policy_defaults to service_role;
grant select, insert, update, delete on public.staff_policy_overrides to service_role;
grant select, insert, update, delete on sync.device_sync_refs to service_role;
grant select, insert, update, delete on sync.recovery_bundles to service_role;

revoke execute on function public.guard_staff_membership()
  from public, anon, authenticated;
revoke execute on function public.seed_merchant_policy_state()
  from public, anon, authenticated;
revoke execute on function public.get_device_sync_status(uuid)
  from public, anon, authenticated;
revoke execute on function sync.staff_branch_ids(uuid, uuid)
  from public, anon, authenticated;
revoke execute on function sync.enqueue_staff_event(public.staff_members, text)
  from public, anon, authenticated;
revoke execute on function sync.record_staff_control_event()
  from public, anon, authenticated;
revoke execute on function sync.record_membership_control_event()
  from public, anon, authenticated;
revoke execute on function sync.bump_policy_version(uuid)
  from public, anon, authenticated;
revoke execute on function sync.enqueue_policy_event(uuid, text, uuid, jsonb)
  from public, anon, authenticated;
revoke execute on function sync.record_role_policy_control_event()
  from public, anon, authenticated;
revoke execute on function sync.record_staff_policy_control_event()
  from public, anon, authenticated;
revoke execute on function sync.record_bundle_sync_ref()
  from public, anon, authenticated;
revoke execute on function sync.record_recovery_sync_ref()
  from public, anon, authenticated;
revoke execute on function sync.push_recovery_bundle(jsonb)
  from public, anon, authenticated;

grant execute on function public.get_device_sync_status(uuid) to service_role;
grant execute on function sync.push_recovery_bundle(jsonb) to service_role;
grant execute on function sync.staff_branch_ids(uuid, uuid) to service_role;
grant execute on function sync.enqueue_staff_event(public.staff_members, text) to service_role;
grant execute on function sync.bump_policy_version(uuid) to service_role;
grant execute on function sync.enqueue_policy_event(uuid, text, uuid, jsonb) to service_role;
