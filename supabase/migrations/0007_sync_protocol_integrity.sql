-- 0007: A1 sync protocol integrity.
--
-- Ingest accepts only schema_version = 2 bundles whose canonical fingerprint
-- matches the submitted payload_hash and whose effects stay inside the
-- verified merchant/branch/device/epoch. Rejections are recorded instead of
-- raising so one bad bundle never hides the reason or blocks later events.
-- Device sequences are checked per writer epoch, and pull cursors are split
-- into independent 'control' and 'posting' scopes.

-- ---------------------------------------------------------------------------
-- Canonical JSON + bundle fingerprint (shared with the Dart client).
-- ---------------------------------------------------------------------------

create or replace function sync.try_uuid(p_text text) returns uuid
language plpgsql
immutable
set search_path = ''
as $$
begin
  return p_text::uuid;
exception when others then
  return null;
end;
$$;

create or replace function sync.canonical_json(p_value jsonb) returns text
language plpgsql
immutable
set search_path = ''
as $$
declare
  v_text text;
begin
  if p_value is null then
    return 'null';
  end if;
  case jsonb_typeof(p_value)
    when 'object' then
      select coalesce(
        '{' || string_agg(
          to_jsonb(entry.key)::text || ':' || sync.canonical_json(entry.value),
          ',' order by entry.key
        ) || '}',
        '{}'
      )
      into v_text
      from jsonb_each(p_value) as entry;
      return v_text;
    when 'array' then
      select coalesce(
        '[' || string_agg(
          sync.canonical_json(element.value),
          ',' order by element.ordinality
        ) || ']',
        '[]'
      )
      into v_text
      from jsonb_array_elements(p_value)
        with ordinality as element(value, ordinality);
      return v_text;
    else
      return p_value::text;
  end case;
end;
$$;

create or replace function sync.bundle_hash(p_bundle jsonb) returns text
language sql
immutable
set search_path = ''
as $$
  select pg_catalog.encode(
    extensions.digest(sync.canonical_json(p_bundle - 'payload_hash'), 'sha256'),
    'hex'
  );
$$;

-- True when any nested object declares a merchant/branch other than the
-- verified token scope. Effects are branch-owned rows, so a foreign id is a
-- protocol error rather than a legitimate cross-branch posting.
create or replace function sync.has_foreign_scope(
  p_value jsonb,
  p_merchant text,
  p_branch text
) returns boolean
language plpgsql
immutable
set search_path = ''
as $$
declare
  v_child jsonb;
  v_scope text;
begin
  if p_value is null then
    return false;
  end if;
  if jsonb_typeof(p_value) = 'object' then
    -- Drift serialises row payloads with camelCase keys while protocol
    -- envelopes use snake_case; check both keys independently so an extra
    -- foreign alias cannot hide behind a correct one.
    v_scope := p_value ->> 'merchant_id';
    if v_scope is not null and v_scope <> p_merchant then
      return true;
    end if;
    v_scope := p_value ->> 'merchantId';
    if v_scope is not null and v_scope <> p_merchant then
      return true;
    end if;
    v_scope := p_value ->> 'branch_id';
    if v_scope is not null and v_scope <> p_branch then
      return true;
    end if;
    v_scope := p_value ->> 'branchId';
    if v_scope is not null and v_scope <> p_branch then
      return true;
    end if;
    for v_child in select entry.value from jsonb_each(p_value) as entry loop
      if sync.has_foreign_scope(v_child, p_merchant, p_branch) then
        return true;
      end if;
    end loop;
  elsif jsonb_typeof(p_value) = 'array' then
    for v_child in select element.value from jsonb_array_elements(p_value) as element loop
      if sync.has_foreign_scope(v_child, p_merchant, p_branch) then
        return true;
      end if;
    end loop;
  end if;
  return false;
end;
$$;

-- ---------------------------------------------------------------------------
-- Rejection evidence and writer sequence fences.
-- ---------------------------------------------------------------------------

create table sync.push_rejections (
  id bigint generated always as identity primary key,
  merchant_id uuid,
  branch_id uuid,
  device_id uuid,
  event_id uuid,
  device_sequence bigint,
  schema_version integer,
  reason text not null,
  detail text,
  payload jsonb not null,
  received_at timestamptz not null default now()
);

create index push_rejections_scope
  on sync.push_rejections (merchant_id, branch_id, received_at desc);

create table sync.device_sequences (
  merchant_id uuid not null,
  branch_id uuid not null,
  device_id uuid not null,
  writer_epoch integer not null,
  last_sequence bigint not null,
  primary key (merchant_id, device_id, writer_epoch)
);

