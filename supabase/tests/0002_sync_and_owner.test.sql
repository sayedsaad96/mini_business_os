-- pgTAP tests for bundle ingest integrity, scoped read cursors, and decision
-- transitions. Run with: supabase test db.

begin;
select plan(40);

create extension if not exists pgtap with schema extensions;

insert into public.merchants (id, code, business_name, business_preset)
  values ('11111111-1111-1111-1111-111111111111', 'MER-1', 'تاجر أول', 'general_trade'),
         ('22222222-2222-2222-2222-222222222222', 'MER-2', 'تاجر ثان', 'general_trade');

insert into public.branches (id, merchant_id, code, name)
  values ('11111111-1111-1111-1111-111111111112', '11111111-1111-1111-1111-111111111111', 'B1', 'فرع أول'),
         ('22222222-2222-2222-2222-222222222223', '22222222-2222-2222-2222-222222222222', 'B2', 'فرع ثان'),
         ('11111111-1111-1111-1111-111111111113', '11111111-1111-1111-1111-111111111111', 'B3', 'فرع الصفحات');

insert into public.writer_identities (id, merchant_id, branch_id)
  values ('11111111-1111-1111-1111-111111111114', '11111111-1111-1111-1111-111111111111', '11111111-1111-1111-1111-111111111112'),
         ('22222222-2222-2222-2222-222222222224', '22222222-2222-2222-2222-222222222222', '22222222-2222-2222-2222-222222222223'),
         ('11111111-1111-1111-1111-111111111160', '11111111-1111-1111-1111-111111111111', '11111111-1111-1111-1111-111111111113');

insert into public.devices (id, merchant_id, branch_id, fingerprint, device_name, platform, writer_id)
  values ('11111111-1111-1111-1111-111111111115', '11111111-1111-1111-1111-111111111111', '11111111-1111-1111-1111-111111111112', 'fp-1', 'كاشير', 'windows', '11111111-1111-1111-1111-111111111114'),
         ('22222222-2222-2222-2222-222222222225', '22222222-2222-2222-2222-222222222222', '22222222-2222-2222-2222-222222222223', 'fp-2', 'كاشير 2', 'windows', '22222222-2222-2222-2222-222222222224'),
         ('11111111-1111-1111-1111-111111111161', '11111111-1111-1111-1111-111111111111', '11111111-1111-1111-1111-111111111113', 'fp-page', 'كاشير الصفحات', 'windows', '11111111-1111-1111-1111-111111111160');

-- Owner devices have no writer identity; only an active owner may resolve or
-- replace writers.
insert into public.devices (id, merchant_id, branch_id, fingerprint, device_name, platform, role, writer_id)
  values ('11111111-1111-1111-1111-111111111150', '11111111-1111-1111-1111-111111111111', '11111111-1111-1111-1111-111111111112', 'fp-owner-1', 'Owner 1', 'windows', 'owner', null),
         ('22222222-2222-2222-2222-222222222250', '22222222-2222-2222-2222-222222222222', '22222222-2222-2222-2222-222222222223', 'fp-owner-2', 'Owner 2', 'windows', 'owner', null);

insert into sync.writer_epochs (merchant_id, device_id, branch_id, epoch)
  values ('11111111-1111-1111-1111-111111111111', '11111111-1111-1111-1111-111111111115', '11111111-1111-1111-1111-111111111112', 1),
         ('11111111-1111-1111-1111-111111111111', '11111111-1111-1111-1111-111111111161', '11111111-1111-1111-1111-111111111113', 1);

-- Build a sealed v2 bundle. Effects carry the same merchant/branch as the
-- verified writer, exactly like the Dart posting gateway.
create function pg_temp.seal(p_bundle jsonb) returns jsonb
language sql
immutable
as $$
  select (p_bundle - 'payload_hash')
    || jsonb_build_object(
      'payload_hash', sync.bundle_hash(p_bundle - 'payload_hash')
    );
$$;

