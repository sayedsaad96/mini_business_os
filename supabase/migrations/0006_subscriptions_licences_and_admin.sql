-- 0006: Independent subscriptions, signed-licence payloads, operator admin.
--
-- Device entitlement no longer ends with the activation code. A merchant has
-- a subscription (period + offline grace + status) that the operator panel
-- renews/suspends; redemption and licence refresh derive the device licence
-- window from it. The gateway signs the licence payload returned by
-- get_device_licence with ECDSA P-256 so the device can verify it offline.
--
-- Every function here is service_role-only: the gateway verifies the caller
-- (device token / operator identity) and enforces tenant scope before
-- forwarding, then calls these with the service key.

alter table public.merchants
  add column if not exists contact_name text,
  add column if not exists phone text,
  add column if not exists status text not null default 'active'
    check (status in ('active', 'suspended'));

alter table public.devices
  add column if not exists last_sync_at timestamptz;

create table if not exists public.subscriptions (
  merchant_id uuid primary key references public.merchants on delete cascade,
  status text not null default 'active'
    check (status in ('active', 'suspended', 'cancelled')),
  current_period_start timestamptz not null default now(),
  current_period_end timestamptz not null,
  grace_days integer not null default 7 check (grace_days between 0 and 30),
  updated_at timestamptz not null default now(),
  updated_by text
);

create table if not exists public.subscription_payments (
  id uuid primary key default gen_random_uuid(),
  merchant_id uuid not null references public.merchants on delete cascade,
  amount_minor bigint not null check (amount_minor > 0),
  currency text not null default 'EGP',
  method text not null,
  period_days integer not null check (period_days between 1 and 3660),
  period_start timestamptz not null,
  period_end timestamptz not null,
  notes text,
  recorded_by text not null,
  recorded_at timestamptz not null default now()
);

create table if not exists public.admin_audit_logs (
  id uuid primary key default gen_random_uuid(),
  actor text not null,
  action text not null,
  merchant_id uuid references public.merchants on delete set null,
  details jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);

create index if not exists subscription_payments_merchant
  on public.subscription_payments (merchant_id, recorded_at desc);
create index if not exists admin_audit_logs_merchant
  on public.admin_audit_logs (merchant_id, created_at desc);

alter table public.subscriptions enable row level security;
alter table public.subscription_payments enable row level security;
alter table public.admin_audit_logs enable row level security;

create policy "no direct subscription access" on public.subscriptions
  for select using (false);
create policy "no direct payment access" on public.subscription_payments
  for select using (false);
create policy "no direct admin audit access" on public.admin_audit_logs
  for select using (false);

-- Devices redeemed before this migration have no writer epoch row; backfill
-- epoch 1 so their first sync is not refused as an unknown writer.
insert into sync.writer_epochs (merchant_id, device_id, epoch, status)
select d.merchant_id, d.id, 1, 'active'
from public.devices d
where d.status = 'active'
  and not exists (
    select 1 from sync.writer_epochs e
    where e.merchant_id = d.merchant_id and e.device_id = d.id
  )
on conflict do nothing;

-- ---------------------------------------------------------------------------
-- Licence payload for one device. The gateway signs this object (Ed25519)
-- and returns it as the offline licence; the device verifies the signature
-- and refuses new postings after offline_grace_until.
-- ---------------------------------------------------------------------------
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
  select max(epoch) into v_epoch
    from sync.writer_epochs
    where merchant_id = v_device.merchant_id and device_id = v_device.id
      and status = 'active';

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
      or v_epoch is null
    then 'suspended'
    else 'active'
  end;

  -- Offline grace only extends an active subscription. A suspended or
  -- cancelled subscription gets no time beyond the paid period end.
  v_grace_until := case
    when v_status = 'active' then v_valid_until + make_interval(days => v_grace_days)
    else v_valid_until
  end;

  return jsonb_build_object(
    'merchant_id', v_device.merchant_id,
    'branch_id', v_device.branch_id,
    'device_id', v_device.id,
    'writer_id', v_device.writer_id,
    'writer_epoch', coalesce(v_epoch, 0),
    'subscription_status', v_status,
    'valid_until', v_valid_until,
    'offline_grace_until', v_grace_until,
    'issued_at', pg_catalog.now()
  );
end;
$$;

