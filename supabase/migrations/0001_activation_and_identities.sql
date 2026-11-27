-- 0001: Tenant identities and single-use activation redemption.
--
-- The signing key lives in a private schema that no API role can read; the
-- client only ever receives HMAC signatures over its entitlement payload.

create schema if not exists private;
revoke all on schema private from anon, authenticated, public;

create table public.merchants (
  id uuid primary key default gen_random_uuid(),
  code text unique not null,
  business_name text not null,
  business_preset text not null,
  currency text not null default 'EGP',
  created_at timestamptz not null default now()
);

create table public.branches (
  id uuid primary key default gen_random_uuid(),
  merchant_id uuid not null references public.merchants on delete cascade,
  code text not null,
  name text not null,
  status text not null default 'active',
  business_time_zone text not null default 'Africa/Cairo',
  unique (merchant_id, code)
);

create table public.activation_codes (
  id uuid primary key default gen_random_uuid(),
  code text unique not null,
  merchant_id uuid not null references public.merchants on delete cascade,
  branch_id uuid not null references public.branches on delete cascade,
  expires_at timestamptz not null,
  consumed_at timestamptz,
  consumed_by_fingerprint text
);

create table public.writer_identities (
  id uuid primary key default gen_random_uuid(),
  merchant_id uuid not null references public.merchants on delete cascade,
  branch_id uuid not null references public.branches on delete cascade,
  status text not null default 'active',
  created_at timestamptz not null default now()
);

create table public.devices (
  id uuid primary key default gen_random_uuid(),
  merchant_id uuid not null references public.merchants on delete cascade,
  branch_id uuid not null references public.branches on delete cascade,
  fingerprint text not null,
  device_name text not null,
  platform text not null,
  writer_id uuid not null references public.writer_identities on delete restrict,
  status text not null default 'active',
  activated_at timestamptz not null default now(),
  unique (merchant_id, fingerprint)
);

create table public.entitlements (
  device_id uuid primary key references public.devices on delete cascade,
  expires_at timestamptz not null,
  signature text not null
);

-- HMAC key per merchant, only readable by the security-definer functions.
create table private.merchant_signing_keys (
  merchant_id uuid primary key references public.merchants on delete cascade,
  signing_key text not null
);

create extension if not exists pgcrypto;

-- Redeems an activation code exactly once. A retry from the same device
-- fingerprint returns the original registration; a different device sharing
-- the code is refused.
create or replace function public.redeem_activation_code(
  p_code text,
  p_device_name text,
  p_fingerprint text,
  p_platform text
) returns jsonb
language plpgsql
security definer
set search_path = public, private, extensions
as $$
declare
  v_code public.activation_codes;
  v_device public.devices;
  v_writer uuid;
  v_signature text;
  v_expires timestamptz;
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

  if v_code.consumed_at is not null then
    if v_code.consumed_by_fingerprint = p_fingerprint then
      -- Idempotent retry: return the original registration.
      select * into v_device from public.devices
        where merchant_id = v_code.merchant_id
          and fingerprint = p_fingerprint;
      if not found then
        raise exception 'registered device not found';
      end if;
      return jsonb_build_object(
        'registration', jsonb_build_object(
          'merchant_id', v_device.merchant_id,
          'branch_id', v_device.branch_id,
          'device_id', v_device.id,
          'writer_id', v_device.writer_id,
          'merchant_code', (select m.code from public.merchants m where m.id = v_device.merchant_id),
          'business_name', (select m.business_name from public.merchants m where m.id = v_device.merchant_id),
          'branch_code', (select b.code from public.branches b where b.id = v_device.branch_id),
          'branch_name', (select b.name from public.branches b where b.id = v_device.branch_id),
          'business_preset', (select m.business_preset from public.merchants m where m.id = v_device.merchant_id),
          'entitlement_expires_at', (select e.expires_at from public.entitlements e where e.device_id = v_device.id),
          'entitlement_signature', (select e.signature from public.entitlements e where e.device_id = v_device.id)
        )
      );
    end if;
    raise exception 'activation code already consumed';
  end if;

  if v_code.expires_at < now() then
    raise exception 'activation code expired';
  end if;

  insert into public.writer_identities (merchant_id, branch_id)
    values (v_code.merchant_id, v_code.branch_id)
    returning id into v_writer;

  insert into public.devices (merchant_id, branch_id, fingerprint, device_name, platform, writer_id)
    values (v_code.merchant_id, v_code.branch_id, p_fingerprint, p_device_name, coalesce(p_platform, 'unknown'), v_writer)
    returning * into v_device;

  v_expires := v_code.expires_at;
  select hmac(
    v_device.id::text || ':' || v_writer::text || ':' || extract(epoch from v_expires)::text,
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
    set consumed_at = now(), consumed_by_fingerprint = p_fingerprint
    where id = v_code.id;

  return jsonb_build_object(
    'registration', jsonb_build_object(
      'merchant_id', v_device.merchant_id,
      'branch_id', v_device.branch_id,
      'device_id', v_device.id,
      'writer_id', v_device.writer_id,
      'merchant_code', (select m.code from public.merchants m where m.id = v_device.merchant_id),
      'business_name', (select m.business_name from public.merchants m where m.id = v_device.merchant_id),
      'branch_code', (select b.code from public.branches b where b.id = v_device.branch_id),
      'branch_name', (select b.name from public.branches b where b.id = v_device.branch_id),
      'business_preset', (select m.business_preset from public.merchants m where m.id = v_device.merchant_id),
      'entitlement_expires_at', v_expires,
      'entitlement_signature', encode(v_signature, 'hex')
    )
  );
end;
$$;

-- Devices authenticate with a server-issued token carrying merchant/branch
-- and device claims; rows are readable only within the caller's tenant.
alter table public.merchants enable row level security;
alter table public.branches enable row level security;
alter table public.devices enable row level security;
alter table public.entitlements enable row level security;
alter table public.writer_identities enable row level security;
alter table public.activation_codes enable row level security;

create policy "tenant scoped merchant read" on public.merchants
  for select using (
    id = (nullif(current_setting('request.jwt.claims', true)::jsonb ->> 'merchant_id', '')::uuid)
  );

create policy "tenant scoped branch read" on public.branches
  for select using (
    merchant_id = (nullif(current_setting('request.jwt.claims', true)::jsonb ->> 'merchant_id', '')::uuid)
  );

create policy "device reads its own row" on public.devices
  for select using (
    merchant_id = (nullif(current_setting('request.jwt.claims', true)::jsonb ->> 'merchant_id', '')::uuid)
    and id = (nullif(current_setting('request.jwt.claims', true)::jsonb ->> 'device_id', '')::uuid)
  );

create policy "device reads its own entitlement" on public.entitlements
  for select using (
    device_id = (nullif(current_setting('request.jwt.claims', true)::jsonb ->> 'device_id', '')::uuid)
  );

create policy "tenant scoped writer read" on public.writer_identities
  for select using (
    merchant_id = (nullif(current_setting('request.jwt.claims', true)::jsonb ->> 'merchant_id', '')::uuid)
  );

-- Activation codes are never exposed to clients; redemption is RPC-only.
create policy "no direct activation code access" on public.activation_codes
  for select using (false);
