-- 0012: Admin Control Plane v2 (C1-C3).
--
-- Forward-only migration implementing:
--   C1: Operator accounts with 5 RBAC roles, scoped/time-limited support access
--       grants, redacted append-only audit logs with actor/role/target/reason/
--       before/after/request_id.
--   C2: Extended merchant/branch metadata & archival, full subscription lifecycle
--       transitions, idempotent payment + extension RPC, device rename/revoke/
--       reassign (single-active-writer preserved), app_version tracking.
--   C3: Operator targeted messages, sanitized error reports, support tickets &
--       scoped attachment checks, 5-level feature flags (branch > merchant >
--       preset > plan > global), fleet KPIs, and deduplicated non-PII PRD §7
--       telemetry events.
--
-- Every RPC here is service_role-only. The gateway verifies Supabase Auth JWT,
-- AAL2 MFA assurance, operator role permissions, and tenant boundaries first.

create schema if not exists admin;

-- ---------------------------------------------------------------------------
-- C1: Operators, Support Access Grants, Append-Only Audit Extensions
-- ---------------------------------------------------------------------------

create table if not exists admin.operators (
  user_id uuid primary key,
  email text not null unique,
  display_name text not null,
  role text not null check (role in (
    'super_admin',
    'billing_admin',
    'support_admin',
    'operations_admin',
    'read_only_admin'
  )),
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists admin.support_access_grants (
  id uuid primary key default gen_random_uuid(),
  operator_user_id uuid not null references admin.operators(user_id) on delete cascade,
  merchant_id uuid not null references public.merchants on delete cascade,
  branch_id uuid null references public.branches on delete cascade,
  allowed_fields text[] not null default '{}',
  reason text not null,
  approved_by uuid not null references admin.operators(user_id),
  expires_at timestamptz not null,
  revoked_at timestamptz null,
  created_at timestamptz not null default now()
);

create index if not exists support_grants_lookup
  on admin.support_access_grants (operator_user_id, merchant_id, expires_at);

alter table public.admin_audit_logs
  add column if not exists actor_user_id uuid,
  add column if not exists actor_role text,
  add column if not exists target_type text,
  add column if not exists target_id text,
  add column if not exists reason text,
  add column if not exists before_state jsonb,
  add column if not exists after_state jsonb,
  add column if not exists request_id text;

create or replace function admin.prevent_audit_mutation()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  raise exception 'admin_audit_logs is append-only';
end;
$$;

drop trigger if exists trg_admin_audit_append_only on public.admin_audit_logs;
create trigger trg_admin_audit_append_only
  before update or delete on public.admin_audit_logs
  for each row execute function admin.prevent_audit_mutation();

create or replace function admin.redact_jsonb(p_data jsonb)
returns jsonb
language plpgsql
immutable
set search_path = ''
as $$
declare
  v_result jsonb := '{}'::jsonb;
  v_key text;
  v_val jsonb;
  v_sensitive text[] := array[
    'code', 'qr_payload', 'pin', 'pin_hash', 'device_token',
    'signing_key', 'access_token', 'refresh_token', 'password',
    'customer_phone', 'customer_name', 'customer_address', 'secret'
  ];
begin
  if p_data is null then
    return null;
  end if;
  if jsonb_typeof(p_data) = 'array' then
    return (
      select coalesce(jsonb_agg(admin.redact_jsonb(elem)), '[]'::jsonb)
      from jsonb_array_elements(p_data) as elem
    );
  end if;
  if jsonb_typeof(p_data) <> 'object' then
    return p_data;
  end if;
  for v_key, v_val in select key, value from jsonb_each(p_data) loop
    if lower(v_key) = any(v_sensitive) then
      v_result := v_result || jsonb_build_object(v_key, '[REDACTED]');
    else
      v_result := v_result || jsonb_build_object(v_key, admin.redact_jsonb(v_val));
    end if;
  end loop;
  return v_result;
end;
$$;

create or replace function admin.write_audit(
  p_actor_user_id uuid,
  p_actor_email text,
  p_actor_role text,
  p_action text,
  p_merchant_id uuid,
  p_target_type text,
  p_target_id text,
  p_reason text default null,
  p_before jsonb default null,
  p_after jsonb default null,
  p_request_id text default null,
  p_details jsonb default '{}'::jsonb
) returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_id uuid := pg_catalog.gen_random_uuid();
begin
  insert into public.admin_audit_logs (
    id, actor, actor_user_id, actor_role, action, merchant_id,
    target_type, target_id, reason, before_state, after_state,
    request_id, details
  ) values (
    v_id,
    coalesce(nullif(trim(p_actor_email), ''), p_actor_user_id::text, 'operator'),
    p_actor_user_id,
    p_actor_role,
    p_action,
    p_merchant_id,
    p_target_type,
    p_target_id,
    nullif(trim(coalesce(p_reason, '')), ''),
    admin.redact_jsonb(p_before),
    admin.redact_jsonb(p_after),
    nullif(trim(coalesce(p_request_id, '')), ''),
    coalesce(admin.redact_jsonb(p_details), '{}'::jsonb)
  );
  return v_id;
end;
$$;

create or replace function admin.resolve_operator(p_user_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_op admin.operators;
begin
  select * into v_op from admin.operators
  where user_id = p_user_id and is_active = true;
  if not found then
    return null;
  end if;
  return to_jsonb(v_op);
end;
$$;

create or replace function admin.has_support_grant(
  p_operator_user_id uuid,
  p_merchant_id uuid,
  p_branch_id uuid default null,
  p_field text default null
) returns boolean
language plpgsql
security definer
set search_path = ''
as $$
begin
  return exists (
    select 1 from admin.support_access_grants g
    where g.operator_user_id = p_operator_user_id
      and g.merchant_id = p_merchant_id
      and g.revoked_at is null
      and g.expires_at > pg_catalog.now()
      and (g.branch_id is null or g.branch_id = p_branch_id)
      and (p_field is null or p_field = any(g.allowed_fields) or '*' = any(g.allowed_fields))
  );
end;
$$;

create or replace function admin.create_support_grant(
  p_actor_user_id uuid,
  p_actor_email text,
  p_actor_role text,
  p_operator_user_id uuid,
  p_merchant_id uuid,
  p_branch_id uuid default null,
  p_allowed_fields text[] default array['metadata'],
  p_reason text default null,
  p_duration_minutes integer default 60,
  p_request_id text default null
) returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_grant admin.support_access_grants;
begin
  if coalesce(trim(p_reason), '') = '' then
    raise exception 'support grant requires a reason';
  end if;
  if p_duration_minutes < 1 or p_duration_minutes > 1440 then
    raise exception 'support grant duration must be between 1 and 1440 minutes';
  end if;
  insert into admin.support_access_grants (
    operator_user_id, merchant_id, branch_id, allowed_fields,
    reason, approved_by, expires_at
  ) values (
    p_operator_user_id, p_merchant_id, p_branch_id,
    coalesce(p_allowed_fields, array['metadata']),
    trim(p_reason), p_actor_user_id,
    pg_catalog.now() + make_interval(mins => p_duration_minutes)
  ) returning * into v_grant;

  perform admin.write_audit(
    p_actor_user_id, p_actor_email, p_actor_role, 'support_grant_created',
    p_merchant_id, 'support_grant', v_grant.id::text, p_reason,
    null, to_jsonb(v_grant), p_request_id
  );
  return to_jsonb(v_grant);
end;
$$;

create or replace function admin.revoke_support_grant(
  p_actor_user_id uuid,
  p_actor_email text,
  p_actor_role text,
  p_grant_id uuid,
  p_reason text default null,
  p_request_id text default null
) returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_before admin.support_access_grants;
  v_after admin.support_access_grants;
begin
  select * into v_before from admin.support_access_grants where id = p_grant_id for update;
  if not found then
    raise exception 'support grant not found';
  end if;
  update admin.support_access_grants
  set revoked_at = pg_catalog.now()
  where id = p_grant_id
  returning * into v_after;

  perform admin.write_audit(
    p_actor_user_id, p_actor_email, p_actor_role, 'support_grant_revoked',
    v_after.merchant_id, 'support_grant', v_after.id::text, p_reason,
    to_jsonb(v_before), to_jsonb(v_after), p_request_id
  );
  return to_jsonb(v_after);
end;
$$;

-- ---------------------------------------------------------------------------
-- C2: Merchant / Branch / Subscription / Payment Idempotency / Device Mgmt
-- ---------------------------------------------------------------------------

alter table public.merchants
  add column if not exists owner_name text,
  add column if not exists email text,
  add column if not exists address text,
  add column if not exists plan_code text not null default 'starter',
  add column if not exists archived_at timestamptz;

alter table public.merchants drop constraint if exists merchants_status_check;
alter table public.merchants add constraint merchants_status_check
  check (status in ('active', 'suspended', 'archived'));

alter table public.branches
  add column if not exists manager_name text,
  add column if not exists address text,
  add column if not exists phone text,
  add column if not exists operating_mode text not null default 'pos',
  add column if not exists shift_policy text not null default 'standard',
  add column if not exists archived_at timestamptz;

alter table public.branches drop constraint if exists branches_status_check;
alter table public.branches add constraint branches_status_check
  check (status in ('active', 'suspended', 'archived'));

alter table public.subscriptions
  add column if not exists plan_code text not null default 'starter',
  add column if not exists status_reason text,
  add column if not exists trial_ends_at timestamptz,
  add column if not exists restricted_at timestamptz;

alter table public.subscriptions drop constraint if exists subscriptions_status_check;
alter table public.subscriptions add constraint subscriptions_status_check
  check (status in ('trial', 'active', 'grace', 'restricted', 'suspended', 'cancelled'));

alter table public.subscription_payments
  add column if not exists idempotency_key text,
  add column if not exists request_hash text;

create unique index if not exists subscription_payments_idempotency
  on public.subscription_payments (merchant_id, idempotency_key)
  where idempotency_key is not null;

alter table public.devices
  add column if not exists app_version text,
  add column if not exists assigned_at timestamptz;

-- Supersede get_device_licence to honour trial / grace / restricted / archived.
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

  select status into v_merchant_status from public.merchants where id = v_device.merchant_id;
  select status into v_branch_status from public.branches where id = v_device.branch_id;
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

  if v_period_end is null then
    select expires_at into v_period_end
      from public.entitlements where device_id = v_device.id;
  end if;
  v_valid_until := coalesce(v_period_end, pg_catalog.now());

  v_status := case
    when v_device.status <> 'active'
      or coalesce(v_branch_status, '') <> 'active'
      or coalesce(v_merchant_status, '') <> 'active'
      or coalesce(v_sub_status, 'active') not in ('trial', 'active', 'grace')
      or (v_device.role = 'writer' and v_epoch is null)
    then 'suspended'
    else 'active'
  end;

  v_grace_until := case
    when v_status = 'active' and coalesce(v_sub_status, 'active') in ('trial', 'active')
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
    'raw_subscription_status', coalesce(v_sub_status, 'active'),
    'valid_until', v_valid_until,
    'offline_grace_until', v_grace_until,
    'issued_at', pg_catalog.now()
  );
end;
$$;

create or replace function admin.update_merchant_v2(
  p_actor_user_id uuid,
  p_actor_email text,
  p_actor_role text,
  p_merchant_id uuid,
  p_business_name text default null,
  p_contact_name text default null,
  p_phone text default null,
  p_owner_name text default null,
  p_email text default null,
  p_address text default null,
  p_plan_code text default null,
  p_status text default null,
  p_reason text default null,
  p_request_id text default null
) returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_before public.merchants;
  v_after public.merchants;
begin
  select * into v_before from public.merchants where id = p_merchant_id for update;
  if not found then
    raise exception 'merchant not found';
  end if;
  if p_status is not null and p_status not in ('active', 'suspended', 'archived') then
    raise exception 'unsupported merchant status';
  end if;
  if p_status in ('suspended', 'archived') and coalesce(trim(p_reason), '') = '' then
    raise exception 'status change requires a reason';
  end if;

  update public.merchants
  set business_name = coalesce(nullif(trim(p_business_name), ''), business_name),
      contact_name = case when p_contact_name is null then contact_name else nullif(trim(p_contact_name), '') end,
      phone = case when p_phone is null then phone else nullif(trim(p_phone), '') end,
      owner_name = case when p_owner_name is null then owner_name else nullif(trim(p_owner_name), '') end,
      email = case when p_email is null then email else nullif(trim(p_email), '') end,
      address = case when p_address is null then address else nullif(trim(p_address), '') end,
      plan_code = coalesce(nullif(trim(p_plan_code), ''), plan_code),
      status = coalesce(p_status, status),
      archived_at = case
        when p_status = 'archived' then coalesce(archived_at, pg_catalog.now())
        when p_status = 'active' then null
        else archived_at
      end
  where id = p_merchant_id
  returning * into v_after;

  perform admin.write_audit(
    p_actor_user_id, p_actor_email, p_actor_role, 'merchant_updated_v2',
    p_merchant_id, 'merchant', p_merchant_id::text, p_reason,
    to_jsonb(v_before), to_jsonb(v_after), p_request_id
  );
  return to_jsonb(v_after);
end;
$$;

create or replace function admin.update_branch_v2(
  p_actor_user_id uuid,
  p_actor_email text,
  p_actor_role text,
  p_merchant_id uuid,
  p_branch_id uuid,
  p_name text default null,
  p_manager_name text default null,
  p_address text default null,
  p_phone text default null,
  p_operating_mode text default null,
  p_shift_policy text default null,
  p_status text default null,
  p_reason text default null,
  p_request_id text default null
) returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_before public.branches;
  v_after public.branches;
begin
  select * into v_before from public.branches
  where id = p_branch_id and merchant_id = p_merchant_id for update;
  if not found then
    raise exception 'branch not found';
  end if;
  if p_status is not null and p_status not in ('active', 'suspended', 'archived') then
    raise exception 'unsupported branch status';
  end if;

  update public.branches
  set name = coalesce(nullif(trim(p_name), ''), name),
      manager_name = case when p_manager_name is null then manager_name else nullif(trim(p_manager_name), '') end,
      address = case when p_address is null then address else nullif(trim(p_address), '') end,
      phone = case when p_phone is null then phone else nullif(trim(p_phone), '') end,
      operating_mode = coalesce(nullif(trim(p_operating_mode), ''), operating_mode),
      shift_policy = coalesce(nullif(trim(p_shift_policy), ''), shift_policy),
      status = coalesce(p_status, status),
      archived_at = case
        when p_status = 'archived' then coalesce(archived_at, pg_catalog.now())
        when p_status = 'active' then null
        else archived_at
      end
  where id = p_branch_id and merchant_id = p_merchant_id
  returning * into v_after;

  perform admin.write_audit(
    p_actor_user_id, p_actor_email, p_actor_role, 'branch_updated_v2',
    p_merchant_id, 'branch', p_branch_id::text, p_reason,
    to_jsonb(v_before), to_jsonb(v_after), p_request_id
  );
  return to_jsonb(v_after);
end;
$$;

create or replace function admin.transition_subscription(
  p_actor_user_id uuid,
  p_actor_email text,
  p_actor_role text,
  p_merchant_id uuid,
  p_action text,
  p_reason text default null,
  p_period_days integer default null,
  p_grace_days integer default null,
  p_plan_code text default null,
  p_request_id text default null
) returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_before public.subscriptions;
  v_after public.subscriptions;
  v_next_status text;
  v_next_end timestamptz;
  v_next_grace integer;
  v_next_plan text;
begin
  if not exists (select 1 from public.merchants where id = p_merchant_id) then
    raise exception 'merchant not found';
  end if;
  if p_action in ('grace', 'restrict', 'suspend', 'cancel') and coalesce(trim(p_reason), '') = '' then
    raise exception 'subscription action requires a reason';
  end if;

  select * into v_before from public.subscriptions
  where merchant_id = p_merchant_id for update;
  if not found then
    insert into public.subscriptions (merchant_id, status, current_period_end, grace_days)
    values (p_merchant_id, 'trial', pg_catalog.now() + interval '14 days', 7)
    returning * into v_before;
  end if;

  v_next_status := v_before.status;
  v_next_end := v_before.current_period_end;
  v_next_grace := coalesce(p_grace_days, v_before.grace_days);
  v_next_plan := coalesce(nullif(trim(p_plan_code), ''), v_before.plan_code);

  case p_action
    when 'trial' then
      v_next_status := 'trial';
      v_next_end := pg_catalog.now() + make_interval(days => greatest(1, coalesce(p_period_days, 14)));
    when 'extend' then
      v_next_end := greatest(v_before.current_period_end, pg_catalog.now())
        + make_interval(days => greatest(1, coalesce(p_period_days, 30)));
    when 'activate', 'reactivate' then
      v_next_status := 'active';
      if p_period_days is not null and p_period_days > 0 then
        v_next_end := greatest(v_before.current_period_end, pg_catalog.now())
          + make_interval(days => p_period_days);
      end if;
    when 'change_plan' then
      if nullif(trim(coalesce(p_plan_code, '')), '') is null then
        raise exception 'plan_code is required';
      end if;
      v_next_plan := trim(p_plan_code);
    when 'grace' then
      v_next_status := 'grace';
      v_next_grace := greatest(0, least(30, coalesce(p_grace_days, v_before.grace_days)));
    when 'restrict' then
      v_next_status := 'restricted';
    when 'suspend' then
      v_next_status := 'suspended';
    when 'cancel' then
      v_next_status := 'cancelled';
    else
      raise exception 'unsupported subscription action: %', p_action;
  end case;

  update public.subscriptions
  set status = v_next_status,
      current_period_end = v_next_end,
      grace_days = v_next_grace,
      plan_code = v_next_plan,
      status_reason = nullif(trim(coalesce(p_reason, '')), ''),
      trial_ends_at = case when p_action = 'trial' then v_next_end else trial_ends_at end,
      restricted_at = case when p_action = 'restrict' then pg_catalog.now() else restricted_at end,
      updated_at = pg_catalog.now(),
      updated_by = coalesce(nullif(trim(p_actor_email), ''), p_actor_user_id::text)
  where merchant_id = p_merchant_id
  returning * into v_after;

  if p_action = 'change_plan' then
    update public.merchants set plan_code = v_next_plan where id = p_merchant_id;
  end if;

  perform admin.write_audit(
    p_actor_user_id, p_actor_email, p_actor_role, 'subscription_' || p_action,
    p_merchant_id, 'subscription', p_merchant_id::text, p_reason,
    to_jsonb(v_before), to_jsonb(v_after), p_request_id
  );
  return to_jsonb(v_after);
end;
$$;

create or replace function admin.record_payment_idempotent(
  p_actor_user_id uuid,
  p_actor_email text,
  p_actor_role text,
  p_merchant_id uuid,
  p_amount_minor bigint,
  p_method text,
  p_period_days integer,
  p_currency text default 'EGP',
  p_notes text default null,
  p_idempotency_key text default null,
  p_request_id text default null
) returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_key text := nullif(trim(coalesce(p_idempotency_key, '')), '');
  v_curr text := coalesce(nullif(trim(p_currency), ''), 'EGP');
  v_hash text := pg_catalog.encode(
    extensions.digest(
      p_merchant_id::text || '|' || p_amount_minor::text || '|' || v_curr || '|' || trim(coalesce(p_method, '')) || '|' || p_period_days::text,
      'sha256'
    ),
    'hex'
  );
  v_existing public.subscription_payments;
  v_sub public.subscriptions;
  v_start timestamptz;
  v_end timestamptz;
  v_payment_id uuid := pg_catalog.gen_random_uuid();
  v_actor text := coalesce(nullif(trim(p_actor_email), ''), p_actor_user_id::text, 'operator');
begin
  if p_amount_minor <= 0 or p_period_days < 1 or p_period_days > 3660 or coalesce(trim(p_method), '') = '' then
    raise exception 'invalid payment parameters';
  end if;
  if not exists (select 1 from public.merchants where id = p_merchant_id) then
    raise exception 'merchant not found';
  end if;

  if v_key is not null then
    select * into v_existing from public.subscription_payments
    where merchant_id = p_merchant_id and idempotency_key = v_key;
    if found then
      if v_existing.request_hash is distinct from v_hash then
        raise exception 'idempotency_conflict: payment key reused with different payload';
      end if;
      return jsonb_build_object(
        'payment_id', v_existing.id,
        'period_start', v_existing.period_start,
        'period_end', v_existing.period_end,
        'subscription_status', 'active',
        'duplicate', true
      );
    end if;
  end if;

  select * into v_sub from public.subscriptions where merchant_id = p_merchant_id for update;
  v_start := case
    when found and v_sub.status in ('active', 'trial') and v_sub.current_period_end > pg_catalog.now()
      then v_sub.current_period_end
    else pg_catalog.now()
  end;
  v_end := v_start + make_interval(days => p_period_days);

  insert into public.subscription_payments (
    id, merchant_id, amount_minor, currency, method, period_days,
    period_start, period_end, notes, recorded_by, idempotency_key, request_hash
  ) values (
    v_payment_id, p_merchant_id, p_amount_minor, v_curr, trim(p_method), p_period_days,
    v_start, v_end, p_notes, v_actor, v_key, v_hash
  );

  insert into public.subscriptions (
    merchant_id, status, current_period_start, current_period_end, updated_at, updated_by
  ) values (
    p_merchant_id, 'active', v_start, v_end, pg_catalog.now(), v_actor
  ) on conflict (merchant_id) do update set
    status = 'active',
    current_period_start = excluded.current_period_start,
    current_period_end = excluded.current_period_end,
    status_reason = null,
    updated_at = pg_catalog.now(),
    updated_by = excluded.updated_by;

  perform admin.write_audit(
    p_actor_user_id, v_actor, p_actor_role, 'payment_recorded',
    p_merchant_id, 'payment', v_payment_id::text, p_notes,
    null, jsonb_build_object('amount_minor', p_amount_minor, 'currency', v_curr, 'period_days', p_period_days, 'period_end', v_end),
    p_request_id
  );

  return jsonb_build_object(
    'payment_id', v_payment_id,
    'period_start', v_start,
    'period_end', v_end,
    'subscription_status', 'active',
    'duplicate', false
  );
end;
$$;

create or replace function admin.manage_device(
  p_actor_user_id uuid,
  p_actor_email text,
  p_actor_role text,
  p_merchant_id uuid,
  p_device_id uuid,
  p_action text,
  p_new_name text default null,
  p_target_branch_id uuid default null,
  p_reason text default null,
  p_request_id text default null
) returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_before public.devices;
  v_after public.devices;
  v_next_epoch integer;
begin
  select * into v_before from public.devices
  where id = p_device_id and merchant_id = p_merchant_id for update;
  if not found then
    raise exception 'device not found';
  end if;

  if p_action = 'rename' then
    if coalesce(trim(p_new_name), '') = '' then
      raise exception 'new device name is required';
    end if;
    update public.devices set device_name = trim(p_new_name)
    where id = p_device_id returning * into v_after;
  elsif p_action = 'revoke' then
    if coalesce(trim(p_reason), '') = '' then
      raise exception 'revoking a device requires a reason';
    end if;
    update sync.writer_epochs set status = 'retired'
    where merchant_id = p_merchant_id and device_id = p_device_id and status = 'active';
    update public.devices set status = 'revoked'
    where id = p_device_id returning * into v_after;
  elsif p_action = 'reassign' then
    if p_target_branch_id is null or coalesce(trim(p_reason), '') = '' then
      raise exception 'reassign requires target_branch_id and reason';
    end if;
    if not exists (
      select 1 from public.branches
      where id = p_target_branch_id and merchant_id = p_merchant_id and status = 'active'
    ) then
      raise exception 'target branch is not active for this merchant';
    end if;
    -- Retire old writer epoch on source branch so historical references remain intact.
    update sync.writer_epochs set status = 'retired'
    where merchant_id = p_merchant_id and device_id = p_device_id and status = 'active';
    -- Refuse if target branch already has an active writer epoch.
    if exists (
      select 1 from public.devices d
      join sync.writer_epochs e on e.device_id = d.id and e.status = 'active'
      where d.merchant_id = p_merchant_id and d.branch_id = p_target_branch_id and d.status = 'active'
    ) then
      raise exception 'branch_writer_exists';
    end if;
    select coalesce(max(epoch), 0) + 1 into v_next_epoch
    from sync.writer_epochs where merchant_id = p_merchant_id and device_id = p_device_id;
    update public.devices
    set branch_id = p_target_branch_id, status = 'active', assigned_at = pg_catalog.now()
    where id = p_device_id returning * into v_after;
    insert into sync.writer_epochs (merchant_id, device_id, epoch, status)
    values (p_merchant_id, p_device_id, v_next_epoch, 'active');
  else
    raise exception 'unsupported device action: %', p_action;
  end if;

  perform admin.write_audit(
    p_actor_user_id, p_actor_email, p_actor_role, 'device_' || p_action,
    p_merchant_id, 'device', p_device_id::text, p_reason,
    to_jsonb(v_before), to_jsonb(v_after), p_request_id
  );
  return to_jsonb(v_after);
end;
$$;

-- ---------------------------------------------------------------------------
-- C3: Operator Messages, Error Reports, Support Tickets, Feature Flags, KPIs,
--     and Deduplicated Non-PII Telemetry Events (PRD §7)
-- ---------------------------------------------------------------------------

create table if not exists admin.operator_messages (
  id uuid primary key default gen_random_uuid(),
  target_scope text not null check (target_scope in ('all', 'preset', 'merchant', 'branch')),
  target_merchant_id uuid null references public.merchants on delete cascade,
  target_branch_id uuid null references public.branches on delete cascade,
  target_preset text null,
  title text not null,
  body text not null,
  severity text not null default 'info' check (severity in ('info', 'warning', 'urgent')),
  expires_at timestamptz not null,
  created_by_user_id uuid null,
  created_at timestamptz not null default now()
);

create table if not exists admin.error_reports (
  id uuid primary key default gen_random_uuid(),
  merchant_id uuid not null references public.merchants on delete cascade,
  branch_id uuid null,
  device_id uuid null,
  fingerprint_hash text not null,
  app_version text not null default 'unknown',
  platform text not null default 'unknown',
  severity text not null default 'medium' check (severity in ('low', 'medium', 'high', 'critical')),
  status text not null default 'open' check (status in ('open', 'acknowledged', 'resolved', 'ignored')),
  message_sanitized text not null,
  stack_sanitized text null,
  occurrence_count integer not null default 1,
  first_seen_at timestamptz not null default now(),
  last_seen_at timestamptz not null default now(),
  unique (merchant_id, fingerprint_hash, app_version)
);

create table if not exists admin.support_tickets (
  id uuid primary key default gen_random_uuid(),
  merchant_id uuid not null references public.merchants on delete cascade,
  branch_id uuid null,
  error_report_id uuid null references admin.error_reports(id) on delete set null,
  subject text not null,
  description_sanitized text not null,
  status text not null default 'open' check (status in ('open', 'in_progress', 'waiting_merchant', 'resolved', 'closed')),
  priority text not null default 'normal' check (priority in ('low', 'normal', 'high', 'urgent')),
  assigned_to_user_id uuid null references admin.operators(user_id),
  operator_notes jsonb not null default '[]'::jsonb,
  attachments jsonb not null default '[]'::jsonb,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists admin.feature_flags (
  id uuid primary key default gen_random_uuid(),
  flag_key text not null,
  scope_type text not null check (scope_type in ('global', 'plan', 'preset', 'merchant', 'branch')),
  scope_value text not null default '',
  enabled boolean not null,
  updated_by_user_id uuid null,
  reason text null,
  updated_at timestamptz not null default now(),
  unique (flag_key, scope_type, scope_value)
);

create table if not exists admin.telemetry_events (
  id uuid primary key default gen_random_uuid(),
  event_id uuid not null,
  merchant_id uuid not null references public.merchants on delete cascade,
  branch_id uuid null,
  device_id uuid null,
  event_name text not null,
  metadata jsonb not null default '{}'::jsonb,
  occurred_at timestamptz not null default now(),
  received_at timestamptz not null default now(),
  unique (merchant_id, event_id)
);

create or replace function admin.create_message(
  p_actor_user_id uuid,
  p_actor_email text,
  p_actor_role text,
  p_target_scope text,
  p_title text,
  p_body text,
  p_expires_at timestamptz,
  p_severity text default 'info',
  p_target_merchant_id uuid default null,
  p_target_branch_id uuid default null,
  p_target_preset text default null,
  p_request_id text default null
) returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_msg admin.operator_messages;
begin
  insert into admin.operator_messages (
    target_scope, target_merchant_id, target_branch_id, target_preset,
    title, body, severity, expires_at, created_by_user_id
  ) values (
    p_target_scope, p_target_merchant_id, p_target_branch_id, p_target_preset,
    trim(p_title), trim(p_body), coalesce(p_severity, 'info'), p_expires_at, p_actor_user_id
  ) returning * into v_msg;

  perform admin.write_audit(
    p_actor_user_id, p_actor_email, p_actor_role, 'operator_message_created',
    p_target_merchant_id, 'operator_message', v_msg.id::text, p_title,
    null, to_jsonb(v_msg), p_request_id
  );
  return to_jsonb(v_msg);
end;
$$;

create or replace function admin.list_device_messages(
  p_merchant_id uuid,
  p_branch_id uuid
) returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_preset text;
begin
  select business_preset into v_preset from public.merchants where id = p_merchant_id;
  return coalesce((
    select jsonb_agg(to_jsonb(m) order by m.created_at desc)
    from admin.operator_messages m
    where m.expires_at > pg_catalog.now()
      and (
        m.target_scope = 'all'
        or (m.target_scope = 'preset' and m.target_preset = v_preset)
        or (m.target_scope = 'merchant' and m.target_merchant_id = p_merchant_id)
        or (m.target_scope = 'branch' and m.target_merchant_id = p_merchant_id and m.target_branch_id = p_branch_id)
      )
  ), '[]'::jsonb);
end;
$$;

create or replace function admin.report_error(
  p_merchant_id uuid,
  p_branch_id uuid,
  p_device_id uuid,
  p_fingerprint_hash text,
  p_app_version text,
  p_platform text,
  p_severity text,
  p_message_sanitized text,
  p_stack_sanitized text default null
) returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_row admin.error_reports;
begin
  insert into admin.error_reports (
    merchant_id, branch_id, device_id, fingerprint_hash, app_version,
    platform, severity, message_sanitized, stack_sanitized
  ) values (
    p_merchant_id, p_branch_id, p_device_id, p_fingerprint_hash,
    coalesce(nullif(trim(p_app_version), ''), 'unknown'),
    coalesce(nullif(trim(p_platform), ''), 'unknown'),
    coalesce(p_severity, 'medium'),
    p_message_sanitized,
    p_stack_sanitized
  ) on conflict (merchant_id, fingerprint_hash, app_version) do update set
    occurrence_count = admin.error_reports.occurrence_count + 1,
    last_seen_at = pg_catalog.now(),
    status = case when admin.error_reports.status = 'resolved' then 'open' else admin.error_reports.status end
  returning * into v_row;
  return to_jsonb(v_row);
end;
$$;

create or replace function admin.update_error_status(
  p_actor_user_id uuid,
  p_actor_email text,
  p_actor_role text,
  p_error_id uuid,
  p_status text,
  p_reason text default null,
  p_request_id text default null
) returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_before admin.error_reports;
  v_after admin.error_reports;
begin
  select * into v_before from admin.error_reports where id = p_error_id for update;
  if not found then
    raise exception 'error report not found';
  end if;
  update admin.error_reports set status = p_status where id = p_error_id returning * into v_after;
  perform admin.write_audit(
    p_actor_user_id, p_actor_email, p_actor_role, 'error_status_updated',
    v_after.merchant_id, 'error_report', p_error_id::text, p_reason,
    to_jsonb(v_before), to_jsonb(v_after), p_request_id
  );
  return to_jsonb(v_after);
end;
$$;

create or replace function admin.create_ticket(
  p_actor_user_id uuid,
  p_actor_email text,
  p_actor_role text,
  p_merchant_id uuid,
  p_branch_id uuid default null,
  p_error_report_id uuid default null,
  p_subject text default '',
  p_description_sanitized text default '',
  p_priority text default 'normal',
  p_attachments jsonb default '[]'::jsonb,
  p_request_id text default null
) returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_ticket admin.support_tickets;
begin
  insert into admin.support_tickets (
    merchant_id, branch_id, error_report_id, subject,
    description_sanitized, priority, attachments
  ) values (
    p_merchant_id, p_branch_id, p_error_report_id, trim(p_subject),
    p_description_sanitized, coalesce(p_priority, 'normal'),
    coalesce(p_attachments, '[]'::jsonb)
  ) returning * into v_ticket;

  perform admin.write_audit(
    p_actor_user_id, p_actor_email, p_actor_role, 'ticket_created',
    p_merchant_id, 'support_ticket', v_ticket.id::text, p_subject,
    null, to_jsonb(v_ticket), p_request_id
  );
  return to_jsonb(v_ticket);
end;
$$;

create or replace function admin.update_ticket(
  p_actor_user_id uuid,
  p_actor_email text,
  p_actor_role text,
  p_ticket_id uuid,
  p_status text default null,
  p_priority text default null,
  p_assigned_to uuid default null,
  p_note text default null,
  p_request_id text default null
) returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_before admin.support_tickets;
  v_after admin.support_tickets;
  v_notes jsonb;
begin
  select * into v_before from admin.support_tickets where id = p_ticket_id for update;
  if not found then
    raise exception 'ticket not found';
  end if;
  v_notes := v_before.operator_notes;
  if nullif(trim(coalesce(p_note, '')), '') is not null then
    v_notes := v_notes || jsonb_build_array(jsonb_build_object(
      'author', coalesce(nullif(trim(p_actor_email), ''), p_actor_user_id::text),
      'note', trim(p_note),
      'created_at', pg_catalog.now()
    ));
  end if;

  update admin.support_tickets
  set status = coalesce(p_status, status),
      priority = coalesce(p_priority, priority),
      assigned_to_user_id = coalesce(p_assigned_to, assigned_to_user_id),
      operator_notes = v_notes,
      updated_at = pg_catalog.now()
  where id = p_ticket_id
  returning * into v_after;

  perform admin.write_audit(
    p_actor_user_id, p_actor_email, p_actor_role, 'ticket_updated',
    v_after.merchant_id, 'support_ticket', p_ticket_id::text, p_note,
    to_jsonb(v_before), to_jsonb(v_after), p_request_id
  );
  return to_jsonb(v_after);
end;
$$;

create or replace function admin.get_ticket_attachment(
  p_operator_user_id uuid,
  p_operator_role text,
  p_ticket_id uuid,
  p_attachment_id text
) returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_ticket admin.support_tickets;
  v_att jsonb;
begin
  select * into v_ticket from admin.support_tickets where id = p_ticket_id;
  if not found then
    raise exception 'ticket not found';
  end if;
  if p_operator_role <> 'super_admin'
     and not admin.has_support_grant(p_operator_user_id, v_ticket.merchant_id, v_ticket.branch_id, 'attachments') then
    raise exception 'support grant required for ticket attachments';
  end if;
  select elem into v_att
  from jsonb_array_elements(v_ticket.attachments) as elem
  where elem ->> 'id' = p_attachment_id
  limit 1;
  if v_att is null then
    raise exception 'attachment not found';
  end if;
  return jsonb_build_object(
    'ticket_id', v_ticket.id,
    'merchant_id', v_ticket.merchant_id,
    'attachment', v_att
  );
end;
$$;

create or replace function admin.upsert_feature_flag(
  p_actor_user_id uuid,
  p_actor_email text,
  p_actor_role text,
  p_flag_key text,
  p_scope_type text,
  p_scope_value text,
  p_enabled boolean,
  p_reason text default null,
  p_request_id text default null
) returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_scope_val text := coalesce(trim(p_scope_value), '');
  v_before admin.feature_flags;
  v_after admin.feature_flags;
  v_merchant uuid := case when p_scope_type = 'merchant' then v_scope_val::uuid else null end;
begin
  if p_scope_type = 'global' then
    v_scope_val := '';
  end if;
  select * into v_before from admin.feature_flags
  where flag_key = trim(p_flag_key) and scope_type = p_scope_type and scope_value = v_scope_val;

  insert into admin.feature_flags (
    flag_key, scope_type, scope_value, enabled, updated_by_user_id, reason, updated_at
  ) values (
    trim(p_flag_key), p_scope_type, v_scope_val, p_enabled, p_actor_user_id, p_reason, pg_catalog.now()
  ) on conflict (flag_key, scope_type, scope_value) do update set
    enabled = excluded.enabled,
    updated_by_user_id = excluded.updated_by_user_id,
    reason = excluded.reason,
    updated_at = pg_catalog.now()
  returning * into v_after;

  perform admin.write_audit(
    p_actor_user_id, p_actor_email, p_actor_role, 'feature_flag_updated',
    v_merchant, 'feature_flag', v_after.flag_key, p_reason,
    to_jsonb(v_before), to_jsonb(v_after), p_request_id
  );
  return to_jsonb(v_after);
end;
$$;

-- Precedence: branch (5) > merchant (4) > preset (3) > plan (2) > global (1)
create or replace function admin.resolve_feature_flags(
  p_merchant_id uuid,
  p_branch_id uuid default null
) returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_preset text;
  v_plan text;
  v_flags jsonb := '{}'::jsonb;
  v_row record;
begin
  select business_preset, plan_code into v_preset, v_plan
  from public.merchants where id = p_merchant_id;

  for v_row in
    select distinct on (flag_key) flag_key, enabled
    from admin.feature_flags
    where (scope_type = 'global')
       or (scope_type = 'plan' and scope_value = coalesce(v_plan, ''))
       or (scope_type = 'preset' and scope_value = coalesce(v_preset, ''))
       or (scope_type = 'merchant' and scope_value = p_merchant_id::text)
       or (scope_type = 'branch' and p_branch_id is not null and scope_value = p_branch_id::text)
    order by flag_key,
      case scope_type
        when 'branch' then 5
        when 'merchant' then 4
        when 'preset' then 3
        when 'plan' then 2
        else 1
      end desc
  loop
    v_flags := v_flags || jsonb_build_object(v_row.flag_key, v_row.enabled);
  end loop;
  return v_flags;
end;
$$;

create or replace function admin.record_telemetry_event(
  p_merchant_id uuid,
  p_branch_id uuid,
  p_device_id uuid,
  p_event_id uuid,
  p_event_name text,
  p_metadata jsonb default '{}'::jsonb,
  p_occurred_at timestamptz default null
) returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_forbidden text[] := array['customer_name', 'customer_phone', 'phone', 'address', 'pin', 'pin_hash', 'invoice_items', 'device_token'];
  v_key text;
begin
  if p_metadata is not null and jsonb_typeof(p_metadata) = 'object' then
    for v_key in select jsonb_object_keys(p_metadata) loop
      if lower(v_key) = any(v_forbidden) then
        raise exception 'telemetry metadata contains forbidden PII key: %', v_key;
      end if;
    end loop;
  end if;

  insert into admin.telemetry_events (
    event_id, merchant_id, branch_id, device_id, event_name, metadata, occurred_at
  ) values (
    p_event_id, p_merchant_id, p_branch_id, p_device_id, trim(p_event_name),
    coalesce(admin.redact_jsonb(p_metadata), '{}'::jsonb),
    coalesce(p_occurred_at, pg_catalog.now())
  ) on conflict (merchant_id, event_id) do nothing;

  if found then
    return jsonb_build_object('event_id', p_event_id, 'ok', true, 'duplicate', false);
  end if;
  return jsonb_build_object('event_id', p_event_id, 'ok', true, 'duplicate', true);
end;
$$;

create or replace function admin.get_fleet_kpis(p_window_days integer default 7)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_since timestamptz := pg_catalog.now() - make_interval(days => greatest(1, least(coalesce(p_window_days, 7), 90)));
  v_active_devices integer;
  v_error_devices integer;
begin
  select count(*) into v_active_devices from public.devices where status = 'active';
  select count(distinct device_id) into v_error_devices
  from admin.error_reports
  where device_id is not null and severity = 'critical' and last_seen_at >= v_since;

  return jsonb_build_object(
    'window_days', greatest(1, least(coalesce(p_window_days, 7), 90)),
    'merchants_total', (select count(*) from public.merchants),
    'merchants_active', (select count(*) from public.merchants where status = 'active'),
    'merchants_suspended', (select count(*) from public.merchants where status = 'suspended'),
    'merchants_archived', (select count(*) from public.merchants where status = 'archived'),
    'branches_active', (select count(*) from public.branches where status = 'active'),
    'devices_active', v_active_devices,
    'open_tickets', (select count(*) from admin.support_tickets where status in ('open', 'in_progress', 'waiting_merchant')),
    'open_errors', (select count(*) from admin.error_reports where status in ('open', 'acknowledged')),
    'crash_free_rate_pct', case
      when v_active_devices = 0 then 100.0
      else round(((v_active_devices - least(v_active_devices, v_error_devices))::numeric / v_active_devices::numeric) * 100.0, 2)
    end,
    'generated_at', pg_catalog.now()
  );
end;
$$;

-- RLS deny-all on all new admin tables
alter table admin.operators enable row level security;
alter table admin.support_access_grants enable row level security;
alter table admin.operator_messages enable row level security;
alter table admin.error_reports enable row level security;
alter table admin.support_tickets enable row level security;
alter table admin.feature_flags enable row level security;
alter table admin.telemetry_events enable row level security;

create policy "deny direct access" on admin.operators for select using (false);
create policy "deny direct access" on admin.support_access_grants for select using (false);
create policy "deny direct access" on admin.operator_messages for select using (false);
create policy "deny direct access" on admin.error_reports for select using (false);
create policy "deny direct access" on admin.support_tickets for select using (false);
create policy "deny direct access" on admin.feature_flags for select using (false);
create policy "deny direct access" on admin.telemetry_events for select using (false);

-- Service role only execution grants
revoke execute on all functions in schema admin from public, anon, authenticated;
grant usage on schema admin to service_role;
grant execute on all functions in schema admin to service_role;
revoke execute on function public.get_device_licence(uuid) from public, anon, authenticated;
grant execute on function public.get_device_licence(uuid) to service_role;
