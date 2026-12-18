-- 0008: Activation hardening, writer identity, and branch-scoped epochs.
--
-- Forward-only migration. It does not modify 0001-0007.
--
-- Activation codes become typed, short-lived, single-use secrets whose
-- plaintext is shown once at issuance and stored only as a SHA-256 hash.
-- Redemption is branch-serialized, attempt-limited, audited without secrets,
-- and idempotent per device. Devices are separated into owner and writer
-- roles, and a branch can have at most one active writer with a monotonically
-- increasing epoch.

create type public.activation_code_kind as enum (
  'operational',
  'owner_pairing',
  'replacement'
);
create type public.activation_code_status as enum (
  'issued',
  'consumed',
  'cancelled',
  'expired'
);
create type public.device_role as enum (
  'owner',
  'writer'
);

-- ---------------------------------------------------------------------------
-- Activation code storage: hash only, typed, cancellable, attempt-limited.
-- ---------------------------------------------------------------------------

alter table public.activation_codes
  add column if not exists code_hash text,
  add column if not exists code_last4 text,
  add column if not exists kind public.activation_code_kind not null
    default 'operational',
  add column if not exists status public.activation_code_status not null
    default 'issued',
  add column if not exists max_attempts integer not null default 5,
  add column if not exists attempt_count integer not null default 0,
  add column if not exists last_attempt_at timestamptz,
  add column if not exists created_at timestamptz not null default now(),
  add column if not exists created_by text,
  add column if not exists cancelled_at timestamptz,
  add column if not exists cancelled_by text,
  add column if not exists consumed_device_id uuid,
  add column if not exists target_device_id uuid;

-- The old plaintext column is hashed in place, then removed. The hash is
-- case-insensitive because the client normalizes codes to upper case.
do $$
begin
  if exists (
    select 1
    from (
      select upper(btrim(code)) as normalized, count(*) as n
      from public.activation_codes
      group by 1
      having count(*) > 1
    ) duplicates
  ) then
    raise exception
      'activation codes collide after normalization; resolve duplicates before 0008';
  end if;

  update public.activation_codes
  set code_hash = encode(
        pg_catalog.sha256(
          pg_catalog.convert_to(upper(btrim(code)), 'UTF8')
        ),
        'hex'
      ),
      code_last4 = right(upper(btrim(code)), 4),
      created_at = coalesce(created_at, now()),
      status = case
        when consumed_at is not null then 'consumed'::public.activation_code_status
        when expires_at < now() then 'expired'::public.activation_code_status
        else 'issued'::public.activation_code_status
      end;
end;
$$;

alter table public.activation_codes
  alter column code_hash set not null,
  alter column code_last4 set not null;

alter table public.activation_codes
  drop column code;

alter table public.activation_codes
  add constraint activation_codes_code_hash_key unique (code_hash),
  add constraint activation_codes_last4_check check (char_length(code_last4) between 1 and 4),
  add constraint activation_codes_attempts_check
    check (max_attempts between 1 and 100 and attempt_count >= 0);

alter table public.activation_codes
  add constraint activation_codes_consumed_device_fk
    foreign key (consumed_device_id) references public.devices(id)
    on delete set null,
  add constraint activation_codes_target_device_fk
    foreign key (target_device_id) references public.devices(id)
    on delete set null;

create index if not exists activation_codes_scope_status
  on public.activation_codes (merchant_id, branch_id, status, expires_at);

-- One row per redemption attempt. It never stores the plaintext code, only
-- the matched code id and a non-secret outcome.
create table public.activation_attempts (
  id bigint generated always as identity primary key,
  code_id uuid references public.activation_codes(id) on delete set null,
  merchant_id uuid,
  branch_id uuid,
  fingerprint text not null,
  kind public.activation_code_kind,
  outcome text not null,
  detail text,
  attempted_at timestamptz not null default now()
);

create index activation_attempts_fingerprint_time
  on public.activation_attempts (fingerprint, attempted_at desc);
create index activation_attempts_code_time
  on public.activation_attempts (code_id, attempted_at desc);

-- The original registration is retained so a device that lost the response
-- can retry with the same idempotency key and receive the same identities.
create table public.activation_registrations (
  id uuid primary key default gen_random_uuid(),
  merchant_id uuid not null references public.merchants on delete cascade,
  branch_id uuid not null references public.branches on delete cascade,
  device_id uuid not null references public.devices on delete cascade,
  idempotency_key text not null,
  code_id uuid references public.activation_codes(id) on delete set null,
  response jsonb not null,
  created_at timestamptz not null default now(),
  unique (device_id, idempotency_key)
);

create index activation_registrations_code
  on public.activation_registrations (code_id);

-- ---------------------------------------------------------------------------
-- Devices: owner vs writer, retirement history, single active writer.
-- ---------------------------------------------------------------------------

alter table public.devices
  add column if not exists role public.device_role not null default 'writer',
  add column if not exists retired_at timestamptz,
  add column if not exists retired_reason text,
  add column if not exists replaced_by_device_id uuid,
  alter column writer_id drop not null;

alter table public.devices
  add constraint devices_role_identity_check check (
    (role = 'writer' and writer_id is not null)
    or (role = 'owner' and writer_id is null)
  ),
  add constraint devices_status_check check (
    status in ('active', 'suspended', 'replaced', 'retired', 'revoked')
  ),
  add constraint devices_replaced_by_fk
    foreign key (replaced_by_device_id) references public.devices(id)
    on delete set null;

alter table public.writer_identities
  add column if not exists retired_at timestamptz,
  add column if not exists retired_reason text,
  add column if not exists replaced_by_writer_id uuid;

alter table public.branches
  add column if not exists writer_epoch integer not null default 0;

alter table public.branches
  add constraint branches_writer_epoch_check check (writer_epoch >= 0);

-- ---------------------------------------------------------------------------
-- Writer epochs become branch-scoped. Existing rows are backfilled from
-- their device before branch_id is made mandatory.
-- ---------------------------------------------------------------------------

alter table sync.writer_epochs
  add column if not exists branch_id uuid,
  add column if not exists retired_reason text;

update sync.writer_epochs e
set branch_id = d.branch_id
from public.devices d
where e.device_id = d.id
  and e.merchant_id = d.merchant_id
  and e.branch_id is null;

delete from sync.writer_epochs e
where e.branch_id is null
  or not exists (
    select 1 from public.devices d
    where d.id = e.device_id and d.merchant_id = e.merchant_id
  );

alter table sync.writer_epochs
  alter column branch_id set not null;

alter table sync.writer_epochs
  add constraint writer_epochs_branch_fk
    foreign key (branch_id) references public.branches(id)
    on delete cascade;

-- Audited reconciliation of pre-existing overlapping active devices. The
-- newest active writer per branch is kept; every other active writer is
-- retired with its epoch and writer identity preserved in history.
create table public.device_reconciliation_audit (
  id bigint generated always as identity primary key,
  merchant_id uuid not null,
  branch_id uuid not null,
  kept_device_id uuid not null,
  retired_device_id uuid not null,
  retired_epoch integer,
  reason text not null,
  reconciled_at timestamptz not null default now()
);

create index device_reconciliation_audit_scope
  on public.device_reconciliation_audit (merchant_id, branch_id, reconciled_at desc);

do $$
declare
  v_scope record;
  v_keep public.devices;
  v_retire public.devices;
  v_epoch integer;