create function pg_temp.make_bundle(
  p_event uuid,
  p_tx text,
  p_sequence bigint,
  p_version integer default 2,
  p_hash text default null
) returns jsonb
language plpgsql
as $$
declare
  v_bundle jsonb;
begin
  v_bundle := jsonb_build_object(
    'schema_version', p_version,
    'event_id', p_event,
    'transaction_id', p_tx,
    'merchant_id', '11111111-1111-1111-1111-111111111111',
    'branch_id', '11111111-1111-1111-1111-111111111112',
    'device_id', '11111111-1111-1111-1111-111111111115',
    'writer_epoch', 1,
    'device_sequence', p_sequence,
    'action', 'sale.checkout',
    'effects', jsonb_build_object(
      'payments', '[]'::jsonb,
      'sale', jsonb_build_object(
        'id', p_tx,
        'merchant_id', '11111111-1111-1111-1111-111111111111',
        'branch_id', '11111111-1111-1111-1111-111111111112',
        'total_amount', 100
      ),
      'sale_items', '[]'::jsonb
    )
  );
  if p_hash is not null then
    return v_bundle || jsonb_build_object('payload_hash', p_hash);
  end if;
  return pg_temp.seal(v_bundle);
end;
$$;

-- 1-2: The canonical form and fingerprint are one cross-language contract.
select is(
  sync.canonical_json(
    '{"z":[1,true,null,{"b":"نص","a":2}],"a":{"d":4,"c":3},"schema_version":2}'::jsonb
  ),
  '{"a":{"c":3,"d":4},"schema_version":2,"z":[1,true,null,{"a":2,"b":"نص"}]}',
  'canonical JSON sorts nested keys and preserves list order'
);

select is(
  sync.bundle_hash(pg_temp.make_bundle(
    '11111111-1111-1111-1111-111111111116',
    '11111111-1111-1111-1111-111111111120', 1
  )),
  '8681127b04387d8fbfd7101e6af33dcfecac278823d6441ecf2bf358d338c721',
  'the bundle fingerprint matches the Dart client fixture'
);

-- 3-4: A complete v2 bundle is accepted exactly once.
select is(
  (sync.push_bundle(pg_temp.make_bundle(
    '11111111-1111-1111-1111-111111111116',
    '11111111-1111-1111-1111-111111111120', 1
  )) ->> 'ok'),
  'true',
  'a complete v2 bundle is accepted'
);

select is(
  (sync.push_bundle(pg_temp.make_bundle(
    '11111111-1111-1111-1111-111111111116',
    '11111111-1111-1111-1111-111111111120', 1
  )) ->> 'duplicate')::boolean,
  true,
  're-sending the same event id acknowledges without duplicating'
);
select is(
  (select count(*) from sync.bundles where event_id = '11111111-1111-1111-1111-111111111116'),
  1::bigint,
  'the bundle table holds one row per event identity'
);

-- 5-6: An unsupported declared version is refused and recorded.
select is(
  sync.push_bundle(pg_temp.make_bundle(
    '11111111-1111-1111-1111-111111111130',
    'tx-unsupported', 2, 3
  )) ->> 'error_code',
  'unsupported_schema_version',
  'a bundle with an unsupported schema version is refused'
);
select is(
  (select count(*) from sync.push_rejections
    where event_id = '11111111-1111-1111-1111-111111111130'
      and reason = 'unsupported_schema_version'),
  1::bigint,
  'the unsupported version is recorded as a rejection'
);

