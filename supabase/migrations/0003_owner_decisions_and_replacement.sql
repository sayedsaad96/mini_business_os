-- 0003: Owner decision inbox, per-branch read model, and writer replacement.
--
-- A decision is a one-way transition from 'pending'; two concurrent
-- resolutions cannot both win. Replacing a writer requires a closed shift and
-- a drained outbox, and retires the old epoch before the new device writes.

create schema if not exists owner;
revoke all on schema owner from anon, authenticated, public;

create table owner.decision_requests (
  id uuid primary key default gen_random_uuid(),
  merchant_id uuid not null,
  branch_id uuid not null,
  requested_by text not null,
  action_type text not null,
  target_entity_id text,
  target_description text,
  requested_value bigint not null default 0,
  policy_limit bigint not null default 0,
  status text not null default 'pending'
    check (status in ('pending', 'approved', 'approvedLocally', 'rejected', 'emergencyOverride')),
  reviewer_id text,
  reason text,
  resolved_at timestamptz,
  created_at timestamptz not null default now()
);

create index decision_requests_scope on owner.decision_requests (merchant_id, branch_id, status);

create table owner.branch_reads (
  merchant_id uuid not null,
  branch_id uuid not null,
  last_ack_at timestamptz not null default now(),
  last_sequence bigint not null default 0,
  primary key (merchant_id, branch_id)
);

-- Records the acknowledged read moment for a branch; the owner read model
-- surfaces this as the freshness moment per branch.
create or replace function owner.acknowledge_branch_read(
  p_merchant uuid,
  p_branch uuid,
  p_sequence bigint
) returns timestamptz
language plpgsql
security definer
set search_path = owner
as $$
declare
  v_ack timestamptz;
begin
  insert into owner.branch_reads (merchant_id, branch_id, last_ack_at, last_sequence)
    values (p_merchant, p_branch, now(), p_sequence)
    on conflict (merchant_id, branch_id) do update
      set last_ack_at = now(),
          last_sequence = greatest(owner.branch_reads.last_sequence, excluded.last_sequence)
      returning last_ack_at into v_ack;
  return v_ack;
end;
$$;

-- Reads open shift markers pushed by the branch; bundles carry shift state
-- in their payloads. Defined before replace_writer, which consumes it.
create or replace function sync.pull_shifts(p_merchant uuid, p_branch uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = sync
as $$
begin
  return coalesce((
    select jsonb_agg(x.status)
    from sync.bundles b,
         jsonb_array_elements(coalesce(b.payload -> 'shift_states', '[]'::jsonb)) x
    where b.merchant_id = p_merchant
      and b.branch_id = p_branch
      and b.action = 'shift.open'
      limit 1
  ), '[]'::jsonb);
end;
$$;

-- One-way decision transition. Returns the resolved row; a request that is
-- not pending (or belongs to another tenant) raises instead of re-resolving.
create or replace function owner.resolve_decision(
  p_request_id uuid,
  p_decision text,
  p_reviewer_id text,
  p_note text default null
) returns jsonb
language plpgsql
security definer
set search_path = owner
as $$
declare
  v_row owner.decision_requests;
  v_reviewer_merchant uuid;
begin
  if p_decision not in ('approved', 'rejected') then
    raise exception 'unsupported decision outcome';
  end if;
  if p_decision = 'rejected' and coalesce(trim(p_note), '') = '' then
    raise exception 'a rejection requires a reason';
  end if;

  select d.merchant_id into v_reviewer_merchant
    from public.devices d
    where d.id = (nullif(current_setting('request.jwt.claims', true)::jsonb ->> 'device_id', '')::uuid)
      and d.status = 'active';

  update owner.decision_requests
    set status = p_decision,
        reviewer_id = p_reviewer_id,
        reason = p_note,
        resolved_at = now()
    where id = p_request_id
      and status = 'pending'
      and merchant_id = v_reviewer_merchant
    returning * into v_row;

  if not found then
    -- Distinguish scope errors from double decisions for the client.
    select * into v_row from owner.decision_requests where id = p_request_id;
    if not found then
      raise exception 'decision request not found';
    end if;
    if v_row.merchant_id <> v_reviewer_merchant then
      raise exception 'decision request belongs to another merchant';
    end if;
    raise exception 'decision request was already resolved';
  end if;

  return jsonb_build_object(
    'id', v_row.id,
    'status', v_row.status,
    'reviewer_id', v_row.reviewer_id,
    'resolved_at', v_row.resolved_at
  );
end;
$$;

-- Planned writer replacement: the branch shift must be closed and the outbox
-- drained before the epoch is retired and a replacement device is registered.
create or replace function owner.replace_writer(
  p_merchant uuid,
  p_branch uuid,
  p_old_device uuid,
  p_new_fingerprint text,
  p_new_device_name text,
  p_new_platform text,
  p_emergency boolean default false
) returns jsonb
language plpgsql
security definer
set search_path = owner, sync, public
as $$
declare
  v_open_shifts integer;
  v_pending_bundles bigint;
  v_new_writer uuid;
  v_new_device public.devices;
begin
  select count(*) into v_open_shifts
    from jsonb_array_elements_text(
      coalesce(sync.pull_shifts(p_merchant, p_branch), '[]'::jsonb)
    ) s
    where s = 'open';
  if v_open_shifts > 0 and not p_emergency then
    raise exception 'close the branch shift before replacing the writer';
  end if;

  select count(*) into v_pending_bundles
    from sync.bundles b
    where b.merchant_id = p_merchant
      and b.branch_id = p_branch
      and b.device_id = p_old_device
      and b.sequence > coalesce((
        select last_sequence from sync.read_pointers
          where merchant_id = p_merchant and branch_id = p_branch
      ), 0);
  if v_pending_bundles > 0 and not p_emergency then
    raise exception 'drain the pending outbox before replacing the writer';
  end if;

  update sync.writer_epochs
    set status = 'retired', retired_at = now()
    where merchant_id = p_merchant and device_id = p_old_device
      and status = 'active';

  -- The replaced device stops writing; its entitlement is revoked.
  update public.devices
    set status = 'replaced'
    where id = p_old_device and merchant_id = p_merchant;

  insert into public.writer_identities (merchant_id, branch_id)
    values (p_merchant, p_branch)
    returning id into v_new_writer;

  insert into public.devices (merchant_id, branch_id, fingerprint, device_name, platform, writer_id)
    values (p_merchant, p_branch, p_new_fingerprint, p_new_device_name, p_new_platform, v_new_writer)
    returning * into v_new_device;

  insert into sync.writer_epochs (merchant_id, device_id, epoch, status)
    values (p_merchant, v_new_device.id, 1, 'active');

  return jsonb_build_object(
    'device_id', v_new_device.id,
    'writer_id', v_new_writer,
    'retired_device', p_old_device,
    'emergency', p_emergency
  );
end;
$$;

alter table owner.decision_requests enable row level security;
alter table owner.branch_reads enable row level security;

create policy "no direct decision read" on owner.decision_requests
  for select using (
    merchant_id = (nullif(current_setting('request.jwt.claims', true)::jsonb ->> 'merchant_id', '')::uuid)
  );

create policy "no direct branch read write" on owner.branch_reads
  for select using (
    merchant_id = (nullif(current_setting('request.jwt.claims', true)::jsonb ->> 'merchant_id', '')::uuid)
  );

-- Owner devices marked read-only cannot push operational bundles: the push
-- path requires an active writer identity, which read-only devices lack.

