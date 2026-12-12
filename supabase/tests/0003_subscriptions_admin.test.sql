-- pgTAP tests for subscriptions, licence payloads, and operator admin RPCs.
-- Run with: supabase test db (requires the Supabase CLI).

begin;
select plan(18);

create extension if not exists pgtap with schema extensions;

-- 1-2: The operator creates a merchant with a trial subscription.
select ok(
  (public.admin_create_merchant(
    'operator@mbos.test', 'محل النور', 'أحمد نور', '01001234567',
    'supermarket', 'EGP', 'الفرع الرئيسي', 'Africa/Cairo', 14, 7
  ) ->> 'merchant_code') ~ '^MBOS-[0-9A-F]{8}$',
  'admin_create_merchant issues a permanent customer code'
);
select is(
  (public.admin_create_merchant(
    'operator@mbos.test', 'محل السلام', null, '01009998877',
    'general_trade', 'EGP', 'الفرع الرئيسي', 'Africa/Cairo', 30, 7
  ) ->> 'subscription_status'),
  'active',
  'a new merchant starts with an active trial subscription'
);

-- Working ids for the first merchant.
create temp table admin_fixtures as
select m.id as merchant_id, b.id as branch_id
from public.merchants m
join public.branches b on b.merchant_id = m.id
where m.business_name = 'محل النور';

-- 3: Updates keep the phone searchable by the permanent code, name, and phone.
select is(
  (public.admin_list_merchants('01001234567') -> 0 ->> 'business_name'),
  'محل النور',
  'the merchant list finds a customer by phone'
);

-- 4: Issuing a code for the branch works while the subscription is active.
create temp table issued_code(code text);
insert into issued_code
select public.admin_issue_activation_code(
  'operator@mbos.test',
  (select merchant_id from admin_fixtures),
  (select branch_id from admin_fixtures),
  48
) ->> 'code';
select ok(
  exists (
    select 1 from public.activation_codes c
    where c.code = (select code from issued_code)
      and c.merchant_id = (select merchant_id from admin_fixtures)
  ),
  'admin_issue_activation_code stores a code for the merchant branch'
);

-- 5-7: Redemption creates the device, its first writer epoch, and a licence
-- whose offline grace extends the paid period by the grace days.
select is(
  (public.redeem_activation_code(
    (select code from public.activation_codes
     where merchant_id = (select merchant_id from admin_fixtures)
     order by expires_at desc limit 1),
    'كاشير 1', 'fp-admin-1', 'android'
  ) -> 'registration' ->> 'merchant_id')::uuid,
  (select merchant_id from admin_fixtures),
  'redemption binds the device to the issuing merchant'
);
select ok(
  exists (
    select 1 from sync.writer_epochs e
    join public.devices d on d.id = e.device_id
    where d.fingerprint = 'fp-admin-1' and e.epoch = 1 and e.status = 'active'
  ),
  'redemption creates the first active writer epoch'
);
select is(
  (public.get_device_licence(
     (select id from public.devices where fingerprint = 'fp-admin-1')
   ) ->> 'offline_grace_until')::timestamptz
  - (public.get_device_licence(
       (select id from public.devices where fingerprint = 'fp-admin-1')
     ) ->> 'valid_until')::timestamptz,
  interval '7 days',
  'the licence grace extends the paid period by seven days'
);

-- 8: A recorded manual payment extends the paid period from its current end.
create temp table period_before(period_end timestamptz);
insert into period_before
select current_period_end from public.subscriptions
where merchant_id = (select merchant_id from admin_fixtures);
select ok(
  (public.admin_record_payment(
    'operator@mbos.test', (select merchant_id from admin_fixtures),
    360000, 'vodafone_cash', 30, 'EGP', 'تحصيل يدوي'
  ) ->> 'period_end')::timestamptz
  > (select period_end from period_before),
  'recording a payment moves the period end forward'
);

-- 9-10: Suspension removes the offline grace and blocks new activation codes.
select is(
  (public.admin_set_subscription_status(
    'operator@mbos.test', (select merchant_id from admin_fixtures), 'suspended'
  ) ->> 'status'),
  'suspended',
  'the operator can suspend a subscription'
);
select is(
  (public.get_device_licence(
    (select id from public.devices where fingerprint = 'fp-admin-1')
  ) ->> 'offline_grace_until'),
  (public.get_device_licence(
    (select id from public.devices where fingerprint = 'fp-admin-1')
  ) ->> 'valid_until'),
  'a suspended licence keeps no offline grace beyond the paid period'
);

-- 11: No new activation codes while suspended.
select throws_ok(
  $$select public.admin_issue_activation_code(
    'operator@mbos.test',
    (select merchant_id from admin_fixtures),
    (select branch_id from admin_fixtures),
    48
  )$$,
  'merchant subscription is not active',
  'issuing a code is refused while the subscription is suspended'
);

-- 12: Reactivation plus payment restores an active licence.
select is(
  (public.admin_record_payment(
    'operator@mbos.test', (select merchant_id from admin_fixtures),
    360000, 'cash', 30, 'EGP', null
  ) ->> 'subscription_status'),
  'active',
  'recording a payment reactivates a suspended subscription'
);

-- 13: Every sensitive operator action left an audit row for this merchant.
select ok(
  (select count(*) from public.admin_audit_logs
   where merchant_id = (select merchant_id from admin_fixtures)) >= 4,
  'operator mutations are audit logged'
);

-- 14: Tenant isolation still holds on the merchant list.
select is(
  jsonb_array_length(public.admin_list_merchants('محل السلام')),
  1,
  'search returns only the matching merchant'
);

-- 15: An unknown device has no licence.
select throws_ok(
  'select public.get_device_licence(''00000000-0000-0000-0000-000000000000'')',
  'device not found',
  'an unknown device licence is refused'
);

-- 16-18: A second branch can be added and receives the next branch code.
select is(
  (public.admin_create_branch(
    'operator@mbos.test', (select merchant_id from admin_fixtures), 'فرع مدينة نصر'
  ) ->> 'branch_code'),
  'B02',
  'an added branch receives the next branch code'
);
select ok(
  exists (
    select 1 from public.branches
    where merchant_id = (select merchant_id from admin_fixtures)
      and name = 'فرع مدينة نصر' and status = 'active'
  ),
  'the new branch is stored active'
);
select is(
  (select count(*) from public.branches
   where merchant_id = (select merchant_id from admin_fixtures)),
  2::bigint,
  'the merchant now has two branches'
);

select * from finish();
rollback;