-- ---------------------------------------------------------------------------
-- Redemption, superseding 0001: the entitlement window comes from the
-- subscription (activation code expiry only stays as the pre-subscription
-- fallback), the first writer epoch is created, and suspended merchants or
-- subscriptions cannot activate new devices.
-- ---------------------------------------------------------------------------
create or replace function public.redeem_activation_code(
  p_code text,
  p_device_name text,
  p_fingerprint text,
  p_platform text
) returns jsonb
language plpgsql
security definer
set search_path = public, private, extensions, sync
as $$
declare
  v_code public.activation_codes;
  v_device public.devices;
  v_writer uuid;
  v_signature bytea;
  v_expires timestamptz;
  v_grace_until timestamptz;
  v_sub_status text;
  v_grace_days integer := 7;
  v_epoch integer := 1;
  v_result jsonb;
begin
  if p_code is null or p_fingerprint is null or coalesce(trim(p_fingerprint), '') = '' then
    raise exception 'activation request is incomplete';
  end if;

  select * into v_code from public.activation_codes
    where code = trim(upper(p_code))
    for update;
  if not found then
    raise exception 'activation code is invalid';
  end if;

  select status, current_period_end, grace_days
    into v_sub_status, v_expires, v_grace_days
    from public.subscriptions where merchant_id = v_code.merchant_id
    for share;
  v_grace_days := coalesce(v_grace_days, 7);
  v_expires := coalesce(v_expires, v_code.expires_at);
  v_grace_until := v_expires + make_interval(days => v_grace_days);

  if v_code.consumed_at is not null then
    if v_code.consumed_by_fingerprint = p_fingerprint then
      -- Idempotent retry: return the original registration, refreshed
      -- against the current subscription window.
      select * into v_device from public.devices
        where merchant_id = v_code.merchant_id
          and fingerprint = p_fingerprint;
      if not found then
        raise exception 'registered device not found';
      end if;
      select coalesce(max(epoch), 1) into v_epoch
        from sync.writer_epochs
        where merchant_id = v_device.merchant_id and device_id = v_device.id
          and status = 'active';
      return jsonb_build_object(
        'registration', jsonb_build_object(
          'merchant_id', v_device.merchant_id,
          'branch_id', v_device.branch_id,
          'device_id', v_device.id,
          'writer_id', v_device.writer_id,
          'writer_epoch', v_epoch,
          'merchant_code', (select m.code from public.merchants m where m.id = v_device.merchant_id),
          'business_name', (select m.business_name from public.merchants m where m.id = v_device.merchant_id),
          'branch_code', (select b.code from public.branches b where b.id = v_device.branch_id),
          'branch_name', (select b.name from public.branches b where b.id = v_device.branch_id),
          'business_preset', (select m.business_preset from public.merchants m where m.id = v_device.merchant_id),
          'entitlement_expires_at', v_expires,
          'entitlement_grace_until', v_grace_until,
          'subscription_status', coalesce(v_sub_status, 'active'),
          'entitlement_signature', (select e.signature from public.entitlements e where e.device_id = v_device.id)
        )
      );
    end if;
    raise exception 'activation code already consumed';
  end if;

  if v_code.expires_at < pg_catalog.now() then
    raise exception 'activation code expired';
  end if;
  if not exists (
    select 1 from public.merchants
    where id = v_code.merchant_id and status = 'active'
  ) then
    raise exception 'merchant is not active';
  end if;
  if coalesce(v_sub_status, 'active') <> 'active' then
    raise exception 'merchant subscription is not active';
  end if;

  insert into public.writer_identities (merchant_id, branch_id)
    values (v_code.merchant_id, v_code.branch_id)
    returning id into v_writer;

  insert into public.devices (merchant_id, branch_id, fingerprint, device_name, platform, writer_id)
    values (v_code.merchant_id, v_code.branch_id, p_fingerprint, p_device_name, coalesce(p_platform, 'unknown'), v_writer)
    returning * into v_device;

  insert into sync.writer_epochs (merchant_id, device_id, epoch, status)
    values (v_code.merchant_id, v_device.id, 1, 'active');

  select extensions.hmac(
    v_device.id::text || ':' || v_writer::text || ':1:' || extract(epoch from v_expires)::text,
    signing_key,
    'sha256'
  ) into v_signature
    from private.merchant_signing_keys
    where merchant_id = v_device.merchant_id;

  if v_signature is null then
    raise exception 'merchant signing key is not provisioned';
  end if;

  insert into public.entitlements (device_id, expires_at, signature)
    values (v_device.id, v_expires, encode(v_signature, 'hex'));

  update public.activation_codes
    set consumed_at = pg_catalog.now(), consumed_by_fingerprint = p_fingerprint
    where id = v_code.id;

  v_result := public.get_device_licence(v_device.id);
  return jsonb_build_object(
    'registration', jsonb_build_object(
      'merchant_id', v_device.merchant_id,
      'branch_id', v_device.branch_id,
      'device_id', v_device.id,
      'writer_id', v_device.writer_id,
      'writer_epoch', v_epoch,
      'merchant_code', (select m.code from public.merchants m where m.id = v_device.merchant_id),
      'business_name', (select m.business_name from public.merchants m where m.id = v_device.merchant_id),
      'branch_code', (select b.code from public.branches b where b.id = v_device.branch_id),
      'branch_name', (select b.name from public.branches b where b.id = v_device.branch_id),
      'business_preset', (select m.business_preset from public.merchants m where m.id = v_device.merchant_id),
      'entitlement_expires_at', v_expires,
      'entitlement_grace_until', v_grace_until,
      'subscription_status', coalesce(v_sub_status, 'active'),
      'entitlement_signature', encode(v_signature, 'hex'),
      'licence', v_result
    )
  );