-- 7-9: Changing the content without or with a new fingerprint is refused.
select is(
  sync.push_bundle(
    jsonb_set(
      pg_temp.make_bundle(
        '11111111-1111-1111-1111-111111111116',
        '11111111-1111-1111-1111-111111111120', 1
      ),
      '{effects,sale,total_amount}', '101'::jsonb
    )
  ) ->> 'error_code',
  'payload_hash_mismatch',
  'changing the payload without the fingerprint is rejected'
);
select is(
  sync.push_bundle(
    pg_temp.seal(
      jsonb_set(
        pg_temp.make_bundle(
          '11111111-1111-1111-1111-111111111116',
          '11111111-1111-1111-1111-111111111120', 1
        ),
        '{effects,sale,total_amount}', '101'::jsonb
      )
    )
  ) ->> 'error_code',
  'event_identity_conflict',
  'a re-signed mutation of an accepted event is rejected'
);
select is(
  (select payload #>> '{effects,sale,total_amount}' from sync.bundles
    where event_id = '11111111-1111-1111-1111-111111111116'),
  '100',
  'a conflicting mutation preserves the accepted event'
);

-- 10-13: Gaps are visible and recoverable once the missing event arrives.
select is(
  sync.push_bundle(pg_temp.make_bundle(
    '11111111-1111-1111-1111-111111111140', 'tx-3', 3
  )) ->> 'error_code',
  'sequence_gap',
  'an out-of-order device sequence is refused'
);
select is(
  (select count(*) from sync.push_rejections
    where event_id = '11111111-1111-1111-1111-111111111140'
      and reason = 'sequence_gap'),
  1::bigint,
  'the gap is recorded for reconciliation'
);
select is(
  sync.push_bundle(pg_temp.make_bundle(
    '11111111-1111-1111-1111-111111111117', 'tx-2', 2
  )) ->> 'ok',
  'true',
  'the missing sequence can be filled'
);
select is(
  sync.push_bundle(pg_temp.make_bundle(
    '11111111-1111-1111-1111-111111111140', 'tx-3', 3
  )) ->> 'ok',
  'true',
  'the previously rejected gap is accepted after its predecessor'
);

-- 14: Reusing an accepted sequence for another event is a conflict.
select is(
  sync.push_bundle(pg_temp.make_bundle(
    '11111111-1111-1111-1111-111111111141', 'tx-reused', 2
  )) ->> 'error_code',
  'sequence_conflict',
  'a reused device sequence is refused'
);

-- 15-17: Effects must stay inside the verified scope and transaction.
select is(
  sync.push_bundle(
    pg_temp.seal(
      jsonb_set(
        pg_temp.make_bundle(
          '11111111-1111-1111-1111-111111111142', 'tx-4', 4
        ),
        '{effects,sale,branchId}',
        '"22222222-2222-2222-2222-222222222223"'::jsonb
      )
    )
  ) ->> 'error_code',
  'scope_mismatch',
  'an effect from another branch is refused'
);
select is(
  sync.push_bundle(
    pg_temp.seal(
      jsonb_set(
        pg_temp.make_bundle(
          '11111111-1111-1111-1111-111111111143', 'tx-4', 4
        ),
        '{effects,sale,id}', '"another-transaction"'::jsonb
      )
    )
  ) ->> 'error_code',
  'transaction_mismatch',
  'an effect that does not match transaction_id is refused'
);
select is(
  sync.push_bundle(pg_temp.make_bundle(
    '11111111-1111-1111-1111-111111111144', 'tx-4', 4
  )) ->> 'ok',
  'true',
  'a correctly ordered bundle is still accepted'
);

-- 18: A retired writer epoch is refused without hiding the reason.
update sync.writer_epochs set status = 'retired'
  where device_id = '11111111-1111-1111-1111-111111111115';
select is(
  sync.push_bundle(pg_temp.make_bundle(
    '11111111-1111-1111-1111-111111111145', 'tx-5', 5
  )) ->> 'error_code',
  'writer_scope_invalid',
  'a retired writer cannot push new bundles'
);
update sync.writer_epochs set status = 'active'
  where device_id = '11111111-1111-1111-1111-111111111115';