begin
  -- Keep the newest active writer device per branch.
  for v_scope in
    select d.merchant_id, d.branch_id
    from public.devices d
    where d.status = 'active' and d.role = 'writer'
    group by d.merchant_id, d.branch_id
    having count(*) > 1
  loop
    select * into v_keep
    from public.devices d
    where d.merchant_id = v_scope.merchant_id
      and d.branch_id = v_scope.branch_id
      and d.status = 'active'
      and d.role = 'writer'
    order by d.activated_at desc, d.id desc
    limit 1;

    for v_retire in
      select * from public.devices d
      where d.merchant_id = v_scope.merchant_id
        and d.branch_id = v_scope.branch_id
        and d.status = 'active'
        and d.role = 'writer'
        and d.id <> v_keep.id
    loop
      select max(epoch) into v_epoch
      from sync.writer_epochs
      where merchant_id = v_scope.merchant_id
        and device_id = v_retire.id
        and status = 'active';

      update public.devices
      set status = 'replaced',
          retired_at = now(),
          retired_reason = 'reconciled_overlap',
          replaced_by_device_id = v_keep.id
      where id = v_retire.id;

      update sync.writer_epochs
      set status = 'retired',
          retired_at = now(),
          retired_reason = 'reconciled_overlap'
      where merchant_id = v_scope.merchant_id
        and device_id = v_retire.id
        and status = 'active';

      update public.writer_identities
      set status = 'retired',
          retired_at = now(),
          retired_reason = 'reconciled_overlap',
          replaced_by_writer_id = v_keep.writer_id
      where id = v_retire.writer_id and status = 'active';

      insert into public.device_reconciliation_audit
        (merchant_id, branch_id, kept_device_id, retired_device_id,
         retired_epoch, reason)
      values
        (v_scope.merchant_id, v_scope.branch_id, v_keep.id, v_retire.id,
         v_epoch, 'reconciled_overlap');
    end loop;
  end loop;

  -- Retire active writer identities that no active writer device references.
  update public.writer_identities w
  set status = 'retired',
      retired_at = now(),
      retired_reason = 'orphaned_identity'
  where w.status = 'active'
    and not exists (
      select 1 from public.devices d
      where d.writer_id = w.id
        and d.status = 'active'
        and d.role = 'writer'
    );

  -- Every active writer device must have exactly one active epoch.
  for v_scope in
    select distinct d.merchant_id, d.branch_id
    from public.devices d
    where d.status = 'active' and d.role = 'writer'
  loop
    select * into v_keep
    from public.devices d
    where d.merchant_id = v_scope.merchant_id
      and d.branch_id = v_scope.branch_id
      and d.status = 'active'
      and d.role = 'writer'
    order by d.activated_at desc, d.id desc
    limit 1;

    update sync.writer_epochs
    set status = 'retired',
        retired_at = now(),
        retired_reason = 'reconciled_overlap'
    where merchant_id = v_scope.merchant_id
      and branch_id = v_scope.branch_id
      and status = 'active'
      and device_id <> v_keep.id;

    with ranked as (
      select merchant_id, device_id, epoch,
             row_number() over (order by epoch desc) as rn
      from sync.writer_epochs
      where merchant_id = v_scope.merchant_id
        and branch_id = v_scope.branch_id
        and device_id = v_keep.id
        and status = 'active'
    )
    update sync.writer_epochs e
    set status = 'retired',
        retired_at = now(),
        retired_reason = 'reconciled_overlap'
    from ranked r
    where e.merchant_id = r.merchant_id
      and e.device_id = r.device_id
      and e.epoch = r.epoch
      and r.rn > 1;

    if not exists (
      select 1 from sync.writer_epochs
      where merchant_id = v_scope.merchant_id
        and branch_id = v_scope.branch_id
        and device_id = v_keep.id
        and status = 'active'
    ) then
      select coalesce(max(epoch), 0) + 1 into v_epoch
      from sync.writer_epochs
      where merchant_id = v_scope.merchant_id
        and branch_id = v_scope.branch_id;

      insert into sync.writer_epochs
        (merchant_id, device_id, branch_id, epoch, status)
      values
        (v_scope.merchant_id, v_keep.id, v_scope.branch_id, v_epoch, 'active');
    end if;
  end loop;

  -- Retire active epochs that no longer belong to an active writer device.
  update sync.writer_epochs e
  set status = 'retired',
      retired_at = now(),
      retired_reason = 'orphaned_epoch'
  where e.status = 'active'
    and not exists (
      select 1 from public.devices d
      where d.id = e.device_id
        and d.merchant_id = e.merchant_id
        and d.branch_id = e.branch_id
        and d.status = 'active'
        and d.role = 'writer'
    );

  update public.branches b
  set writer_epoch = greatest(
    b.writer_epoch,
    coalesce((
      select max(e.epoch)
      from sync.writer_epochs e
      where e.merchant_id = b.merchant_id
        and e.branch_id = b.id
    ), 0)
  );
end;
$$;

-- The database-level guarantee: at most one active writer per branch, at
-- most one active writer identity per branch, and one active epoch per
-- branch. Direct SQL cannot bypass these constraints.
create unique index devices_one_active_writer_per_branch
  on public.devices (merchant_id, branch_id)
  where status = 'active' and role = 'writer';

create unique index writer_identities_one_active_per_branch
  on public.writer_identities (merchant_id, branch_id)
  where status = 'active';

create unique index writer_epochs_one_active_per_branch
  on sync.writer_epochs (merchant_id, branch_id)
  where status = 'active';

create unique index writer_epochs_one_active_per_device
  on sync.writer_epochs (merchant_id, device_id)
  where status = 'active';

-- ---------------------------------------------------------------------------
-- Guard triggers. These protect the direct SQL path, not just the RPCs.
-- ---------------------------------------------------------------------------

create or replace function public.guard_branch_epoch()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.writer_epoch < old.writer_epoch then
    raise exception 'branch writer epoch cannot decrease';
  end if;
  return new;
end;
$$;

create trigger branches_guard_epoch
  before update of writer_epoch on public.branches
  for each row execute function public.guard_branch_epoch();

create or replace function public.guard_device_role()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if tg_op = 'UPDATE'
     and (new.merchant_id <> old.merchant_id or new.branch_id <> old.branch_id) then
    raise exception 'device merchant/branch scope is immutable';
  end if;

  if tg_op = 'UPDATE' then
    -- A device identity keeps its role for life. Replacement provisions a new
    -- device; an owner cannot be turned into a writer (or the reverse) in place.
    if new.role <> old.role then
      raise exception 'device role is immutable';
    end if;
    if new.writer_id is distinct from old.writer_id then
      raise exception 'device writer identity is immutable';
    end if;
    if old.status in ('replaced', 'retired', 'revoked')
       and new.status <> old.status then
      raise exception 'a retired device cannot be reactivated';
    end if;
  end if;

  if new.role = 'writer' then
    if new.writer_id is null then
      raise exception 'a writer device requires a writer identity';
    end if;
    if not exists (
      select 1 from public.writer_identities w
      where w.id = new.writer_id
        and w.merchant_id = new.merchant_id
        and w.branch_id = new.branch_id
    ) then
      raise exception 'writer identity does not belong to the device branch';
    end if;
  elsif new.role = 'owner' then
    if new.writer_id is not null then
      raise exception 'an owner device cannot carry a writer identity';
    end if;
  else
    raise exception 'unsupported device role';
  end if;
  return new;