end;
$$;

-- ---------------------------------------------------------------------------
-- Push now also stamps the device's last-sync moment for the operator panel.
-- Committed bundles stay pushable after the subscription lapses: the local
-- licence stops new sales, but recovery delivery of saved outbox events is
-- still accepted.
-- ---------------------------------------------------------------------------
create or replace function sync.push_bundle(p_bundle jsonb)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_merchant uuid := (p_bundle ->> 'merchant_id')::uuid;
  v_branch uuid := (p_bundle ->> 'branch_id')::uuid;
  v_device uuid := (p_bundle ->> 'device_id')::uuid;
  v_epoch integer := (p_bundle ->> 'writer_epoch')::integer;
  v_event uuid := (p_bundle ->> 'event_id')::uuid;
  v_sequence bigint := coalesce(p_bundle ->> 'device_sequence', p_bundle ->> 'sequence')::bigint;
  v_version integer := (p_bundle ->> 'schema_version')::integer;
  v_transaction text := p_bundle ->> 'transaction_id';
  v_action text := p_bundle ->> 'action';
  v_hash text := p_bundle ->> 'payload_hash';
  v_payload jsonb := case when p_bundle ? 'effects' then p_bundle
    else coalesce(p_bundle -> 'payload', '{}'::jsonb) end;
  v_existing sync.bundles%rowtype;
begin
  if v_merchant is null or v_branch is null or v_device is null or v_event is null
     or coalesce(v_epoch, 0) <= 0 or coalesce(v_sequence, 0) <= 0
     or coalesce(v_version, 0) <= 0 or nullif(v_transaction, '') is null
     or nullif(v_action, '') is null or nullif(v_hash, '') is null
     or jsonb_typeof(v_payload) <> 'object' then
    raise exception 'bundle identity is incomplete';
  end if;

  perform 1 from sync.writer_epochs
    where merchant_id = v_merchant and device_id = v_device
      and epoch = v_epoch and status = 'active'
    for share;
  if not found then
    raise exception 'writer epoch is retired or unknown';
  end if;

  perform 1 from public.devices
    where id = v_device and merchant_id = v_merchant and branch_id = v_branch
      and status = 'active'
    for share;
  if not found then
    raise exception 'device is not the active writer for this branch';
  end if;

  update public.devices
    set last_sync_at = pg_catalog.now()
    where id = v_device;

  insert into sync.bundles (
    merchant_id, branch_id, device_id, transaction_id, action, payload_hash,
    schema_version, writer_epoch, sequence, event_id, payload
  ) values (
    v_merchant, v_branch, v_device, v_transaction, v_action, v_hash,
    v_version, v_epoch, v_sequence, v_event, v_payload
  ) on conflict (merchant_id, event_id) do nothing;
  if found then
    return jsonb_build_object('event_id', v_event, 'ok', true, 'duplicate', false, 'payload_hash', v_hash);
  end if;

  select * into strict v_existing from sync.bundles
    where merchant_id = v_merchant and event_id = v_event;
  if (v_existing.branch_id, v_existing.device_id, v_existing.writer_epoch,
      v_existing.sequence, v_existing.transaction_id, v_existing.action,
      v_existing.schema_version, v_existing.payload_hash, v_existing.payload)
      is distinct from (v_branch, v_device, v_epoch, v_sequence, v_transaction,
        v_action, v_version, v_hash, v_payload) then
    raise exception 'bundle identity conflicts with the accepted event';
  end if;

  return jsonb_build_object('event_id', v_event, 'ok', true, 'duplicate', true, 'payload_hash', v_hash);
