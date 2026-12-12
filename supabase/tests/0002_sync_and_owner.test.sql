-- pgTAP tests for bundle ingest idempotency, read cursors, and decision
-- transitions. Run with: supabase test db.

begin;
select plan(20);

create extension if not exists pgtap with schema extensions;

insert into public.merchants (id, code, business_name, business_preset)
  values ('11111111-1111-1111-1111-111111111111', 'MER-1', 'تاجر أول', 'general_trade'),
         ('22222222-2222-2222-2222-222222222222', 'MER-2', 'تاجر ثان', 'general_trade');

insert into public.branches (id, merchant_id, code, name)
  values ('11111111-1111-1111-1111-111111111112', '11111111-1111-1111-1111-111111111111', 'B1', 'فرع أول'),
         ('22222222-2222-2222-2222-222222222223', '22222222-2222-2222-2222-222222222222', 'B2', 'فرع ثان');

insert into public.writer_identities (id, merchant_id, branch_id)
  values ('11111111-1111-1111-1111-111111111114', '11111111-1111-1111-1111-111111111111', '11111111-1111-1111-1111-111111111112'),
         ('22222222-2222-2222-2222-222222222224', '22222222-2222-2222-2222-222222222222', '22222222-2222-2222-2222-222222222223');

insert into public.devices (id, merchant_id, branch_id, fingerprint, device_name, platform, writer_id)
  values ('11111111-1111-1111-1111-111111111115', '11111111-1111-1111-1111-111111111111', '11111111-1111-1111-1111-111111111112', 'fp-1', 'كاشير', 'windows', '11111111-1111-1111-1111-111111111114'),
         ('22222222-2222-2222-2222-222222222225', '22222222-2222-2222-2222-222222222222', '22222222-2222-2222-2222-222222222223', 'fp-2', 'كاشير 2', 'windows', '22222222-2222-2222-2222-222222222224');

insert into sync.writer_epochs (merchant_id, device_id, epoch)
  values ('11111111-1111-1111-1111-111111111111', '11111111-1111-1111-1111-111111111115', 1);

-- Bundle identity for ingest tests.
select is(
  sync.push_bundle('{
    "merchant_id": "11111111-1111-1111-1111-111111111111",
    "branch_id": "11111111-1111-1111-1111-111111111112",
    "device_id": "11111111-1111-1111-1111-111111111115",
    "transaction_id": "tx-1",
    "action": "sale.checkout",
    "payload_hash": "hash-1",
    "schema_version": 33,
    "writer_epoch": 1,
    "sequence": 1,
    "event_id": "11111111-1111-1111-1111-111111111116",
    "payload": {"total": 100}
  }'::jsonb) ->> 'ok',
  'true',
  'a complete bundle is accepted'
);

