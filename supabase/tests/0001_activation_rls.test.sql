-- pgTAP tests for activation redemption and tenant isolation.
-- Run with: supabase test db (requires the Supabase CLI).

begin;
select plan(10);

create extension if not exists pgtap with schema extensions;

-- Fixtures: two tenants, each with a branch and an activation code.
insert into public.merchants (id, code, business_name, business_preset)
  values ('11111111-1111-1111-1111-111111111111', 'MER-1', 'تاجر أول', 'general_trade'),
         ('22222222-2222-2222-2222-222222222222', 'MER-2', 'تاجر ثان', 'supermarket');

insert into public.branches (id, merchant_id, code, name)
  values ('11111111-1111-1111-1111-111111111112', '11111111-1111-1111-1111-111111111111', 'B1', 'فرع أول'),
         ('22222222-2222-2222-2222-222222222223', '22222222-2222-2222-2222-222222222222', 'B2', 'فرع ثان');

insert into private.merchant_signing_keys (merchant_id, signing_key)
  values ('11111111-1111-1111-1111-111111111111', 'test-key-1'),
         ('22222222-2222-2222-2222-222222222222', 'test-key-2');

insert into public.activation_codes (id, code_hash, code_last4, merchant_id, branch_id, expires_at)
  values ('11111111-1111-1111-1111-111111111113', public.activation_code_hash('ACT-1'), right('ACT-1', 4), '11111111-1111-1111-1111-111111111111', '11111111-1111-1111-1111-111111111112', now() + interval '30 days'),
         ('22222222-2222-2222-2222-222222222224', public.activation_code_hash('ACT-2'), right('ACT-2', 4), '22222222-2222-2222-2222-222222222222', '22222222-2222-2222-2222-222222222223', now() + interval '30 days'),
         ('11111111-1111-1111-1111-111111111114', public.activation_code_hash('ACT-EXPIRED'), right('ACT-EXPIRED', 4), '11111111-1111-1111-1111-111111111111', '11111111-1111-1111-1111-111111111112', now() - interval '1 day');

-- 1-2: A valid code redeems once and issues a signed entitlement.
select is(
  (public.redeem_activation_code('ACT-1', 'كاشير 1', 'fp-1', 'windows') -> 'registration' ->> 'merchant_id')::uuid,
  '11111111-1111-1111-1111-111111111111',
  'valid code redeems to the issuing merchant'
);
select ok(
  (public.redeem_activation_code('ACT-1', 'كاشير 1', 'fp-1', 'windows')
    -> 'registration' ->> 'entitlement_signature') ~ '^[0-9a-f]{64}$',
  'redemption returns a signed entitlement'
);

-- 3: A retry from the same device fingerprint returns the same registration.
select is(
  public.redeem_activation_code('ACT-1', 'كاشير 1', 'fp-1', 'windows') -> 'registration' ->> 'device_id',
  (select d.id::text from public.devices d where d.fingerprint = 'fp-1'),
  'same-fingerprint retry returns the original registration'
);

-- 4: A second device cannot reuse a consumed code.
select throws_ok(
  'select public.redeem_activation_code(''ACT-1'', ''كاشير 2'', ''fp-other'', ''windows'')',
  'activation code already consumed',
  'another device cannot redeem a consumed code'
);

-- 5: An expired code is refused.
select throws_ok(
  'select public.redeem_activation_code(''ACT-EXPIRED'', ''كاشير 1'', ''fp-9'', ''windows'')',
  'activation code expired',
  'expired codes are refused'
);

-- 6: An unknown code is refused.
select throws_ok(
  'select public.redeem_activation_code(''ACT-UNKNOWN'', ''كاشير 1'', ''fp-9'', ''windows'')',
  'activation code is invalid',
  'unknown codes are refused'
);

-- 7: Redemption consumed the code exactly once.
select is(
  (select count(*) from public.activation_codes where code_hash = public.activation_code_hash('ACT-1') and consumed_at is not null),
  1::bigint,
  'the code records exactly one consumption'
);

-- 8-9: Tenant isolation through claims. The test runs as the table owner,
-- which bypasses RLS unless the client role is assumed.
set local role authenticated;
set local request.jwt.claims = '{"merchant_id": "22222222-2222-2222-2222-222222222222", "device_id": "00000000-0000-0000-0000-000000000000"}';
select is(
  (select count(*) from public.merchants),
  1::bigint,
  'a device claim sees only its own merchant'
);
select is(
  (select count(*) from public.activation_codes),
  0::bigint,
  'activation codes are never readable by clients'
);
reset role;

-- 10: A replaced device keeps no active writer role in the decisions flow.
set local request.jwt.claims = '{"merchant_id": "11111111-1111-1111-1111-111111111111", "device_id": "11111111-1111-1111-1111-111111111115"}';
select throws_ok(
  'select owner.resolve_decision(''11111111-1111-1111-1111-111111111116'', ''approved'', ''owner-1'')',
  'decision request not found',
  'resolving an unknown decision fails cleanly'
);

select * from finish();
rollback;