end;
$$;

create trigger devices_guard_role
  before insert or update on public.devices
  for each row execute function public.guard_device_role();

create or replace function sync.guard_writer_epoch()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_branch public.branches;
begin
  if new.branch_id is null then
    select d.branch_id into new.branch_id
    from public.devices d
    where d.id = new.device_id and d.merchant_id = new.merchant_id;
    if new.branch_id is null then
      raise exception 'writer epoch device is not scoped to a branch';
    end if;
  end if;

  if new.epoch <= 0 then
    raise exception 'writer epoch must be positive';
  end if;

  select * into v_branch
  from public.branches b
  where b.id = new.branch_id and b.merchant_id = new.merchant_id
  for update;
  if not found then
    raise exception 'writer epoch branch does not belong to the merchant';
  end if;

  if new.status = 'active' then
    if not exists (
      select 1 from public.devices d
      where d.id = new.device_id
        and d.merchant_id = new.merchant_id
        and d.branch_id = new.branch_id
        and d.status = 'active'
        and d.role = 'writer'
    ) then
      raise exception 'an active writer epoch requires an active writer device';
    end if;

    if exists (
      select 1 from sync.writer_epochs e
      where e.merchant_id = new.merchant_id
        and e.branch_id = new.branch_id
        and e.status = 'active'
        and (e.device_id <> new.device_id or e.epoch <> new.epoch)
    ) then
      raise exception 'another active writer epoch exists for this branch';
    end if;

    update public.branches
    set writer_epoch = greatest(writer_epoch, new.epoch)
    where id = new.branch_id;
  end if;

  return new;
end;
$$;

create trigger writer_epochs_guard
  before insert or update on sync.writer_epochs
  for each row execute function sync.guard_writer_epoch();

-- ---------------------------------------------------------------------------
-- Shared helpers.
-- ---------------------------------------------------------------------------

create or replace function public.activation_code_hash(p_code text)
returns text
language sql
immutable
parallel safe
set search_path = ''
as $$
  select encode(
    pg_catalog.sha256(
      pg_catalog.convert_to(upper(pg_catalog.btrim(p_code)), 'UTF8')
    ),
    'hex'
  );
$$;