-- 19-21: Posting pull exposes committed bundles under its own cursor.
select is(
  jsonb_array_length(sync.pull_delta(
    '11111111-1111-1111-1111-111111111111',
    '11111111-1111-1111-1111-111111111112',
    null, 'posting'
  ) -> 'updates'),
  4,
  'posting pull returns every committed bundle'
);
select ok(
  sync.pull_delta(
    '11111111-1111-1111-1111-111111111111',
    '11111111-1111-1111-1111-111111111112',
    null, 'posting'
  ) ->> 'next_cursor' is not null,
  'posting pull returns a scoped cursor'
);
select is(
  jsonb_array_length(
    sync.pull_delta(
      '11111111-1111-1111-1111-111111111111',
      '11111111-1111-1111-1111-111111111112',
      (select cursor_token from sync.pull_cursors
        where branch_id = '11111111-1111-1111-1111-111111111112'
          and scope = 'posting'
        order by delivery_position desc limit 1),
      'posting'
    ) -> 'updates'
  ),
  0,
  'resuming the posting cursor returns an empty page'
);

-- 22: The control scope starts empty and does not share the posting cursor.
select is(
  jsonb_array_length(sync.pull_delta(
    '11111111-1111-1111-1111-111111111111',
    '11111111-1111-1111-1111-111111111112',
    (select cursor_token from sync.pull_cursors
      where branch_id = '11111111-1111-1111-1111-111111111112'
        and scope = 'posting'
      order by delivery_position desc limit 1),
    'control'
  ) -> 'updates'),
  0,
  'a posting cursor does not open the control stream'
);

-- 23-27: Decision transitions and their control event.
insert into owner.decision_requests (id, merchant_id, branch_id, requested_by, action_type, requested_value, policy_limit)
  values ('11111111-1111-1111-1111-111111111118', '11111111-1111-1111-1111-111111111111', '11111111-1111-1111-1111-111111111112', 'cashier-1', 'discount', 100, 100);

set local request.jwt.claims = '{"merchant_id": "11111111-1111-1111-1111-111111111111", "device_id": "11111111-1111-1111-1111-111111111150"}';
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

insert into owner.decision_requests (id, merchant_id, branch_id, requested_by, action_type, requested_value, policy_limit)
  values ('11111111-1111-1111-1111-111111111119', '11111111-1111-1111-1111-111111111111', '11111111-1111-1111-1111-111111111112', 'cashier-1', 'discount', 100, 100);
select throws_ok(
  'select owner.resolve_decision(''11111111-1111-1111-1111-111111111119'', ''rejected'', ''owner-1'', null)',
  'a rejection requires a reason',
  'rejecting without a reason fails'
);

set local request.jwt.claims = '{"merchant_id": "22222222-2222-2222-2222-222222222222", "device_id": "22222222-2222-2222-2222-222222222250"}';
select throws_ok(
  'select owner.resolve_decision(''11111111-1111-1111-1111-111111111119'', ''approved'', ''owner-2'')',
  'decision request belongs to another merchant',
  'a foreign tenant cannot resolve decisions'
);

-- 28-30: The approved decision is delivered through control only.
select is(
  sync.pull_delta(
    '11111111-1111-1111-1111-111111111111',
    '11111111-1111-1111-1111-111111111112',
    null, 'control'
  ) -> 'updates' -> 0 ->> 'entity_id',
  '11111111-1111-1111-1111-111111111118',
  'control pull delivers the decision to the branch'
);
select is(
  sync.pull_delta(
    '11111111-1111-1111-1111-111111111111',
    '11111111-1111-1111-1111-111111111112',
    null, 'control'
  ) -> 'updates' -> 0 #>> '{data,status}',
  'approved',
  'the control event carries the decision outcome'
);
select ok(
  sync.pull_delta(
    '11111111-1111-1111-1111-111111111111',
    '11111111-1111-1111-1111-111111111112',
    null, 'control'
  ) ->> 'next_cursor' is not null,
  'control pull returns its own cursor'
);