end;
$$;

-- ---------------------------------------------------------------------------
-- Operator admin operations (service_role only, called by the gateway after
-- operator authentication). Every mutation writes an audit row.
-- ---------------------------------------------------------------------------
create or replace function public.admin_audit_log(
  p_actor text, p_action text, p_merchant uuid, p_details jsonb default '{}'::jsonb
) returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into public.admin_audit_logs (actor, action, merchant_id, details)
  values (p_actor, p_action, p_merchant, coalesce(p_details, '{}'::jsonb));
end;
$$;

create or replace function public.admin_create_merchant(
  p_actor text,
  p_business_name text,
  p_contact_name text default null,
  p_phone text default null,
  p_business_preset text default 'general_trade',
  p_currency text default 'EGP',
  p_branch_name text default 'الفرع الرئيسي',
  p_business_time_zone text default 'Africa/Cairo',
  p_trial_days integer default 14,
  p_grace_days integer default 7
) returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_merchant uuid := pg_catalog.gen_random_uuid();
  v_branch uuid := pg_catalog.gen_random_uuid();
  v_code text;
  v_period_end timestamptz;
begin
  if coalesce(trim(p_actor), '') = '' or coalesce(trim(p_business_name), '') = '' then
    raise exception 'operator and business name are required';
  end if;
  if p_trial_days < 0 or p_grace_days < 0 or p_grace_days > 30 then
    raise exception 'trial and grace periods are out of range';
  end if;

  loop
    v_code := 'MBOS-' || upper(substr(replace(pg_catalog.gen_random_uuid()::text, '-', ''), 1, 8));
    exit when not exists (select 1 from public.merchants where code = v_code);
  end loop;

  insert into public.merchants (id, code, business_name, contact_name, phone, business_preset, currency)
  values (v_merchant, v_code, trim(p_business_name), nullif(trim(coalesce(p_contact_name, '')), ''),
          nullif(trim(coalesce(p_phone, '')), ''), coalesce(nullif(trim(p_business_preset), ''), 'general_trade'),
          coalesce(nullif(trim(p_currency), ''), 'EGP'));

  insert into public.branches (id, merchant_id, code, name, business_time_zone)
  values (v_branch, v_merchant, 'B01', coalesce(nullif(trim(p_branch_name), ''), 'الفرع الرئيسي'),
          coalesce(nullif(trim(p_business_time_zone), ''), 'Africa/Cairo'));

  insert into private.merchant_signing_keys (merchant_id, signing_key)
  values (v_merchant, extensions.encode(extensions.gen_random_bytes(32), 'hex'));

  v_period_end := pg_catalog.now() + make_interval(days => p_trial_days);
  insert into public.subscriptions
    (merchant_id, status, current_period_start, current_period_end, grace_days, updated_by)
  values
    (v_merchant, 'active', pg_catalog.now(), v_period_end, p_grace_days, p_actor);

  perform public.admin_audit_log(p_actor, 'merchant_created', v_merchant,
    jsonb_build_object('merchant_code', v_code, 'branch_id', v_branch, 'trial_days', p_trial_days));

  return jsonb_build_object(
    'merchant_id', v_merchant,
    'merchant_code', v_code,
    'branch_id', v_branch,
    'subscription_status', 'active',
    'current_period_end', v_period_end
  );
end;
$$;

create or replace function public.admin_create_branch(
  p_actor text, p_merchant uuid, p_name text, p_business_time_zone text default 'Africa/Cairo'
) returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_branch uuid := pg_catalog.gen_random_uuid();
  v_code text;