-- Preserve the accepted history when this migration is applied over bundles
-- that were received before sequence fencing existed.
insert into sync.device_sequences (
  merchant_id, branch_id, device_id, writer_epoch, last_sequence
)
select merchant_id, branch_id, device_id, writer_epoch, max(sequence)
from sync.bundles
group by merchant_id, branch_id, device_id, writer_epoch
on conflict (merchant_id, device_id, writer_epoch) do nothing;

create or replace function sync.log_push_rejection(
  p_bundle jsonb,
  p_reason text,
  p_detail text default null
) returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_payload jsonb := coalesce(p_bundle, '{}'::jsonb);
begin
  insert into sync.push_rejections (
    merchant_id, branch_id, device_id, event_id, device_sequence,
    schema_version, reason, detail, payload
  ) values (
    sync.try_uuid(v_payload ->> 'merchant_id'),
    sync.try_uuid(v_payload ->> 'branch_id'),
    sync.try_uuid(v_payload ->> 'device_id'),
    sync.try_uuid(v_payload ->> 'event_id'),
    case when (v_payload ->> 'device_sequence') ~ '^[0-9]+$'
      then (v_payload ->> 'device_sequence')::bigint end,
    case when (v_payload ->> 'schema_version') ~ '^[0-9]+$'
      then (v_payload ->> 'schema_version')::integer end,
    p_reason,
    p_detail,
    v_payload
  );
  return jsonb_build_object(
    'event_id', v_payload ->> 'event_id',
    'ok', false,
    'error_code', p_reason,
    'error', coalesce(p_detail, p_reason),
    'retryable', p_reason in ('sequence_gap')
  );
end;
$$;

-- ---------------------------------------------------------------------------
-- Strict bundle ingest.
-- ---------------------------------------------------------------------------

create or replace function sync.push_bundle(p_bundle jsonb)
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
  v_existing sync.bundles%rowtype;
  v_last_sequence bigint;
  v_expected bigint;
begin
  if v_merchant is null or v_branch is null or v_device is null or v_event is null
     or coalesce(v_epoch, 0) <= 0 or coalesce(v_sequence, 0) <= 0
     or nullif(v_transaction, '') is null or nullif(v_action, '') is null
     or nullif(v_hash, '') is null or v_version is null then
    return sync.log_push_rejection(
      p_bundle, 'identity_incomplete', 'bundle identity is incomplete'
    );
  end if;

  if v_version <> 2 then
    return sync.log_push_rejection(
      p_bundle,
      'unsupported_schema_version',
      format('schema_version %s is not supported', v_version)
    );
  end if;

  -- Serialize every write for this writer epoch before checking sequence.
  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended(
      concat_ws(':', v_merchant, v_branch, v_device, v_epoch), 0
    )
  );

  perform 1 from public.devices
    where id = v_device and merchant_id = v_merchant and branch_id = v_branch
      and status = 'active'
    for share;
  if not found then
    return sync.log_push_rejection(
      p_bundle,
      'writer_scope_invalid',
      'device is not the active writer for this branch'
    );
  end if;

  perform 1 from sync.writer_epochs
    where merchant_id = v_merchant and device_id = v_device
      and epoch = v_epoch and status = 'active'
    for share;
  if not found then
    return sync.log_push_rejection(
      p_bundle,
      'writer_scope_invalid',
      'writer epoch is retired or unknown'
    );
  end if;

  if v_hash <> sync.bundle_hash(p_bundle) then
    return sync.log_push_rejection(
      p_bundle,
      'payload_hash_mismatch',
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
      p_bundle,
      'scope_mismatch',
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

  select * into v_existing from sync.bundles
    where merchant_id = v_merchant and event_id = v_event;
  if found then
    if v_existing.payload_hash = v_hash then
      return jsonb_build_object(
        'event_id', v_event, 'ok', true, 'duplicate', true,
        'payload_hash', v_hash
      );
    end if;
    return sync.log_push_rejection(
      p_bundle,
      'event_identity_conflict',
      'event id was already accepted with different content'
    );
  end if;

  select last_sequence into v_last_sequence
    from sync.device_sequences
    where merchant_id = v_merchant and device_id = v_device
      and writer_epoch = v_epoch;
  v_expected := coalesce(v_last_sequence, 0) + 1;
  if v_sequence > v_expected then
    return sync.log_push_rejection(
      p_bundle,
      'sequence_gap',
      format('expected device_sequence %s but received %s', v_expected, v_sequence)
    );
  end if;
  if v_sequence < v_expected then
    return sync.log_push_rejection(
      p_bundle,
      'sequence_conflict',
      format('device_sequence %s was already used in this epoch', v_sequence)
    );
  end if;

  insert into sync.bundles (
    merchant_id, branch_id, device_id, transaction_id, action, payload_hash,
    schema_version, writer_epoch, sequence, event_id, payload
  ) values (
    v_merchant, v_branch, v_device, v_transaction, v_action, v_hash,
    v_version, v_epoch, v_sequence, v_event, p_bundle
  );

  insert into sync.device_sequences (
    merchant_id, branch_id, device_id, writer_epoch, last_sequence
  ) values (
    v_merchant, v_branch, v_device, v_epoch, v_sequence
  )
  on conflict (merchant_id, device_id, writer_epoch) do update
    set last_sequence = excluded.last_sequence;

  return jsonb_build_object(
    'event_id', v_event, 'ok', true, 'duplicate', false,
    'payload_hash', v_hash
  );
exception
  when unique_violation then
    return sync.log_push_rejection(
      p_bundle,
      'event_identity_conflict',
      'event id was accepted concurrently'
    );
  when others then
    return sync.log_push_rejection(p_bundle, 'invalid_bundle', sqlerrm);
end;
$$;

-- ---------------------------------------------------------------------------
-- Control events (owner decisions and future access changes) are delivered
-- through their own pull scope so posting history cannot starve them.
-- ---------------------------------------------------------------------------

create table sync.control_events (
  event_id uuid primary key default gen_random_uuid(),
  merchant_id uuid not null,
  branch_id uuid not null,
  entity_type text not null,
  entity_id text not null,
  action text not null,
  payload jsonb not null,
  created_at timestamptz not null default now(),
  delivery_position bigint
);

create sequence sync.control_delivery_position
  owned by sync.control_events.delivery_position;

create function sync.assign_control_delivery_position() returns trigger
language plpgsql
set search_path = ''
as $$
begin
  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended(
      new.merchant_id::text || ':' || new.branch_id::text || ':control', 0
    )
  );
  new.delivery_position := pg_catalog.nextval('sync.control_delivery_position');
  return new;