create or replace function public.get_device_licence(p_device_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_device public.devices;
  v_merchant_status text;
  v_branch_status text;
  v_sub_status text;
  v_period_end timestamptz;
  v_grace_days integer := 7;
  v_epoch integer;
  v_valid_until timestamptz;
  v_grace_until timestamptz;
  v_status text;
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
    select max(epoch) into v_epoch
    from sync.writer_epochs
    where merchant_id = v_device.merchant_id
      and device_id = v_device.id
      and branch_id = v_device.branch_id
      and status = 'active';
  else
    v_epoch := 0;
  end if;

  -- Legacy fallback: merchants provisioned before subscriptions existed keep
  -- the entitlement expiry recorded at redemption.
  if v_period_end is null then
    select expires_at into v_period_end
    from public.entitlements where device_id = v_device.id;
  end if;
  v_valid_until := coalesce(v_period_end, pg_catalog.now());

  v_status := case
    when v_device.status <> 'active'
      or coalesce(v_branch_status, '') <> 'active'
      or coalesce(v_merchant_status, '') <> 'active'
      or coalesce(v_sub_status, 'active') <> 'active'
      or (v_device.role = 'writer' and v_epoch is null)
    then 'suspended'
    else 'active'
  end;

  -- Offline grace only extends an active subscription. A suspended or
  -- cancelled subscription gets no time beyond the paid period end.
  v_grace_until := case
    when v_status = 'active'
    then v_valid_until + make_interval(days => v_grace_days)
    else v_valid_until
  end;

  return jsonb_build_object(
    'merchant_id', v_device.merchant_id,
    'branch_id', v_device.branch_id,
    'device_id', v_device.id,
    'writer_id', v_device.writer_id,
    'writer_epoch', coalesce(v_epoch, 0),
    'device_role', v_device.role,
    'subscription_status', v_status,
    'valid_until', v_valid_until,
    'offline_grace_until', v_grace_until,
    'issued_at', pg_catalog.now()
  );
end;
$$;

create or replace function public.build_activation_registration(p_device_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_device public.devices;
  v_licence jsonb;
  v_signature text;
begin
  select * into v_device from public.devices where id = p_device_id;
  if not found then
    raise exception 'device not found';
  end if;

  v_licence := public.get_device_licence(p_device_id);
  select signature into v_signature
  from public.entitlements where device_id = p_device_id;

  return jsonb_build_object(
    'merchant_id', v_device.merchant_id,
    'branch_id', v_device.branch_id,
    'device_id', v_device.id,
    'writer_id', v_device.writer_id,
    'writer_epoch', coalesce((v_licence ->> 'writer_epoch')::integer, 0),
    'role', v_device.role,
    'merchant_code', (
      select m.code from public.merchants m where m.id = v_device.merchant_id
    ),
    'business_name', (
      select m.business_name from public.merchants m where m.id = v_device.merchant_id
    ),
    'branch_code', (
      select b.code from public.branches b where b.id = v_device.branch_id
    ),
    'branch_name', (
      select b.name from public.branches b where b.id = v_device.branch_id
    ),
    'business_preset', (
      select m.business_preset from public.merchants m where m.id = v_device.merchant_id
    ),
    'entitlement_expires_at', v_licence ->> 'valid_until',
    'entitlement_grace_until', v_licence ->> 'offline_grace_until',
    'subscription_status', v_licence ->> 'subscription_status',
    'entitlement_signature', coalesce(v_signature, ''),
    'licence', v_licence
  );
end;
$$;

create or replace function public.log_activation_attempt(
  p_code_id uuid,
  p_merchant uuid,
  p_branch uuid,
  p_fingerprint text,
  p_kind public.activation_code_kind,
  p_outcome text,
  p_detail text default null
) returns void
language sql
security definer
set search_path = ''
as $$
  insert into public.activation_attempts
    (code_id, merchant_id, branch_id, fingerprint, kind, outcome, detail)
  values
    (p_code_id, p_merchant, p_branch, coalesce(p_fingerprint, ''),
     p_kind, p_outcome, p_detail);
$$;

create or replace function public.activation_error(
  p_error_code text,
  p_message text,
  p_retryable boolean default false
) returns jsonb
language sql
immutable
as $$
  select jsonb_build_object(
    'ok', false,
    'error_code', p_error_code,
    'error', p_message,
    'retryable', p_retryable
  );
$$;

-- ---------------------------------------------------------------------------
-- Redemption v2. Every path locks the branch before the code, so two
-- activations for one branch serialize even when they use different codes.
-- ---------------------------------------------------------------------------

create or replace function public.redeem_activation_code_v2(
  p_code text,
  p_device_name text,
  p_fingerprint text,
  p_platform text,
  p_idempotency_key text default null,
  p_expected_kind public.activation_code_kind default null
) returns jsonb
language plpgsql
security definer
set search_path = public, private, extensions, sync
as $$
declare
  v_hash text;
  v_code_id uuid;
  v_code public.activation_codes;
  v_branch public.branches;
  v_device public.devices;
  v_existing public.devices;
  v_writer uuid;
  v_epoch integer := 0;
  v_valid_until timestamptz;
  v_sub_status text;
  v_signature bytea;
  v_registration jsonb;
  v_licence jsonb;
  v_registration_row public.activation_registrations;
  v_recent_failures integer;
begin
  if p_code is null
     or p_device_name is null
     or p_fingerprint is null
     or btrim(p_code) = ''
     or btrim(p_device_name) = ''
     or btrim(p_fingerprint) = '' then
    perform public.log_activation_attempt(
      null, null, null, p_fingerprint, null, 'invalid_request',
      'activation request is incomplete');
    return public.activation_error(
      'invalid_request', 'activation request is incomplete', false);
  end if;

  v_hash := public.activation_code_hash(p_code);

  select count(*) into v_recent_failures
  from public.activation_attempts a
  where a.fingerprint = p_fingerprint
    and a.outcome <> 'success'
    and a.attempted_at > now() - interval '15 minutes';
  if v_recent_failures >= 10 then
    perform public.log_activation_attempt(
      null, null, null, p_fingerprint, null, 'attempt_limit',
      'fingerprint rate limit');
    return public.activation_error(
      'attempt_limit',
      'too many activation attempts; try again later',
      true);
  end if;

  select * into v_code
  from public.activation_codes
  where code_hash = v_hash;
  if not found then
    perform public.log_activation_attempt(
      null, null, null, p_fingerprint, null, 'invalid_code', 'unknown code');
    return public.activation_error(
      'invalid_code', 'activation code is invalid', false);
  end if;

  -- Lock the branch first: all activation and replacement paths serialize
  -- here, so the single-active-writer check cannot race.
  v_code_id := v_code.id;
  select * into v_branch
  from public.branches
  where id = v_code.branch_id and merchant_id = v_code.merchant_id
  for update;
  if not found then
    perform public.log_activation_attempt(
      v_code.id, v_code.merchant_id, v_code.branch_id, p_fingerprint,
      v_code.kind, 'invalid_code', 'branch not found');
    return public.activation_error(
      'invalid_code', 'activation code is invalid', false);
  end if;

  select * into v_code
  from public.activation_codes
  where id = v_code_id
  for update;

  if p_expected_kind is not null and v_code.kind <> p_expected_kind then
    if v_code.attempt_count >= v_code.max_attempts then
      perform public.log_activation_attempt(
        v_code.id, v_code.merchant_id, v_code.branch_id, p_fingerprint,
        v_code.kind, 'attempt_limit', 'code attempt limit reached');
      return public.activation_error(
        'attempt_limit', 'activation code attempt limit reached', false);
    end if;
    update public.activation_codes
    set attempt_count = attempt_count + 1, last_attempt_at = now()
    where id = v_code.id;
    perform public.log_activation_attempt(
      v_code.id, v_code.merchant_id, v_code.branch_id, p_fingerprint,
      v_code.kind, 'wrong_kind', 'expected ' || p_expected_kind::text);
    return public.activation_error(
      'wrong_kind', 'activation code type does not match this flow', false);
  end if;

  select * into v_existing
  from public.devices
  where merchant_id = v_code.merchant_id and fingerprint = p_fingerprint;

  if v_existing.id is not null and v_existing.branch_id <> v_code.branch_id then
    update public.activation_codes
    set attempt_count = attempt_count + 1, last_attempt_at = now()
    where id = v_code.id;
    perform public.log_activation_attempt(
      v_code.id, v_code.merchant_id, v_code.branch_id, p_fingerprint,
      v_code.kind, 'device_scope_conflict', 'device belongs to another branch');
    return public.activation_error(
      'device_scope_conflict',
      'this device is registered to another branch',
      false);
  end if;

  -- A retry with the same device-bound key returns the original identities.
  if p_idempotency_key is not null and v_existing.id is not null then
    select * into v_registration_row
    from public.activation_registrations
    where device_id = v_existing.id
      and idempotency_key = p_idempotency_key;
    if found then
      if v_registration_row.code_id is distinct from v_code.id then
        perform public.log_activation_attempt(
          v_code.id, v_code.merchant_id, v_code.branch_id, p_fingerprint,
          v_code.kind, 'idempotency_conflict',
          'key bound to another code');
        return public.activation_error(
          'idempotency_conflict',
          'idempotency key is already bound to another activation code',
          false);
      end if;
      v_licence := public.get_device_licence(v_existing.id);
      v_registration := jsonb_set(
        v_registration_row.response, '{licence}', v_licence);
      perform public.log_activation_attempt(
        v_code.id, v_code.merchant_id, v_code.branch_id, p_fingerprint,
        v_code.kind, 'success', 'idempotent replay');
      return jsonb_build_object('ok', true, 'registration', v_registration);
    end if;
  end if;

  if v_code.status = 'cancelled' then
    update public.activation_codes
    set attempt_count = attempt_count + 1, last_attempt_at = now()
    where id = v_code.id;
    perform public.log_activation_attempt(
      v_code.id, v_code.merchant_id, v_code.branch_id, p_fingerprint,
      v_code.kind, 'cancelled', 'code cancelled');
    return public.activation_error(
      'cancelled', 'activation code was cancelled', false);
  end if;

  if v_code.status = 'expired' or v_code.expires_at < now() then
    update public.activation_codes
    set status = 'expired',
        attempt_count = attempt_count + 1,
        last_attempt_at = now()
    where id = v_code.id;
    perform public.log_activation_attempt(
      v_code.id, v_code.merchant_id, v_code.branch_id, p_fingerprint,
      v_code.kind, 'expired', 'code expired');
    return public.activation_error(
      'expired', 'activation code expired', false);
  end if;

  if v_code.status = 'consumed' or v_code.consumed_at is not null then
    if v_code.consumed_by_fingerprint = p_fingerprint
       and v_existing.id is not null then
      select * into v_registration_row
      from public.activation_registrations
      where device_id = v_existing.id and code_id = v_code.id
      order by created_at desc
      limit 1;
      if found then
        v_licence := public.get_device_licence(v_existing.id);
        v_registration := jsonb_set(
          v_registration_row.response, '{licence}', v_licence);
      else
        v_registration := public.build_activation_registration(v_existing.id);
      end if;
      perform public.log_activation_attempt(
        v_code.id, v_code.merchant_id, v_code.branch_id, p_fingerprint,
        v_code.kind, 'success', 'same-device replay');
      return jsonb_build_object('ok', true, 'registration', v_registration);
    end if;
    update public.activation_codes
    set attempt_count = attempt_count + 1, last_attempt_at = now()
    where id = v_code.id;
    perform public.log_activation_attempt(
      v_code.id, v_code.merchant_id, v_code.branch_id, p_fingerprint,
      v_code.kind, 'already_consumed', 'consumed by another device');
    return public.activation_error(
      'already_consumed', 'activation code already consumed', false);
  end if;

  if v_code.attempt_count >= v_code.max_attempts then
    perform public.log_activation_attempt(
      v_code.id, v_code.merchant_id, v_code.branch_id, p_fingerprint,
      v_code.kind, 'attempt_limit', 'code attempt limit reached');
    return public.activation_error(
      'attempt_limit', 'activation code attempt limit reached', false);
  end if;

  if not exists (
    select 1 from public.merchants
    where id = v_code.merchant_id and status = 'active'
  ) then
    update public.activation_codes
    set attempt_count = attempt_count + 1, last_attempt_at = now()
    where id = v_code.id;
    perform public.log_activation_attempt(
      v_code.id, v_code.merchant_id, v_code.branch_id, p_fingerprint,
      v_code.kind, 'invalid_code', 'merchant inactive');
    return public.activation_error(
      'merchant_inactive', 'merchant is not active', false);
  end if;

  if v_branch.status <> 'active' then
    update public.activation_codes
    set attempt_count = attempt_count + 1, last_attempt_at = now()
    where id = v_code.id;
    perform public.log_activation_attempt(
      v_code.id, v_code.merchant_id, v_code.branch_id, p_fingerprint,
      v_code.kind, 'invalid_code', 'branch inactive');
    return public.activation_error(
      'branch_inactive', 'branch is not active', false);
  end if;

  select status, current_period_end
    into v_sub_status, v_valid_until
  from public.subscriptions
  where merchant_id = v_code.merchant_id
  for share;
  if v_valid_until is null then
    v_valid_until := v_code.expires_at;
  end if;
  if coalesce(v_sub_status, 'active') <> 'active' then
    update public.activation_codes
    set attempt_count = attempt_count + 1, last_attempt_at = now()
    where id = v_code.id;
    perform public.log_activation_attempt(
      v_code.id, v_code.merchant_id, v_code.branch_id, p_fingerprint,
      v_code.kind, 'invalid_code', 'subscription inactive');
    return public.activation_error(
      'subscription_inactive', 'merchant subscription is not active', false);
  end if;

  if v_code.kind = 'owner_pairing' then
    if v_existing.id is not null then
      if v_existing.role <> 'owner' then
        update public.activation_codes
        set attempt_count = attempt_count + 1, last_attempt_at = now()
        where id = v_code.id;
        perform public.log_activation_attempt(
          v_code.id, v_code.merchant_id, v_code.branch_id, p_fingerprint,
          v_code.kind, 'role_conflict', 'device is already a writer');
        return public.activation_error(
          'role_conflict',
          'this device is already registered as a writer',
          false);
      end if;
      if v_existing.status <> 'active' then
        update public.activation_codes
        set attempt_count = attempt_count + 1, last_attempt_at = now()
        where id = v_code.id;
        perform public.log_activation_attempt(
          v_code.id, v_code.merchant_id, v_code.branch_id, p_fingerprint,
          v_code.kind, 'device_conflict', 'retired owner device');
        return public.activation_error(
          'device_conflict',
          'this device was retired; pair a different device',
          false);
      end if;
      update public.devices
      set device_name = p_device_name,
          platform = coalesce(p_platform, 'unknown'),
          activated_at = now()
      where id = v_existing.id
      returning * into v_device;
    else
      insert into public.devices
        (merchant_id, branch_id, fingerprint, device_name, platform,
         role, writer_id, status)
      values
        (v_code.merchant_id, v_code.branch_id, p_fingerprint, p_device_name,
         coalesce(p_platform, 'unknown'), 'owner', null, 'active')
      returning * into v_device;
    end if;
    v_writer := null;
    v_epoch := 0;

  elsif v_code.kind = 'operational' then
    if v_existing.id is not null then
      if v_existing.status = 'active' and v_existing.role = 'writer' then
        update public.activation_codes
        set attempt_count = attempt_count + 1, last_attempt_at = now()
        where id = v_code.id;
        perform public.log_activation_attempt(
          v_code.id, v_code.merchant_id, v_code.branch_id, p_fingerprint,
          v_code.kind, 'device_conflict', 'device is an active writer');
        return public.activation_error(
          'device_conflict',
          'this device is already an active writer',
          false);
      end if;
      if v_existing.status = 'active' and v_existing.role = 'owner' then
        update public.activation_codes
        set attempt_count = attempt_count + 1, last_attempt_at = now()
        where id = v_code.id;
        perform public.log_activation_attempt(
          v_code.id, v_code.merchant_id, v_code.branch_id, p_fingerprint,
          v_code.kind, 'role_conflict', 'device is an active owner');
        return public.activation_error(
          'role_conflict',
          'this device is already an owner device',
          false);
      end if;
      if v_existing.status <> 'active' then
        update public.activation_codes
        set attempt_count = attempt_count + 1, last_attempt_at = now()
        where id = v_code.id;
        perform public.log_activation_attempt(
          v_code.id, v_code.merchant_id, v_code.branch_id, p_fingerprint,
          v_code.kind, 'device_conflict', 'retired device requires replacement');
        return public.activation_error(
          'device_conflict',
          'a retired device requires a replacement code',
          false);
      end if;
    end if;

    if exists (
      select 1 from public.devices
      where merchant_id = v_code.merchant_id
        and branch_id = v_code.branch_id
        and status = 'active'
        and role = 'writer'
    ) then
      update public.activation_codes
      set attempt_count = attempt_count + 1, last_attempt_at = now()
      where id = v_code.id;
      perform public.log_activation_attempt(
        v_code.id, v_code.merchant_id, v_code.branch_id, p_fingerprint,
        v_code.kind, 'branch_writer_exists', 'branch already has a writer');
      return public.activation_error(
        'branch_writer_exists',
        'branch already has an active writer; use a replacement code',
        false);
    end if;

    insert into public.writer_identities (merchant_id, branch_id)
    values (v_code.merchant_id, v_code.branch_id)
    returning id into v_writer;

    v_epoch := v_branch.writer_epoch + 1;
    insert into public.devices
      (merchant_id, branch_id, fingerprint, device_name, platform,
       role, writer_id, status)
    values
      (v_code.merchant_id, v_code.branch_id, p_fingerprint, p_device_name,
       coalesce(p_platform, 'unknown'), 'writer', v_writer, 'active')
    returning * into v_device;

    update public.branches
    set writer_epoch = v_epoch
    where id = v_branch.id;

    insert into sync.writer_epochs
      (merchant_id, device_id, branch_id, epoch, status)
    values
      (v_code.merchant_id, v_device.id, v_code.branch_id, v_epoch, 'active');

  elsif v_code.kind = 'replacement' then
    if v_existing.id is not null
       and v_existing.status = 'active'
       and v_existing.role = 'owner' then
      update public.activation_codes
      set attempt_count = attempt_count + 1, last_attempt_at = now()
      where id = v_code.id;
      perform public.log_activation_attempt(
        v_code.id, v_code.merchant_id, v_code.branch_id, p_fingerprint,
        v_code.kind, 'role_conflict', 'device is an active owner');
      return public.activation_error(
        'role_conflict',
        'this device is already an owner device',
        false);
    end if;

    if v_existing.id is not null then
      update public.activation_codes
      set attempt_count = attempt_count + 1, last_attempt_at = now()
      where id = v_code.id;
      perform public.log_activation_attempt(
        v_code.id, v_code.merchant_id, v_code.branch_id, p_fingerprint,
        v_code.kind, 'device_conflict',
        'replacement requires a new device identity');
      return public.activation_error(
        'device_conflict',
        'a replacement must be activated on a different device',
        false);
    end if;

    if v_code.target_device_id is not null then
      if not exists (
        select 1 from public.devices
        where id = v_code.target_device_id
          and merchant_id = v_code.merchant_id
          and branch_id = v_code.branch_id
          and status = 'active'
          and role = 'writer'
      ) then
        update public.activation_codes
        set attempt_count = attempt_count + 1, last_attempt_at = now()
        where id = v_code.id;
        perform public.log_activation_attempt(
          v_code.id, v_code.merchant_id, v_code.branch_id, p_fingerprint,
          v_code.kind, 'replacement_conflict',
          'replacement target is no longer active');
        return public.activation_error(
          'replacement_conflict',
          'the replacement target is no longer the active writer',
          false);
      end if;
    end if;

    if not exists (
      select 1 from public.devices
      where merchant_id = v_code.merchant_id
        and branch_id = v_code.branch_id
        and status = 'active'
        and role = 'writer'
    ) then
      update public.activation_codes
      set attempt_count = attempt_count + 1, last_attempt_at = now()
      where id = v_code.id;
      perform public.log_activation_attempt(
        v_code.id, v_code.merchant_id, v_code.branch_id, p_fingerprint,
        v_code.kind, 'replacement_conflict',
        'no active writer to replace');
      return public.activation_error(
        'replacement_conflict',
        'there is no active writer to replace',
        false);
    end if;

    update public.devices
    set status = 'replaced',
        retired_at = now(),
        retired_reason = 'replacement'
    where merchant_id = v_code.merchant_id
      and branch_id = v_code.branch_id
      and status = 'active'
      and role = 'writer';

    update sync.writer_epochs
    set status = 'retired',
        retired_at = now(),
        retired_reason = 'replacement'
    where merchant_id = v_code.merchant_id
      and branch_id = v_code.branch_id
      and status = 'active';

    update public.writer_identities
    set status = 'retired',
        retired_at = now(),
        retired_reason = 'replacement'
    where merchant_id = v_code.merchant_id
      and branch_id = v_code.branch_id
      and status = 'active';

    insert into public.writer_identities (merchant_id, branch_id)
    values (v_code.merchant_id, v_code.branch_id)
    returning id into v_writer;

    v_epoch := v_branch.writer_epoch + 1;
    insert into public.devices
      (merchant_id, branch_id, fingerprint, device_name, platform,
       role, writer_id, status)
    values
      (v_code.merchant_id, v_code.branch_id, p_fingerprint, p_device_name,
       coalesce(p_platform, 'unknown'), 'writer', v_writer, 'active')
    returning * into v_device;

    update public.devices
    set replaced_by_device_id = v_device.id
    where merchant_id = v_code.merchant_id
      and branch_id = v_code.branch_id
      and status = 'replaced'
      and replaced_by_device_id is null;

    update public.branches
    set writer_epoch = v_epoch
    where id = v_branch.id;

    insert into sync.writer_epochs
      (merchant_id, device_id, branch_id, epoch, status)
    values
      (v_code.merchant_id, v_device.id, v_code.branch_id, v_epoch, 'active');

  else
    raise exception 'unsupported activation kind';
  end if;

  if v_valid_until is null then
    v_valid_until := v_code.expires_at;
  end if;

  select extensions.hmac(
    v_device.id::text || ':' || coalesce(v_writer::text, '') || ':'
      || v_epoch::text || ':' || extract(epoch from v_valid_until)::text,
    signing_key,
    'sha256'
  ) into v_signature
  from private.merchant_signing_keys
  where merchant_id = v_device.merchant_id;

  if v_signature is null then
    raise exception 'merchant signing key is not provisioned';
  end if;

  insert into public.entitlements (device_id, expires_at, signature)
  values (v_device.id, v_valid_until, encode(v_signature, 'hex'))
  on conflict (device_id) do update
  set expires_at = excluded.expires_at,
      signature = excluded.signature;

  update public.activation_codes
  set status = 'consumed',
      consumed_at = now(),
      consumed_by_fingerprint = p_fingerprint,
      consumed_device_id = v_device.id,
      attempt_count = attempt_count + 1,
      last_attempt_at = now()
  where id = v_code.id;

  v_registration := public.build_activation_registration(v_device.id);

  if p_idempotency_key is not null then
    insert into public.activation_registrations
      (merchant_id, branch_id, device_id, idempotency_key, code_id, response)
    values
      (v_code.merchant_id, v_code.branch_id, v_device.id,
       p_idempotency_key, v_code.id, v_registration)
    on conflict (device_id, idempotency_key) do nothing;
  end if;

  perform public.log_activation_attempt(
    v_code.id, v_code.merchant_id, v_code.branch_id, p_fingerprint,
    v_code.kind, 'success', 'activated');

  return jsonb_build_object('ok', true, 'registration', v_registration);
end;
$$;

-- Backwards-compatible four-argument wrapper: older callers keep their
-- exception-based contract, while the gateway uses v2 and structured errors.
create or replace function public.redeem_activation_code(
  p_code text,
  p_device_name text,
  p_fingerprint text,
  p_platform text
) returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_result jsonb;
begin
  v_result := public.redeem_activation_code_v2(
    p_code, p_device_name, p_fingerprint, p_platform, null, null);
  if coalesce((v_result ->> 'ok')::boolean, false) is not true then
    raise exception '%', coalesce(v_result ->> 'error', 'activation failed');
  end if;
  return jsonb_build_object('registration', v_result -> 'registration');
end;
$$;

-- ---------------------------------------------------------------------------
-- Operator issuance and cancellation. The plaintext code is returned once;
-- the database stores only its hash and last four display characters.
-- ---------------------------------------------------------------------------

drop function if exists public.admin_issue_activation_code(text, uuid, uuid, integer);

create or replace function public.admin_issue_activation_code(
  p_actor text,
  p_merchant uuid,
  p_branch uuid,
  p_expires_hours integer default 48,
  p_kind public.activation_code_kind default 'operational',
  p_max_attempts integer default 5,
  p_target_device uuid default null
) returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_code text;
  v_hash text;
  v_prefix text;
  v_hex text;
  v_expires timestamptz;
  v_code_id uuid;
  v_target uuid;
begin
  if coalesce(btrim(p_actor), '') = '' then
    raise exception 'operator is required';
  end if;
  if p_kind is null then
    raise exception 'activation kind is required';
  end if;
  if p_expires_hours < 1 or p_expires_hours > 24 * 30 then
    raise exception 'activation code lifetime is out of range';
  end if;
  if p_max_attempts < 1 or p_max_attempts > 100 then
    raise exception 'activation attempt limit is out of range';
  end if;
  if not exists (
    select 1 from public.branches b
    join public.merchants m on m.id = b.merchant_id
    where b.id = p_branch and b.merchant_id = p_merchant
      and b.status = 'active' and m.status = 'active'
  ) then
    raise exception 'branch is not active for this merchant';
  end if;
  if not exists (
    select 1 from public.subscriptions
    where merchant_id = p_merchant and status = 'active'
  ) then
    raise exception 'merchant subscription is not active';
  end if;

  if p_kind = 'replacement' then
    if p_target_device is not null then
      select id into v_target
      from public.devices
      where id = p_target_device
        and merchant_id = p_merchant
        and branch_id = p_branch
        and status = 'active'
        and role = 'writer';
    else
      select id into v_target
      from public.devices
      where merchant_id = p_merchant
        and branch_id = p_branch
        and status = 'active'
        and role = 'writer'
      order by activated_at desc
      limit 1;
    end if;
    if v_target is null then
      raise exception 'replacement requires an active writer device';
    end if;
  end if;

  v_prefix := case p_kind
    when 'owner_pairing' then 'OWN-'
    when 'replacement' then 'REP-'
    else 'MBOS-'
  end;

  loop
    v_hex := upper(encode(extensions.gen_random_bytes(10), 'hex'));
    v_code := v_prefix
      || substr(v_hex, 1, 4) || '-' || substr(v_hex, 5, 4) || '-'
      || substr(v_hex, 9, 4) || '-' || substr(v_hex, 13, 4) || '-'
      || substr(v_hex, 17, 4);
    v_hash := public.activation_code_hash(v_code);
    exit when not exists (
      select 1 from public.activation_codes where code_hash = v_hash
    );
  end loop;

  v_expires := now() + make_interval(hours => p_expires_hours);
  insert into public.activation_codes
    (code_hash, code_last4, merchant_id, branch_id, expires_at, kind,
     status, max_attempts, created_by, target_device_id)
  values
    (v_hash, right(v_code, 4), p_merchant, p_branch, v_expires, p_kind,
     'issued', p_max_attempts, p_actor, v_target)
  returning id into v_code_id;

  perform public.admin_audit_log(
    p_actor, 'activation_code_issued', p_merchant,
    jsonb_build_object(
      'code_id', v_code_id,
      'branch_id', p_branch,
      'kind', p_kind,
      'expires_at', v_expires,
      'max_attempts', p_max_attempts,
      'target_device_id', v_target
    )
  );

  return jsonb_build_object(
    'code_id', v_code_id,
    'code', v_code,
    'qr_payload', v_code,
    'code_last4', right(v_code, 4),
    'kind', p_kind,
    'expires_at', v_expires,
    'max_attempts', p_max_attempts,
    'target_device_id', v_target
  );
end;
$$;

create or replace function public.admin_cancel_activation_code(
  p_actor text,
  p_code_id uuid,
  p_reason text default null
) returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_code public.activation_codes;
  v_cancelled_at timestamptz;
begin
  if coalesce(btrim(p_actor), '') = '' then
    raise exception 'operator is required';
  end if;

  select * into v_code
  from public.activation_codes
  where id = p_code_id
  for update;
  if not found then
    raise exception 'activation code not found';
  end if;
  if v_code.status = 'consumed' then
    raise exception 'a consumed activation code cannot be cancelled';
  end if;
  if v_code.status = 'cancelled' then
    return jsonb_build_object(
      'code_id', v_code.id,
      'status', 'cancelled',
      'cancelled_at', v_code.cancelled_at
    );
  end if;

  v_cancelled_at := now();
  update public.activation_codes
  set status = 'cancelled',
      cancelled_at = v_cancelled_at,
      cancelled_by = p_actor
  where id = p_code_id;

  perform public.admin_audit_log(
    p_actor, 'activation_code_cancelled', v_code.merchant_id,
    jsonb_build_object(
      'code_id', v_code.id,
      'branch_id', v_code.branch_id,
      'kind', v_code.kind,
      'reason', nullif(btrim(coalesce(p_reason, '')), '')
    )
  );

  return jsonb_build_object(
    'code_id', v_code.id,
    'status', 'cancelled',
    'cancelled_at', v_cancelled_at
  );
end;
$$;

create or replace function public.admin_get_merchant(p_merchant uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_result jsonb;
begin
  if not exists (select 1 from public.merchants where id = p_merchant) then
    raise exception 'merchant not found';
  end if;

  select jsonb_build_object(
    'merchant', (
      select to_jsonb(m) from public.merchants m where m.id = p_merchant
    ),
    'subscription', coalesce(
      (select to_jsonb(s) from public.subscriptions s
       where s.merchant_id = p_merchant),
      'null'::jsonb),
    'branches', coalesce((
      select jsonb_agg(jsonb_build_object(
        'branch', to_jsonb(b),
        'devices', coalesce((
          select jsonb_agg(jsonb_build_object(
            'id', d.id,
            'device_name', d.device_name,
            'platform', d.platform,
            'role', d.role,
            'writer_id', d.writer_id,
            'status', d.status,
            'activated_at', d.activated_at,
            'last_sync_at', d.last_sync_at,
            'retired_at', d.retired_at,
            'retired_reason', d.retired_reason,
            'replaced_by_device_id', d.replaced_by_device_id,
            'writer_epoch', (
              select max(e.epoch) from sync.writer_epochs e
              where e.device_id = d.id and e.branch_id = d.branch_id
                and e.status = 'active'
            )
          ) order by d.activated_at)
          from public.devices d where d.branch_id = b.id
        ), '[]'::jsonb)
      ) order by b.code)
      from public.branches b where b.merchant_id = p_merchant
    ), '[]'::jsonb),
    'payments', coalesce((
      select jsonb_agg(to_jsonb(p) order by p.recorded_at desc)
      from public.subscription_payments p where p.merchant_id = p_merchant
    ), '[]'::jsonb),
    'activation_codes', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', c.id,
        'kind', c.kind,
        'status', c.status,
        'code_last4', c.code_last4,
        'expires_at', c.expires_at,
        'attempt_count', c.attempt_count,
        'max_attempts', c.max_attempts,
        'created_at', c.created_at,
        'created_by', c.created_by,
        'consumed_at', c.consumed_at,
        'consumed_device_id', c.consumed_device_id,
        'cancelled_at', c.cancelled_at,
        'cancelled_by', c.cancelled_by,
        'target_device_id', c.target_device_id
      ) order by c.created_at desc)
      from public.activation_codes c where c.merchant_id = p_merchant
    ), '[]'::jsonb),
    'audit_logs', coalesce((
      select jsonb_agg(to_jsonb(a) order by a.created_at desc)
      from (
        select * from public.admin_audit_logs
        where merchant_id = p_merchant
        order by created_at desc
        limit 50
      ) a
    ), '[]'::jsonb)
  ) into v_result;
  return v_result;