begin
  if coalesce(trim(p_actor), '') = '' or coalesce(trim(p_name), '') = '' then
    raise exception 'operator and branch name are required';
  end if;
  if not exists (select 1 from public.merchants where id = p_merchant) then
    raise exception 'merchant not found';
  end if;
  select 'B' || lpad((count(*) + 1)::text, 2, '0') into v_code
    from public.branches where merchant_id = p_merchant;

  insert into public.branches (id, merchant_id, code, name, business_time_zone, status)
  values (v_branch, p_merchant, v_code, trim(p_name),
          coalesce(nullif(trim(p_business_time_zone), ''), 'Africa/Cairo'), 'active');

  perform public.admin_audit_log(p_actor, 'branch_created', p_merchant,
    jsonb_build_object('branch_id', v_branch, 'branch_code', v_code, 'name', trim(p_name)));

  return jsonb_build_object('branch_id', v_branch, 'branch_code', v_code);
end;
$$;

create or replace function public.admin_list_merchants(p_search text default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_rows jsonb;
begin
  select coalesce(jsonb_agg(row_to_json(r) order by r.created_at desc), '[]'::jsonb)
  into v_rows
  from (
    select
      m.id as merchant_id,
      m.code as merchant_code,
      m.business_name,
      m.contact_name,
      m.phone,
      m.status as merchant_status,
      m.business_preset,
      m.currency,
      s.status as subscription_status,
      s.current_period_start,
      s.current_period_end,
      s.grace_days,
      (select count(*) from public.branches b where b.merchant_id = m.id) as branch_count,
      (select count(*) from public.devices d where d.merchant_id = m.id and d.status = 'active') as active_device_count,
      coalesce(
        (select max(b.received_at) from sync.bundles b where b.merchant_id = m.id),
        (select max(d.last_sync_at) from public.devices d where d.merchant_id = m.id)
      ) as last_sync_at,
      m.created_at
    from public.merchants m
    left join public.subscriptions s on s.merchant_id = m.id
    where coalesce(trim(p_search), '') = ''
       or m.business_name ilike '%'||p_search||'%'
       or coalesce(m.contact_name, '') ilike '%'||p_search||'%'
       or coalesce(m.phone, '') ilike '%'||p_search||'%'
       or m.code ilike '%'||p_search||'%'
  ) r;
  return v_rows;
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
    'merchant', (select to_jsonb(m) from public.merchants m where m.id = p_merchant),
    'subscription', coalesce(
      (select to_jsonb(s) from public.subscriptions s where s.merchant_id = p_merchant),
      'null'::jsonb),
    'branches', coalesce((
      select jsonb_agg(jsonb_build_object(
        'branch', to_jsonb(b),
        'devices', coalesce((
          select jsonb_agg(jsonb_build_object(
            'id', d.id, 'device_name', d.device_name, 'platform', d.platform,
            'status', d.status, 'activated_at', d.activated_at,
            'last_sync_at', d.last_sync_at,
            'writer_epoch', (select max(e.epoch) from sync.writer_epochs e
                             where e.device_id = d.id and e.status = 'active')
          ) order by d.activated_at)
          from public.devices d where d.branch_id = b.id), '[]'::jsonb)
      ) order by b.code)
      from public.branches b where b.merchant_id = p_merchant), '[]'::jsonb),
    'payments', coalesce((
      select jsonb_agg(to_jsonb(p) order by p.recorded_at desc)
      from public.subscription_payments p where p.merchant_id = p_merchant), '[]'::jsonb),
    'activation_codes', coalesce((
      select jsonb_agg(to_jsonb(c) order by c.expires_at desc)
      from public.activation_codes c where c.merchant_id = p_merchant), '[]'::jsonb),
    'audit_logs', coalesce((
      select jsonb_agg(to_jsonb(a) order by a.created_at desc)
      from (select * from public.admin_audit_logs
            where merchant_id = p_merchant order by created_at desc limit 50) a), '[]'::jsonb)
  ) into v_result;
  return v_result;
end;
$$;

create or replace function public.admin_update_merchant(
  p_actor text, p_merchant uuid, p_business_name text default null,
  p_contact_name text default null, p_phone text default null, p_status text default null
) returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
begin
  if coalesce(trim(p_actor), '') = '' then
    raise exception 'operator is required';
  end if;
  if p_status is not null and p_status not in ('active', 'suspended') then
    raise exception 'unsupported merchant status';
  end if;
  update public.merchants
  set business_name = coalesce(nullif(trim(p_business_name), ''), business_name),
      contact_name = case when p_contact_name is null then contact_name
                          else nullif(trim(p_contact_name), '') end,
      phone = case when p_phone is null then phone else nullif(trim(p_phone), '') end,
      status = coalesce(p_status, status)
  where id = p_merchant;
  if not found then
    raise exception 'merchant not found';
  end if;

  perform public.admin_audit_log(p_actor, 'merchant_updated', p_merchant,
    jsonb_build_object('status', p_status));

  return (select to_jsonb(m) from public.merchants m where m.id = p_merchant);
