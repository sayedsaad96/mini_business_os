-- Keep every issued cursor so retrying after a lost response replays the page.
create table sync.pull_cursors (
  merchant_id uuid not null,
  branch_id uuid not null,
  cursor_token text not null,
  delivery_position bigint not null,
  primary key (merchant_id, branch_id, cursor_token)
);

alter table sync.pull_cursors enable row level security;
revoke all on sync.pull_cursors from public, anon, authenticated;

-- Device sequences can restart after replacement or arrive out of order.
alter table sync.bundles add column delivery_position bigint;

with positions as (
  select merchant_id, event_id,
    row_number() over (order by received_at, merchant_id, event_id) as position
  from sync.bundles
)
update sync.bundles b set delivery_position = p.position
  from positions p where b.merchant_id = p.merchant_id and b.event_id = p.event_id;

create sequence sync.bundle_delivery_position owned by sync.bundles.delivery_position;
select setval('sync.bundle_delivery_position', coalesce(max(delivery_position), 0) + 1, false)
  from sync.bundles;

create function sync.assign_bundle_delivery_position() returns trigger
language plpgsql
set search_path = ''
as $$
begin
  -- Hold this scope lock until commit so later positions cannot become
  -- visible while an earlier position in the same branch is uncommitted.
  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended(new.merchant_id::text || ':' || new.branch_id::text, 0)
  );
  new.delivery_position := pg_catalog.nextval('sync.bundle_delivery_position');
  return new;
end;
$$;

create trigger assign_delivery_position before insert on sync.bundles
  for each row execute function sync.assign_bundle_delivery_position();

alter table sync.bundles alter column delivery_position set not null;
create unique index bundles_scope_pull_order
  on sync.bundles (merchant_id, branch_id, delivery_position);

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
  v_after_position bigint;
  v_page jsonb;
  v_last_position bigint;
  v_last_seq bigint;
  v_token text;
begin
  select delivery_position into v_after_position
    from sync.pull_cursors
    where merchant_id = p_merchant and branch_id = p_branch
      and cursor_token = p_after;

  -- Replay from the beginning for old tokens, which may have skipped a page.
  select coalesce(jsonb_agg(jsonb_build_object(
      'id', b.event_id,
      'entity_type', b.action,
      'entity_id', b.transaction_id,
      'action', 'upsert',
      'data', b.payload,
      'timestamp', b.received_at,
      'sequence', b.sequence
    ) order by b.delivery_position), '[]'::jsonb), max(b.delivery_position), max(b.sequence)
    into v_page, v_last_position, v_last_seq
    from (
      select event_id, action, transaction_id, payload, received_at, sequence, delivery_position
        from sync.bundles
        where merchant_id = p_merchant and branch_id = p_branch
          and delivery_position > coalesce(v_after_position, 0)
        order by delivery_position
        limit 200
    ) b;

  if v_last_position is null then
    return jsonb_build_object('updates', v_page,
      'next_cursor', case when v_after_position is not null then p_after end);
  end if;

  v_token := encode(digest(concat_ws(':', p_merchant, p_branch, v_last_position), 'sha256'), 'hex');

  insert into sync.pull_cursors (merchant_id, branch_id, cursor_token, delivery_position)
    values (p_merchant, p_branch, v_token, v_last_position)
    on conflict do nothing;

  insert into sync.read_pointers (merchant_id, branch_id, last_sequence, cursor_token, updated_at)
    values (p_merchant, p_branch, v_last_seq, v_token, now())
    on conflict (merchant_id, branch_id) do update
      set cursor_token = excluded.cursor_token,
          last_sequence = excluded.last_sequence,
          updated_at = now()
      where sync.read_pointers.last_sequence <= excluded.last_sequence;

  return jsonb_build_object('updates', v_page, 'next_cursor', v_token);
end;
$$;
