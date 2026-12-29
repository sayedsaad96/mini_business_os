-- Existing active merchants keep their recorded end date and offline allowance.
-- Pending trials are created only by the opt-in provisioning RPC.
alter table public.subscriptions
  add column pending_trial_days integer check (pending_trial_days in (14,30)),
  add column explicit_grace_until timestamptz;

create table private.plans (
  plan_code text primary key check (plan_code ~ '^[A-Za-z0-9_-]{1,64}$'),
  amount_minor bigint not null check(amount_minor between 1 and 9007199254740991),
  currency text not null check(currency ~ '^[A-Z]{3}$'),
  period_days integer not null check(period_days between 1 and 3660),
  max_branches integer not null check(max_branches>0),
  max_devices integer not null check(max_devices>0),
  features jsonb not null default '[]' check(jsonb_typeof(features)='array')
);
revoke all on private.plans from public,anon,authenticated;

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

  select coalesce(jsonb_object_agg(f.key,true),'{}'::jsonb) into v_flags
    from private.plans p cross join lateral jsonb_array_elements_text(p.features) f(key)
    where p.plan_code=v_plan;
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
  -- A rollout flag cannot grant a pairing that this plan excludes.
  if exists(select 1 from private.plans where plan_code=v_plan) then
    v_flags := v_flags || jsonb_build_object('owner_pairing',
      (select features ? 'owner_pairing' from private.plans where plan_code=v_plan));
  end if;
  return v_flags;
end;
$$;

create function private.access_deadline(s public.subscriptions)
returns timestamptz language sql stable set search_path='' as $$
  select case s.status
    when 'active' then s.current_period_end + s.grace_days * interval '24 hours'
    when 'trial' then case when s.pending_trial_days is null then s.current_period_end end
    when 'grace' then coalesce(s.explicit_grace_until,s.current_period_end)
    else null end
$$;

create function private.can_enrol(s public.subscriptions,kind public.activation_code_kind)
returns boolean language sql stable set search_path='' as $$
  select (coalesce(now() < private.access_deadline(s), false)
    or (s.status='trial' and s.pending_trial_days is not null and kind='operational'))
    and (kind<>'owner_pairing' or not exists(
      select 1 from private.plans where plan_code=s.plan_code and not (features ? 'owner_pairing')))
$$;
revoke all on function private.access_deadline(public.subscriptions),
  private.can_enrol(public.subscriptions,public.activation_code_kind) from public,anon,authenticated;

-- Preserve the branch locks, code replay, writer epoch, audit and recovery
-- contracts from 0008; validate the same deadline on both paths.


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
  v_deadline timestamptz;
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
  select status, current_period_end, private.access_deadline(subscriptions)
    into v_sub_status, v_period_end, v_deadline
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
      or now() >= coalesce(v_deadline, v_valid_until)
      or (v_sub_status is not null and v_deadline is null)
      or (v_device.role = 'writer' and v_epoch is null)
    then 'suspended'
    else 'active'
  end;

  v_grace_until := case when v_status='active' then coalesce(v_deadline,v_valid_until)
    else v_valid_until end;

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
  v_licence jsonb;
  v_recovery boolean;
begin
  select * into v_device from public.devices where id = p_device_id;
  if not found then
    raise exception 'device not found';
  end if;

  v_licence := public.get_device_licence(p_device_id);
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
    'subscription_status', v_licence->>'subscription_status',
    'raw_subscription_status', v_licence->>'raw_subscription_status',
    'valid_until', v_licence->>'valid_until',
    'offline_grace_until', v_licence->>'offline_grace_until',
    'policy_version', v_policy,
    'server_time', pg_catalog.now(),
    'last_sync_at', v_ref.last_sync_at,
    'last_sequence', coalesce(v_ref.last_sequence, 0),
    'recovery_allowed', v_recovery
  );
end;
$$;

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
    where merchant_id = p_merchant and private.can_enrol(subscriptions,p_kind)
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
  v_subscription public.subscriptions;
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

  -- Match payment lock order before locking the branch, code and subscription.
  perform 1 from public.merchants where id=v_code.merchant_id for update;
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

  select * into v_subscription from public.subscriptions
  where merchant_id = v_code.merchant_id for update;
  v_valid_until := v_subscription.current_period_end;
  if found and not private.can_enrol(v_subscription,v_code.kind) then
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

  -- Only the first successful writer consumes the trial. All failed
  -- redemptions above leave it untouched; later errors roll this transaction back.
  if v_subscription.pending_trial_days is not null and v_subscription.status='trial' then
    v_valid_until := now() + v_subscription.pending_trial_days * interval '24 hours';
    update public.subscriptions set current_period_start=now(), current_period_end=v_valid_until,
      trial_ends_at=v_valid_until, pending_trial_days=null, grace_days=0, updated_at=now()
    where merchant_id=v_code.merchant_id;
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
  perform 1 from public.merchants where id=p_merchant_id for update;
  if not found then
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
  v_next_grace := case when p_action in ('activate','extend','grace')
    then coalesce(p_grace_days,v_before.grace_days) else v_before.grace_days end;
  v_next_plan := v_before.plan_code;

  case p_action
    when 'trial' then
      if coalesce(p_period_days,14) not in (14,30) or v_before.trial_ends_at is not null
         or v_before.pending_trial_days is not null or exists(select 1 from public.subscription_payments where merchant_id=p_merchant_id)
         or v_before.status in ('suspended','restricted','cancelled') then
        raise exception 'trial unavailable';
      end if;
      v_next_grace := 0;
      v_next_status := 'trial';
      v_next_end := pg_catalog.now() + make_interval(days => greatest(1, coalesce(p_period_days, 14)));
    when 'extend' then
      v_next_end := greatest(v_before.current_period_end, pg_catalog.now())
        + make_interval(days => greatest(1, coalesce(p_period_days, 30)));
    when 'activate', 'reactivate' then
      v_next_status := 'active';
      if p_action='activate' and p_period_days is not null and p_period_days > 0 then
        v_next_end := greatest(v_before.current_period_end, pg_catalog.now())
          + make_interval(days => p_period_days);
      end if;
    when 'change_plan' then
      if nullif(trim(coalesce(p_plan_code, '')), '') is null then
        raise exception 'plan_code is required';
      end if;
      v_next_plan := trim(p_plan_code);
      if not exists(select 1 from private.plans where plan_code=v_next_plan) then
        raise exception 'unknown plan';
      end if;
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

  if p_action='grace' and v_before.status in ('restricted','cancelled','suspended') then
    raise exception 'reactivate before granting grace';
  end if;
  if v_before.pending_trial_days is not null and p_action in ('extend','grace') then
    raise exception 'trial has not started';
  end if;
  if p_action='reactivate' and v_before.pending_trial_days is not null then
    v_next_status := 'trial';
  end if;
  update public.subscriptions
  set pending_trial_days = case when p_action='activate' then null else pending_trial_days end,
      explicit_grace_until = case when p_action='grace'
        then greatest(now(),v_next_end) + v_next_grace * interval '24 hours'
        when p_action='extend' and v_next_status='grace'
        then v_next_end + v_next_grace * interval '24 hours'
        when v_next_status='grace' then explicit_grace_until end,
      status = v_next_status,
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