end;
$$;

-- ---------------------------------------------------------------------------
-- Owner plane: only an active owner device may resolve decisions or replace
-- writers, and replacement is branch-serialized with a new branch epoch.
-- ---------------------------------------------------------------------------

-- 0003 aggregated `x.status` over a jsonb array element, which fails at plan
-- time; replacement calls this helper for the open-shift guard.
create or replace function sync.pull_shifts(p_merchant uuid, p_branch uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(
    (
      select jsonb_agg(state.value ->> 'status')
      from sync.bundles b
      cross join lateral jsonb_array_elements(
        coalesce(b.payload -> 'shift_states', '[]'::jsonb)
      ) as state(value)
      where b.merchant_id = p_merchant
        and b.branch_id = p_branch
        and b.action in ('shift.open', 'shift.close')
    ),
    '[]'::jsonb
  );
$$;

create or replace function owner.resolve_decision(
  p_request_id uuid,
  p_decision text,
  p_reviewer_id text,
  p_note text default null
) returns jsonb
language plpgsql
security definer
set search_path = owner
as $$
declare
  v_row owner.decision_requests;
  v_reviewer_merchant uuid;
begin
  if p_decision not in ('approved', 'rejected') then
    raise exception 'unsupported decision outcome';
  end if;
  if p_decision = 'rejected' and coalesce(trim(p_note), '') = '' then
    raise exception 'a rejection requires a reason';
  end if;

  select d.merchant_id into v_reviewer_merchant
    from public.devices d
    where d.id = (nullif(current_setting('request.jwt.claims', true)::jsonb ->> 'device_id', '')::uuid)
      and d.status = 'active'
      and d.role = 'owner';

  update owner.decision_requests
    set status = p_decision,
        reviewer_id = p_reviewer_id,
        reason = p_note,
        resolved_at = now()
    where id = p_request_id
      and status = 'pending'
      and merchant_id = v_reviewer_merchant
    returning * into v_row;

  if not found then
    -- Distinguish scope errors from double decisions for the client.
    select * into v_row from owner.decision_requests where id = p_request_id;
    if not found then
      raise exception 'decision request not found';
    end if;
    if v_reviewer_merchant is null then
      raise exception 'an active owner device is required';
    end if;
    if v_row.merchant_id <> v_reviewer_merchant then
      raise exception 'decision request belongs to another merchant';
    end if;
    raise exception 'decision request was already resolved';
  end if;

  return jsonb_build_object(
    'id', v_row.id,
    'status', v_row.status,
    'reviewer_id', v_row.reviewer_id,
    'resolved_at', v_row.resolved_at
  );
end;
$$;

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
set search_path = owner, sync, public
as $$
declare
  v_open_shifts integer;
  v_pending_bundles bigint;
  v_new_writer uuid;
  v_new_device public.devices;
  v_branch public.branches;
  v_caller uuid;
  v_epoch integer;
begin
  select d.merchant_id into v_caller
    from public.devices d
    where d.id = (nullif(current_setting('request.jwt.claims', true)::jsonb ->> 'device_id', '')::uuid)
      and d.status = 'active'
      and d.role = 'owner';
  if v_caller is null or v_caller <> p_merchant then
    raise exception 'an active owner device is required';
  end if;

  -- Serialize replacement with activation/replacement on the branch.
  select * into v_branch
    from public.branches
    where id = p_branch and merchant_id = p_merchant
    for update;
  if not found then
    raise exception 'branch not found for merchant';
  end if;

  if not exists (
    select 1 from public.devices
    where id = p_old_device
      and merchant_id = p_merchant
      and branch_id = p_branch
      and status = 'active'
      and role = 'writer'
  ) then
    raise exception 'device is not the active writer for this branch';
  end if;

  select count(*) into v_open_shifts
    from jsonb_array_elements_text(
      coalesce(sync.pull_shifts(p_merchant, p_branch), '[]'::jsonb)
    ) s
    where s = 'open';
  if v_open_shifts > 0 and not p_emergency then
    raise exception 'close the branch shift before replacing the writer';
  end if;

  select count(*) into v_pending_bundles
    from sync.bundles b
    where b.merchant_id = p_merchant
      and b.branch_id = p_branch
      and b.device_id = p_old_device
      and b.sequence > coalesce((
        select last_sequence from sync.read_pointers
          where merchant_id = p_merchant and branch_id = p_branch
      ), 0);
  if v_pending_bundles > 0 and not p_emergency then
    raise exception 'drain the pending outbox before replacing the writer';
  end if;

  update sync.writer_epochs
    set status = 'retired', retired_at = now(), retired_reason = 'owner_replacement'
    where merchant_id = p_merchant and branch_id = p_branch
      and device_id = p_old_device and status = 'active';

  update public.devices
    set status = 'replaced',
        retired_at = now(),
        retired_reason = 'owner_replacement'
    where id = p_old_device and merchant_id = p_merchant;

  update public.writer_identities
    set status = 'retired',
        retired_at = now(),
        retired_reason = 'owner_replacement'
    where merchant_id = p_merchant and branch_id = p_branch
      and status = 'active';

  insert into public.writer_identities (merchant_id, branch_id)
    values (p_merchant, p_branch)
    returning id into v_new_writer;

  insert into public.devices
    (merchant_id, branch_id, fingerprint, device_name, platform, writer_id, role)
    values
    (p_merchant, p_branch, p_new_fingerprint, p_new_device_name,
     coalesce(p_new_platform, 'unknown'), v_new_writer, 'writer')
    returning * into v_new_device;

  update public.devices
    set replaced_by_device_id = v_new_device.id
    where id = p_old_device;

  v_epoch := v_branch.writer_epoch + 1;
  update public.branches set writer_epoch = v_epoch where id = p_branch;

  insert into sync.writer_epochs
    (merchant_id, device_id, branch_id, epoch, status)
    values (p_merchant, v_new_device.id, p_branch, v_epoch, 'active');

  return jsonb_build_object(
    'device_id', v_new_device.id,
    'writer_id', v_new_writer,
    'writer_epoch', v_epoch,
    'retired_device', p_old_device,
    'emergency', p_emergency
  );
end;
$$;

-- Direct SQL protection for posting bundles: an owner device or retired epoch
-- cannot write bundles even when bypassing sync.push_bundle.
create or replace function sync.guard_bundle_writer()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_device public.devices;
begin
  select * into v_device
    from public.devices d
    where d.id = new.device_id;

  if v_device.id is null
     or v_device.merchant_id <> new.merchant_id
     or v_device.branch_id <> new.branch_id
     or v_device.status <> 'active'
     or v_device.role <> 'writer' then
    raise exception 'bundle writer scope is invalid';
  end if;

  if not exists (
    select 1 from sync.writer_epochs e
    where e.merchant_id = new.merchant_id
      and e.branch_id = new.branch_id
      and e.device_id = new.device_id
      and e.epoch = new.writer_epoch
      and e.status = 'active'
  ) then
    raise exception 'bundle writer epoch is not active for the branch';
  end if;

  return new;
end;
$$;

create trigger bundles_guard_writer
  before insert on sync.bundles
  for each row execute function sync.guard_bundle_writer();

-- ---------------------------------------------------------------------------
-- Privileges and RLS for the new activation tables and RPCs.
-- ---------------------------------------------------------------------------

alter table public.activation_attempts enable row level security;
alter table public.activation_registrations enable row level security;
alter table public.device_reconciliation_audit enable row level security;

revoke all on public.activation_attempts from public, anon, authenticated;
revoke all on public.activation_registrations from public, anon, authenticated;
revoke all on public.device_reconciliation_audit from public, anon, authenticated;

revoke execute on function public.activation_code_hash(text) from public, anon, authenticated;
revoke execute on function sync.pull_shifts(uuid, uuid) from public, anon, authenticated;
revoke execute on function public.activation_error(text, text, boolean) from public, anon, authenticated;
revoke execute on function public.log_activation_attempt(uuid, uuid, uuid, text, public.activation_code_kind, text, text) from public, anon, authenticated;
revoke execute on function public.build_activation_registration(uuid) from public, anon, authenticated;
revoke execute on function public.redeem_activation_code_v2(text, text, text, text, text, public.activation_code_kind) from public, anon, authenticated;
revoke execute on function public.admin_issue_activation_code(text, uuid, uuid, integer, public.activation_code_kind, integer, uuid) from public, anon, authenticated;
revoke execute on function public.admin_cancel_activation_code(text, uuid, text) from public, anon, authenticated;

grant execute on function public.redeem_activation_code_v2(text, text, text, text, text, public.activation_code_kind) to service_role;
grant execute on function public.admin_issue_activation_code(text, uuid, uuid, integer, public.activation_code_kind, integer, uuid) to service_role;
grant execute on function public.admin_cancel_activation_code(text, uuid, text) to service_role;

-- Owner functions stay callable by authenticated devices; the role check in
-- the body enforces that only active owner devices can use them.
grant execute on function owner.resolve_decision(uuid, text, text, text) to authenticated;
grant execute on function owner.replace_writer(uuid, uuid, uuid, text, text, text, boolean) to authenticated;