-- 2: The same event id is acknowledged as a duplicate, not stored twice.
select is(
  (sync.push_bundle('{
    "merchant_id": "11111111-1111-1111-1111-111111111111",
    "branch_id": "11111111-1111-1111-1111-111111111112",
    "device_id": "11111111-1111-1111-1111-111111111115",
    "transaction_id": "tx-1",
    "action": "sale.checkout",
    "payload_hash": "hash-1",
    "schema_version": 33,
    "writer_epoch": 1,
    "sequence": 1,
    "event_id": "11111111-1111-1111-1111-111111111116",
    "payload": {"total": 100}
  }'::jsonb) ->> 'duplicate')::boolean,
  true,
  're-sending the same event id acknowledges without duplicating'
);
select is(
  (select count(*) from sync.bundles where event_id = '11111111-1111-1111-1111-111111111116'),
  1::bigint,
  'the bundle table holds one row per event identity'
);

select throws_ok(
  $$select sync.push_bundle(jsonb_build_object(
    'merchant_id', '11111111-1111-1111-1111-111111111111',
    'branch_id', '11111111-1111-1111-1111-111111111112',
    'device_id', '11111111-1111-1111-1111-111111111115',
    'transaction_id', 'tx-1', 'action', 'sale.checkout', 'payload_hash', 'changed',
    'schema_version', 33, 'writer_epoch', 1, 'sequence', 1,
    'event_id', '11111111-1111-1111-1111-111111111116', 'payload', '{"total":101}'::jsonb
  ))$$,
  'bundle identity conflicts with the accepted event',
  'a changed payload cannot be acknowledged as a duplicate'
);
select is((select payload ->> 'total' from sync.bundles
  where event_id = '11111111-1111-1111-1111-111111111116'),
  '100', 'a conflicting retry preserves the original event');

-- 4: A retired writer epoch cannot push.
update sync.writer_epochs set status = 'retired' where device_id = '11111111-1111-1111-1111-111111111115';
select throws_ok(
  'select sync.push_bundle(''{"merchant_id": "11111111-1111-1111-1111-111111111111", "branch_id": "11111111-1111-1111-1111-111111111112", "device_id": "11111111-1111-1111-1111-111111111115", "transaction_id": "tx-2", "action": "sale.checkout", "payload_hash": "h", "schema_version": 33, "writer_epoch": 1, "sequence": 2, "event_id": "11111111-1111-1111-1111-111111111117", "payload": {}}''::jsonb)',
  'writer epoch is retired or unknown',
  'a retired writer cannot push new bundles'
);
update sync.writer_epochs set status = 'active' where device_id = '11111111-1111-1111-1111-111111111115';

-- 5: Pull returns the delta with a cursor token.
select ok(
  (sync.pull_delta('11111111-1111-1111-1111-111111111111', '11111111-1111-1111-1111-111111111112')
    ->> 'next_cursor') is not null,
  'pull returns a server-issued cursor'
);

-- 6: Resuming from the cursor returns no further updates.
select is(
  jsonb_array_length(
    sync.pull_delta(
      '11111111-1111-1111-1111-111111111111',
      '11111111-1111-1111-1111-111111111112',
      (select cursor_token from sync.read_pointers where branch_id = '11111111-1111-1111-1111-111111111112')
    ) -> 'updates'
  ),
  0,
  'resuming from the acknowledged cursor returns an empty page'
);

-- 7: Cross-tenant isolation: merchant 2 sees no bundles from merchant 1.
select is(
  jsonb_array_length(sync.pull_delta('22222222-2222-2222-2222-222222222222', '22222222-2222-2222-2222-222222222223') -> 'updates'),
  0,
  'another merchant pulls nothing from this scope'
);

-- 8-11: Decision transitions.
insert into owner.decision_requests (id, merchant_id, branch_id, requested_by, action_type, requested_value, policy_limit)
  values ('11111111-1111-1111-1111-111111111118', '11111111-1111-1111-1111-111111111111', '11111111-1111-1111-1111-111111111112', 'cashier-1', 'discount', 100, 100);

set local request.jwt.claims = '{"merchant_id": "11111111-1111-1111-1111-111111111111", "device_id": "11111111-1111-1111-1111-111111111115"}';
select is(
  owner.resolve_decision('11111111-1111-1111-1111-111111111118', 'approved', 'owner-1', 'ok') ->> 'status',
  'approved',
  'a pending decision resolves once'
);
select throws_ok(
  'select owner.resolve_decision(''11111111-1111-1111-1111-111111111118'', ''rejected'', ''owner-1'', ''late'')',
  'decision request was already resolved',
  'a second concurrent decision is refused'
);
select is(
  (select status from owner.decision_requests where id = '11111111-1111-1111-1111-111111111118'),
  'approved',
  'the first outcome is preserved'
);

-- A rejection requires a reason.
insert into owner.decision_requests (id, merchant_id, branch_id, requested_by, action_type, requested_value, policy_limit)
  values ('11111111-1111-1111-1111-111111111119', '11111111-1111-1111-1111-111111111111', '11111111-1111-1111-1111-111111111112', 'cashier-1', 'discount', 100, 100);
select throws_ok(
  'select owner.resolve_decision(''11111111-1111-1111-1111-111111111119'', ''rejected'', ''owner-1'', null)',
  'a rejection requires a reason',
  'rejecting without a reason fails'
);

-- 12: A tenant-foreign device cannot resolve a decision.
set local request.jwt.claims = '{"merchant_id": "22222222-2222-2222-2222-222222222222", "device_id": "22222222-2222-2222-2222-222222222225"}';
select throws_ok(
  'select owner.resolve_decision(''11111111-1111-1111-1111-111111111119'', ''approved'', ''owner-2'')',
  'decision request belongs to another merchant',
  'a foreign tenant cannot resolve decisions'
);

-- A page boundary must not discard rows, even when devices reuse their
-- sequence numbers after a writer change.
insert into sync.bundles (
  merchant_id, branch_id, device_id, transaction_id, action, payload_hash,
  schema_version, writer_epoch, sequence, event_id, payload
)
select '11111111-1111-1111-1111-111111111111',
       '11111111-1111-1111-1111-111111111112',
       '11111111-1111-1111-1111-111111111115',
       'page-' || n, 'sale.checkout', 'hash-' || n,
       2, 1 + (n % 2), (n / 2) + 1,
       gen_random_uuid(), '{}'::jsonb
from generate_series(2, 201) n;

create temp table pull_pages (page integer primary key, result jsonb);
insert into pull_pages values (1, sync.pull_delta(
  '11111111-1111-1111-1111-111111111111',
  '11111111-1111-1111-1111-111111111112'
));
insert into pull_pages values (2, sync.pull_delta(
  '11111111-1111-1111-1111-111111111111',
  '11111111-1111-1111-1111-111111111112',
  (select result ->> 'next_cursor' from pull_pages where page = 1)
));

select is((select jsonb_array_length(result -> 'updates') from pull_pages where page = 1),
  200, 'the first page respects the page limit');
select is((select jsonb_array_length(result -> 'updates') from pull_pages where page = 2),
  1, 'the next page includes the remaining event');
select is((select count(distinct event ->> 'id')
  from pull_pages cross join lateral jsonb_array_elements(result -> 'updates') as u(event)),
  201::bigint, 'the two pages contain all events exactly once');
select is(sync.pull_delta(
  '11111111-1111-1111-1111-111111111111',
  '11111111-1111-1111-1111-111111111112',
  (select result ->> 'next_cursor' from pull_pages where page = 1)
), (select result from pull_pages where page = 2),
  'the previous cursor remains valid after a lost page response');

select is(sync.pull_delta(
  '11111111-1111-1111-1111-111111111111',
  '11111111-1111-1111-1111-111111111112',
  (select result ->> 'next_cursor' from pull_pages where page = 2)
) ->> 'next_cursor', (select result ->> 'next_cursor' from pull_pages where page = 2),
  'an empty page keeps the last valid cursor');

insert into sync.bundles (
  merchant_id, branch_id, device_id, transaction_id, action, payload_hash,
  schema_version, writer_epoch, sequence, event_id, payload
) values (
  '11111111-1111-1111-1111-111111111111', '11111111-1111-1111-1111-111111111112',
  '11111111-1111-1111-1111-111111111115', 'replacement-first', 'sale.checkout',
  'hash-replacement-first', 2, 3, 1, gen_random_uuid(), '{}'::jsonb
);

select is(sync.pull_delta(
  '11111111-1111-1111-1111-111111111111',
  '11111111-1111-1111-1111-111111111112',
  (select result ->> 'next_cursor' from pull_pages where page = 2)
) -> 'updates' -> 0 ->> 'entity_id', 'replacement-first',
  'a newly received event with a lower writer sequence is still delivered');

select * from finish();
rollback;