-- 31-32: The control cursor and the posting stream stay independent.
select is(
  jsonb_array_length(
    sync.pull_delta(
      '11111111-1111-1111-1111-111111111111',
      '11111111-1111-1111-1111-111111111112',
      (select cursor_token from sync.pull_cursors
        where branch_id = '11111111-1111-1111-1111-111111111112'
          and scope = 'control'
        order by delivery_position desc limit 1),
      'control'
    ) -> 'updates'
  ),
  0,
  'resuming the control cursor returns an empty page'
);
select is(
  jsonb_array_length(
    sync.pull_delta(
      '11111111-1111-1111-1111-111111111111',
      '11111111-1111-1111-1111-111111111112',
      (select cursor_token from sync.pull_cursors
        where branch_id = '11111111-1111-1111-1111-111111111112'
          and scope = 'posting'
        order by delivery_position desc limit 1),
      'posting'
    ) -> 'updates'
  ),
  0,
  'the decision did not enter the posting stream'
);

-- 33: Cross-tenant isolation.
select is(
  jsonb_array_length(sync.pull_delta(
    '22222222-2222-2222-2222-222222222222',
    '22222222-2222-2222-2222-222222222223',
    null, 'posting'
  ) -> 'updates'),
  0,
  'another merchant pulls nothing from this scope'
);

-- 34-38: A page boundary must not discard rows, even when devices reuse their
-- sequence numbers after a writer change.
insert into sync.bundles (
  merchant_id, branch_id, device_id, transaction_id, action, payload_hash,
  schema_version, writer_epoch, sequence, event_id, payload
)
select '11111111-1111-1111-1111-111111111111',
       '11111111-1111-1111-1111-111111111113',
       '11111111-1111-1111-1111-111111111161',
       'page-' || n, 'sale.checkout', 'hash-' || n,
       2, 1, (n / 2) + 1,
       gen_random_uuid(), '{}'::jsonb
from generate_series(1, 201) n;

create temp table pull_pages (page integer primary key, result jsonb);
insert into pull_pages values (1, sync.pull_delta(
  '11111111-1111-1111-1111-111111111111',
  '11111111-1111-1111-1111-111111111113',
  null, 'posting'
));
insert into pull_pages values (2, sync.pull_delta(
  '11111111-1111-1111-1111-111111111111',
  '11111111-1111-1111-1111-111111111113',
  (select result ->> 'next_cursor' from pull_pages where page = 1),
  'posting'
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
  '11111111-1111-1111-1111-111111111113',
  (select result ->> 'next_cursor' from pull_pages where page = 1),
  'posting'
), (select result from pull_pages where page = 2),
  'the previous cursor remains valid after a lost page response');
select is(sync.pull_delta(
  '11111111-1111-1111-1111-111111111111',
  '11111111-1111-1111-1111-111111111113',
  (select result ->> 'next_cursor' from pull_pages where page = 2),
  'posting'
) ->> 'next_cursor', (select result ->> 'next_cursor' from pull_pages where page = 2),
  'an empty page keeps the last valid cursor');

-- 39: A newly received event with a lower writer sequence is still delivered
-- after the previously acknowledged posting cursor.
insert into sync.bundles (
  merchant_id, branch_id, device_id, transaction_id, action, payload_hash,
  schema_version, writer_epoch, sequence, event_id, payload
) values (
  '11111111-1111-1111-1111-111111111111', '11111111-1111-1111-1111-111111111112',
  '11111111-1111-1111-1111-111111111115', 'replacement-first', 'sale.checkout',
  'hash-replacement-first', 2, 1, 1, gen_random_uuid(), '{}'::jsonb
);

select is(sync.pull_delta(
  '11111111-1111-1111-1111-111111111111',
  '11111111-1111-1111-1111-111111111112',
  (select cursor_token from sync.pull_cursors
    where branch_id = '11111111-1111-1111-1111-111111111112'
      and scope = 'posting'
    order by delivery_position desc limit 1),
  'posting'
) -> 'updates' -> 0 ->> 'entity_id', 'replacement-first',
  'a newly received event with a lower writer sequence is still delivered');

select * from finish();
rollback;