end;
$$;

create or replace function public.admin_issue_activation_code(
  p_actor text, p_merchant uuid, p_branch uuid, p_expires_hours integer default 48
) returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_code text;
  v_expires timestamptz;
  v_hex text;
begin
  if coalesce(trim(p_actor), '') = '' then
    raise exception 'operator is required';
  end if;
  if p_expires_hours < 1 or p_expires_hours > 24 * 30 then
    raise exception 'activation code lifetime is out of range';
  end if;
  if not exists (
    select 1 from public.branches b
    join public.merchants m on m.id = b.merchant_id
    where b.id = p_branch and b.merchant_id = p_merchant
      and b.status = 'active' and m.status = 'active'
  ) then
    raise exception 'branch is not active for this merchant';
  end if;
  if exists (
    select 1 from public.subscriptions
    where merchant_id = p_merchant and status <> 'active'
  ) then
    raise exception 'merchant subscription is not active';
  end if;

  loop
    v_hex := upper(extensions.encode(extensions.gen_random_bytes(10), 'hex'));
    v_code := 'MBOS-' || substr(v_hex, 1, 4) || '-' || substr(v_hex, 5, 4)
      || '-' || substr(v_hex, 9, 4) || '-' || substr(v_hex, 13, 4)
      || '-' || substr(v_hex, 17, 4);
    exit when not exists (select 1 from public.activation_codes where code = v_code);
  end loop;

  v_expires := pg_catalog.now() + make_interval(hours => p_expires_hours);
  insert into public.activation_codes (code, merchant_id, branch_id, expires_at)
  values (v_code, p_merchant, p_branch, v_expires);

  perform public.admin_audit_log(p_actor, 'activation_code_issued', p_merchant,
    jsonb_build_object('branch_id', p_branch, 'expires_at', v_expires));

  return jsonb_build_object('code', v_code, 'expires_at', v_expires);
end;
$$;

create or replace function public.admin_record_payment(
  p_actor text, p_merchant uuid, p_amount_minor bigint,
  p_method text, p_period_days integer,
  p_currency text default 'EGP', p_notes text default null
) returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_sub public.subscriptions;
  v_has_subscription boolean := false;
  v_start timestamptz;
  v_end timestamptz;
  v_payment uuid := pg_catalog.gen_random_uuid();
begin
  if coalesce(trim(p_actor), '') = '' or coalesce(trim(p_method), '') = '' then
    raise exception 'operator and payment method are required';
  end if;
  if p_amount_minor <= 0 then
    raise exception 'payment amount must be positive';
  end if;
  if p_period_days < 1 or p_period_days > 3660 then
    raise exception 'payment period is out of range';
  end if;
  if not exists (select 1 from public.merchants where id = p_merchant) then
    raise exception 'merchant not found';
  end if;

  select * into v_sub from public.subscriptions
   where merchant_id = p_merchant for update;
  v_has_subscription := found;

  v_start := case
    when v_has_subscription and v_sub.status = 'active' and v_sub.current_period_end > pg_catalog.now()
    then v_sub.current_period_end
    else pg_catalog.now()
  end;
  v_end := v_start + make_interval(days => p_period_days);

  insert into public.subscription_payments
    (id, merchant_id, amount_minor, currency, method, period_days,
     period_start, period_end, notes, recorded_by)
  values
    (v_payment, p_merchant, p_amount_minor,
     coalesce(nullif(trim(p_currency), ''), 'EGP'), trim(p_method), p_period_days,
     v_start, v_end, p_notes, p_actor);

  if v_has_subscription then
    update public.subscriptions
    set status = 'active', current_period_start = v_start,
        current_period_end = v_end, updated_at = pg_catalog.now(), updated_by = p_actor
    where merchant_id = p_merchant;
  else
    insert into public.subscriptions
      (merchant_id, status, current_period_start, current_period_end, updated_at, updated_by)
    values (p_merchant, 'active', v_start, v_end, pg_catalog.now(), p_actor);
  end if;

  perform public.admin_audit_log(p_actor, 'payment_recorded', p_merchant,
    jsonb_build_object('payment_id', v_payment, 'amount_minor', p_amount_minor,
                       'currency', coalesce(nullif(trim(p_currency), ''), 'EGP'),
                       'method', trim(p_method), 'period_days', p_period_days,
                       'period_end', v_end));

  return jsonb_build_object(
    'payment_id', v_payment,
    'period_start', v_start,
    'period_end', v_end,
    'subscription_status', 'active'
  );