end;
$$;

create trigger assign_control_delivery_position before insert on sync.control_events
  for each row execute function sync.assign_control_delivery_position();

alter table sync.control_events alter column delivery_position set not null;
create unique index control_events_scope_pull_order
  on sync.control_events (merchant_id, branch_id, delivery_position);

create or replace function sync.enqueue_control_event(
  p_merchant uuid,
  p_branch uuid,
  p_entity_type text,
  p_entity_id text,
  p_action text,
  p_payload jsonb
) returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_event uuid;
begin
  if not exists (
    select 1 from public.branches
      where id = p_branch and merchant_id = p_merchant
  ) then
    raise exception 'control event scope is invalid';
  end if;
  if nullif(p_entity_type, '') is null or nullif(p_entity_id, '') is null
     or nullif(p_action, '') is null or jsonb_typeof(p_payload) is distinct from 'object' then
    raise exception 'control event identity is incomplete';
  end if;

  insert into sync.control_events (
    merchant_id, branch_id, entity_type, entity_id, action, payload
  ) values (
    p_merchant, p_branch, p_entity_type, p_entity_id, p_action, p_payload
  ) returning event_id into v_event;
  return v_event;
end;
$$;

create function sync.record_decision_control_event() returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.status is distinct from old.status
     and new.status in ('approved', 'approvedLocally', 'emergencyOverride', 'rejected') then
    perform sync.enqueue_control_event(
      new.merchant_id,
      new.branch_id,
      'approval_request',
      new.id::text,
      'approval',
      jsonb_build_object(
        'status', new.status,
        'decision_notes', new.reason,
        'reviewer_id', new.reviewer_id,
        'resolved_at', new.resolved_at,
        'request_id', new.id
      )
    );
  end if;
  return new;
end;
$$;

create trigger record_decision_control_event
  after update of status on owner.decision_requests
  for each row execute function sync.record_decision_control_event();

-- Decisions resolved before this migration would otherwise never reach a
-- branch that has not seen them. Re-delivery is safe: the client only updates
-- local requests that are still pending, and every event keeps its own cursor.
insert into sync.control_events (
  merchant_id, branch_id, entity_type, entity_id, action, payload, created_at
)
select
  d.merchant_id,
  d.branch_id,
  'approval_request',
  d.id::text,
  'approval',
  jsonb_build_object(
    'status', d.status,
    'decision_notes', d.reason,
    'reviewer_id', d.reviewer_id,
    'resolved_at', d.resolved_at,
    'request_id', d.id
  ),
  coalesce(d.resolved_at, d.created_at)
from owner.decision_requests d
where d.status <> 'pending';

-- ---------------------------------------------------------------------------
-- Scope-aware pull cursors.
-- ---------------------------------------------------------------------------

alter table sync.pull_cursors
  add column scope text not null default 'posting'
  check (scope in ('control', 'posting'));
