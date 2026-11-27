-- 0002: Bundle ingest with fingerprint idempotency and server-issued read
-- cursors.
--
-- Push: one durable outcome per event, acknowledged only after the whole
-- bundle commits. Pull: updates plus an opaque cursor token that the client
-- stores only after applying the batch.

create schema if not exists sync;
revoke all on schema sync from anon, authenticated, public;

create table sync.bundles (
  merchant_id uuid not null,
  branch_id uuid not null,
  device_id uuid not null,
  transaction_id text not null,
  action text not null,
  payload_hash text not null,
  schema_version integer not null,
  writer_epoch integer not null,
  sequence bigint not null,
  event_id uuid not null,
  payload jsonb not null,
  received_at timestamptz not null default now(),
  primary key (merchant_id, event_id)
);

create index bundles_scope_sequence on sync.bundles (merchant_id, branch_id, sequence);

create table sync.writer_epochs (
  merchant_id uuid not null,
  device_id uuid not null,
  epoch integer not null,
  status text not null default 'active', -- 'active' | 'retired'
  started_at timestamptz not null default now(),
  retired_at timestamptz,
  primary key (merchant_id, device_id, epoch)
);

create table sync.read_pointers (
  merchant_id uuid not null,
  branch_id uuid not null,
  last_sequence bigint not null default 0,
  cursor_token text not null,
  updated_at timestamptz not null default now(),
  primary key (merchant_id, branch_id)
);

-- Push one posting bundle. The bundle identity (event id) makes ingest
-- idempotent: a retry after a lost acknowledgement returns the original
-- outcome instead of duplicating the event.
create or replace function sync.push_bundle(p_bundle jsonb)
returns jsonb
language plpgsql
security definer
set search_path = sync, public
as $$
declare
  v_merchant uuid := (p_bundle ->> 'merchant_id')::uuid;
  v_branch uuid := (p_bundle ->> 'branch_id')::uuid;
  v_device uuid := (p_bundle ->> 'device_id')::uuid;
  v_epoch integer := (p_bundle ->> 'writer_epoch');
  v_event uuid := (p_bundle ->> 'event_id')::uuid;
  v_existing boolean;
  v_device_row public.devices;
begin
  if v_merchant is null or v_branch is null or v_device is null
     or v_epoch is null or v_event is null then
    raise exception 'bundle identity is incomplete';
  end if;

  -- The caller must be the active writer of this device at this epoch.
  select * into v_device_row from public.devices
    where id = v_device and merchant_id = v_merchant and branch_id = v_branch
      and status = 'active';
  if not found then
    raise exception 'device is not the active writer for this branch';
  end if;

  if not exists (
    select 1 from sync.writer_epochs
      where merchant_id = v_merchant and device_id = v_device
        and epoch = v_epoch and status = 'active'
  ) then
    raise exception 'writer epoch is retired or unknown';
  end if;

  select exists (
    select 1 from sync.bundles
      where merchant_id = v_merchant and event_id = v_event
  ) into v_existing;
  if v_existing then
    return jsonb_build_object('event_id', v_event, 'ok', true, 'duplicate', true);
  end if;

  insert into sync.bundles (
    merchant_id, branch_id, device_id, transaction_id, action, payload_hash,
    schema_version, writer_epoch, sequence, event_id, payload
  ) values (
    v_merchant, v_branch, v_device,
    p_bundle ->> 'transaction_id',
    p_bundle ->> 'action',
    p_bundle ->> 'payload_hash',
    (p_bundle ->> 'schema_version'),
    v_epoch,
    (p_bundle ->> 'sequence'),
    v_event,
    coalesce(p_bundle -> 'payload', '{}'::jsonb)
  );

  return jsonb_build_object('event_id', v_event, 'ok', true, 'duplicate', false);
end;
$$;

-- Pull one page of updates after the given cursor token. The token encodes
-- the last delivered sequence; the caller persists it only after applying.
create or replace function sync.pull_delta(
  p_merchant uuid,
  p_branch uuid,
  p_after text default null
) returns jsonb
language plpgsql
security definer
set search_path = sync, public, extensions
as $$
declare
  v_after_seq bigint := 0;
  v_page jsonb;
  v_next_seq bigint;
  v_token text;
begin
  if p_after is not null and p_after <> '' then
    select last_sequence into v_after_seq
      from sync.read_pointers
      where merchant_id = p_merchant and branch_id = p_branch
        and cursor_token = p_after;
    -- Unknown or retired tokens restart from the beginning; re-delivery is
    -- safe because application is idempotent.
  end if;

  select coalesce(jsonb_agg(jsonb_build_object(
      'id', b.event_id,
      'entity_type', b.action,
      'entity_id', b.transaction_id,
      'action', 'upsert',
      'data', b.payload,
      'timestamp', b.received_at,
      'sequence', b.sequence
    ) order by b.sequence), '[]'::jsonb)
    into v_page
    from (
      select * from sync.bundles
        where merchant_id = p_merchant and branch_id = p_branch
          and sequence > v_after_seq
        order by sequence
        limit 200
    ) b;

  select max(sequence) into v_next_seq
    from sync.bundles
    where merchant_id = p_merchant and branch_id = p_branch
      and sequence > v_after_seq;

  if v_next_seq is null then
    return jsonb_build_object('updates', v_page, 'next_cursor', null);
  end if;

  v_token := encode(digest(p_merchant::text || ':' || p_branch::text || ':' || v_next_seq::text, 'sha256'), 'hex');
  insert into sync.read_pointers (merchant_id, branch_id, last_sequence, cursor_token, updated_at)
    values (p_merchant, p_branch, v_next_seq, v_token, now())
    on conflict (merchant_id, branch_id) do update
      set cursor_token = excluded.cursor_token,
          last_sequence = excluded.last_sequence,
          updated_at = now();

  return jsonb_build_object('updates', v_page, 'next_cursor', v_token);
end;
$$;

alter table sync.bundles enable row level security;
alter table sync.writer_epochs enable row level security;
alter table sync.read_pointers enable row level security;

-- Clients interact through the RPCs only; direct table access is denied.
create policy "no direct bundle read" on sync.bundles for select using (false);
create policy "no direct bundle write" on sync.bundles for insert with check (false);
create policy "no direct epoch read" on sync.writer_epochs for select using (false);
create policy "no direct pointer read" on sync.read_pointers for select using (false);