end;
$$;

create or replace function public.admin_set_subscription_status(
  p_actor text, p_merchant uuid, p_status text
) returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
begin
  if coalesce(trim(p_actor), '') = '' then
    raise exception 'operator is required';
  end if;
  if p_status not in ('active', 'suspended', 'cancelled') then
    raise exception 'unsupported subscription status';
  end if;
  if not exists (select 1 from public.merchants where id = p_merchant) then
    raise exception 'merchant not found';
  end if;

  insert into public.subscriptions (merchant_id, status, current_period_end, updated_at, updated_by)
  values (p_merchant, p_status, pg_catalog.now(), pg_catalog.now(), p_actor)
  on conflict (merchant_id) do update
    set status = excluded.status,
        updated_at = pg_catalog.now(),
        updated_by = excluded.updated_by;

  perform public.admin_audit_log(p_actor, 'subscription_status_changed', p_merchant,
    jsonb_build_object('status', p_status));

  return (select to_jsonb(s) from public.subscriptions s where s.merchant_id = p_merchant);
end;
$$;

create or replace function public.admin_list_audit_logs(p_limit integer default 100)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_rows jsonb;
begin
  select coalesce(jsonb_agg(to_jsonb(a) order by a.created_at desc), '[]'::jsonb)
  into v_rows
  from (select * from public.admin_audit_logs
        order by created_at desc limit greatest(1, least(coalesce(p_limit, 100), 500))) a;
  return v_rows;
end;
$$;

-- service_role only. The gateway is the sole caller.
revoke execute on function public.get_device_licence(uuid) from public, anon, authenticated;
revoke execute on function public.redeem_activation_code(text, text, text, text) from public, anon, authenticated;
revoke execute on function public.admin_audit_log(text, text, uuid, jsonb) from public, anon, authenticated;
revoke execute on function public.admin_create_merchant(text, text, text, text, text, text, text, text, integer, integer) from public, anon, authenticated;
revoke execute on function public.admin_create_branch(text, uuid, text, text) from public, anon, authenticated;
revoke execute on function public.admin_list_merchants(text) from public, anon, authenticated;
revoke execute on function public.admin_get_merchant(uuid) from public, anon, authenticated;
revoke execute on function public.admin_update_merchant(text, uuid, text, text, text, text) from public, anon, authenticated;
revoke execute on function public.admin_issue_activation_code(text, uuid, uuid, integer) from public, anon, authenticated;
revoke execute on function public.admin_record_payment(text, uuid, bigint, text, integer, text, text) from public, anon, authenticated;
revoke execute on function public.admin_set_subscription_status(text, uuid, text) from public, anon, authenticated;
revoke execute on function public.admin_list_audit_logs(integer) from public, anon, authenticated;
revoke execute on function sync.push_bundle(jsonb) from public, anon, authenticated;

grant execute on function public.get_device_licence(uuid) to service_role;
grant execute on function public.redeem_activation_code(text, text, text, text) to service_role;
grant execute on function public.admin_audit_log(text, text, uuid, jsonb) to service_role;
grant execute on function public.admin_create_merchant(text, text, text, text, text, text, text, text, integer, integer) to service_role;
grant execute on function public.admin_create_branch(text, uuid, text, text) to service_role;
grant execute on function public.admin_list_merchants(text) to service_role;
grant execute on function public.admin_get_merchant(uuid) to service_role;
grant execute on function public.admin_update_merchant(text, uuid, text, text, text, text) to service_role;
grant execute on function public.admin_issue_activation_code(text, uuid, uuid, integer) to service_role;
grant execute on function public.admin_record_payment(text, uuid, bigint, text, integer, text, text) to service_role;
grant execute on function public.admin_set_subscription_status(text, uuid, text) to service_role;
grant execute on function public.admin_list_audit_logs(integer) to service_role;
grant execute on function sync.push_bundle(jsonb) to service_role;