alter table sync.pull_cursors drop constraint if exists pull_cursors_pkey;
alter table sync.pull_cursors
  add primary key (merchant_id, branch_id, scope, cursor_token);

drop function if exists sync.pull_delta(uuid, uuid, text);

create or replace function sync.pull_delta(
  p_merchant uuid,
  p_branch uuid,
  p_after text default null,
  p_scope text default 'posting'
) returns jsonb
language plpgsql
security definer
set search_path = sync, public, extensions
as $$
declare
  v_scope text := coalesce(nullif(p_scope, ''), 'posting');
  v_after_position bigint;
  v_page jsonb;
  v_last_position bigint;
  v_last_seq bigint;
  v_token text;
begin
  if v_scope not in ('control', 'posting') then
    raise exception 'unsupported sync scope';
  end if;

  select delivery_position into v_after_position
    from sync.pull_cursors
    where merchant_id = p_merchant and branch_id = p_branch
      and scope = v_scope and cursor_token = p_after;

  if v_scope = 'control' then
    select coalesce(jsonb_agg(jsonb_build_object(
        'id', e.event_id,
        'entity_type', e.entity_type,
        'entity_id', e.entity_id,
        'action', e.action,
        'data', e.payload,
        'timestamp', e.created_at
      ) order by e.delivery_position), '[]'::jsonb), max(e.delivery_position)
      into v_page, v_last_position
      from (
        select * from sync.control_events
          where merchant_id = p_merchant and branch_id = p_branch
            and delivery_position > coalesce(v_after_position, 0)
          order by delivery_position
          limit 200
      ) e;
  else
    select coalesce(jsonb_agg(jsonb_build_object(
        'id', b.event_id,
        'entity_type', b.action,
        'entity_id', b.transaction_id,
        'action', 'upsert',
        'data', b.payload,
        'timestamp', b.received_at,
        'sequence', b.sequence
      ) order by b.delivery_position), '[]'::jsonb),
      max(b.delivery_position), max(b.sequence)
      into v_page, v_last_position, v_last_seq
      from (
        select event_id, action, transaction_id, payload, received_at,
               sequence, delivery_position
          from sync.bundles
          where merchant_id = p_merchant and branch_id = p_branch
            and delivery_position > coalesce(v_after_position, 0)
          order by delivery_position
          limit 200
      ) b;
  end if;

  if v_last_position is null then
    return jsonb_build_object(
      'scope', v_scope,
      'updates', v_page,
      'next_cursor', case when v_after_position is not null then p_after end
    );
  end if;

  v_token := encode(
    digest(
      concat_ws(':', v_scope, p_merchant, p_branch, v_last_position),
      'sha256'
    ),
    'hex'
  );

  insert into sync.pull_cursors (
    merchant_id, branch_id, scope, cursor_token, delivery_position
  ) values (
    p_merchant, p_branch, v_scope, v_token, v_last_position
  )
  on conflict do nothing;

  if v_scope = 'posting' then
    insert into sync.read_pointers (
      merchant_id, branch_id, last_sequence, cursor_token, updated_at
    ) values (
      p_merchant, p_branch, v_last_seq, v_token, now()
    )
    on conflict (merchant_id, branch_id) do update
      set cursor_token = excluded.cursor_token,
          last_sequence = excluded.last_sequence,
          updated_at = now()
      where sync.read_pointers.last_sequence <= excluded.last_sequence;
  end if;

  return jsonb_build_object(
    'scope', v_scope, 'updates', v_page, 'next_cursor', v_token
  );
end;
$$;

alter table sync.push_rejections enable row level security;
alter table sync.device_sequences enable row level security;
alter table sync.control_events enable row level security;
revoke all on sync.push_rejections from public, anon, authenticated;
revoke all on sync.device_sequences from public, anon, authenticated;
revoke all on sync.control_events from public, anon, authenticated;
revoke all on sequence sync.control_delivery_position from public, anon, authenticated;

revoke execute on function sync.log_push_rejection(jsonb, text, text)
  from public, anon, authenticated;
revoke execute on function sync.enqueue_control_event(uuid, uuid, text, text, text, jsonb)
  from public, anon, authenticated;
revoke execute on function sync.push_bundle(jsonb)
  from public, anon, authenticated;
revoke execute on function sync.pull_delta(uuid, uuid, text, text)
  from public, anon, authenticated;
grant execute on function sync.log_push_rejection(jsonb, text, text) to service_role;
grant execute on function sync.enqueue_control_event(uuid, uuid, text, text, text, jsonb)
  to service_role;
grant execute on function sync.push_bundle(jsonb) to service_role;
grant execute on function sync.pull_delta(uuid, uuid, text, text) to service_role;
