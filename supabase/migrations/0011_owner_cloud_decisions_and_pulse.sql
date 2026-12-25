-- 0011: Owner cloud identity memberships, cloud Decision Inbox v2, and
-- multi-branch Owner Pulse read model (Milestones B2 & B3).
--
-- Forward-only migration. Does not modify 0001-0010.
--
-- * Extends owner.decision_requests with transaction/revision/hash/policy
--   bindings, expiry, reviewer device identity, emergency override flag, and
--   one-time consumption tracking.
-- * Adds owner.owner_branch_memberships so owner devices are explicitly scoped
--   to authorized branches (zero rows on an owner device defaults to its
--   merchant branches only if no explicit memberships exist; explicit rows
--   strictly restrict access).
-- * Exposes service_role-only RPCs:
--     - owner.create_decision_request
--     - owner.resolve_decision_v2
--     - owner.consume_decision
--     - owner.list_decisions
--     - owner.get_pulse_summary
--   Enforces Writer vs Owner device separation, one-way CAS transitions (first
--   valid decision wins), mandatory rejection/override reasons, expiry, and
--   payload-hash + policy-version binding at consumption. Approval alone never
--   posts a business transaction.

-- ---------------------------------------------------------------------------
-- 1. Schema extensions
-- ---------------------------------------------------------------------------

alter table owner.decision_requests
  add column if not exists transaction_id text,
  add column if not exists revision_number integer not null default 1,
  add column if not exists payload_hash text,
  add column if not exists policy_version text,
  add column if not exists expires_at timestamptz,
  add column if not exists reviewer_device_id uuid,
  add column if not exists emergency_override boolean not null default false,
  add column if not exists consumed_at timestamptz,
  add column if not exists consumed_transaction_id text,
  add column if not exists updated_at timestamptz not null default now();

do $$
begin
  if exists (
    select 1
    from pg_catalog.pg_constraint c
    join pg_catalog.pg_class t on t.oid = c.conrelid
    join pg_catalog.pg_namespace n on n.oid = t.relnamespace
    where n.nspname = 'owner'
      and t.relname = 'decision_requests'
      and c.contype = 'c'
      and pg_catalog.pg_get_constraintdef(c.oid) like '%status%'
  ) then
    execute (
      select 'alter table owner.decision_requests drop constraint '
        || pg_catalog.quote_ident(c.conname)
      from pg_catalog.pg_constraint c
      join pg_catalog.pg_class t on t.oid = c.conrelid
      join pg_catalog.pg_namespace n on n.oid = t.relnamespace
      where n.nspname = 'owner'
        and t.relname = 'decision_requests'
        and c.contype = 'c'
        and pg_catalog.pg_get_constraintdef(c.oid) like '%status%'
      limit 1
    );
  end if;
end;
$$;

alter table owner.decision_requests
  add constraint decision_requests_status_check check (
    status in (
      'pending',
      'approved',
      'approvedLocally',
      'rejected',
      'expired',
      'cancelled',
      'consumed',
      'emergencyOverride'
    )
  );

create unique index if not exists decision_requests_pending_tx_hash_key
  on owner.decision_requests (merchant_id, branch_id, transaction_id, payload_hash)
  where status = 'pending' and transaction_id is not null;

create index if not exists decision_requests_merchant_status_created
  on owner.decision_requests (merchant_id, status, created_at desc);

create table if not exists owner.owner_branch_memberships (
  merchant_id uuid not null references public.merchants on delete cascade,
  owner_device_id uuid not null references public.devices on delete cascade,
  branch_id uuid not null references public.branches on delete cascade,
  created_at timestamptz not null default now(),
  primary key (owner_device_id, branch_id)
);

create index if not exists owner_branch_memberships_merchant_branch
  on owner.owner_branch_memberships (merchant_id, branch_id);

alter table owner.owner_branch_memberships enable row level security;
revoke all on owner.owner_branch_memberships from public, anon, authenticated;
grant select, insert, delete on owner.owner_branch_memberships to service_role;

-- ---------------------------------------------------------------------------
-- 2. Internal helper: branch access check for an active owner device
-- ---------------------------------------------------------------------------

create or replace function owner.assert_owner_branch_access(
  p_merchant uuid,
  p_owner_device uuid,
  p_branch uuid default null
) returns boolean
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_has_explicit boolean;
begin
  if not exists (
    select 1
    from public.devices d
    where d.id = p_owner_device
      and d.merchant_id = p_merchant
      and d.role = 'owner'
      and d.status = 'active'
  ) then
    raise exception 'active owner device is required for this merchant';
  end if;

  if p_branch is null then
    return true;
  end if;

  select exists (
    select 1
    from owner.owner_branch_memberships m
    where m.merchant_id = p_merchant
      and m.owner_device_id = p_owner_device
  ) into v_has_explicit;

  if not v_has_explicit then
    return exists (
      select 1
      from public.branches b
      where b.id = p_branch
        and b.merchant_id = p_merchant
    );
  end if;

  return exists (
    select 1
    from owner.owner_branch_memberships m
    where m.merchant_id = p_merchant
      and m.owner_device_id = p_owner_device
      and m.branch_id = p_branch
  );
end;
$$;

-- ---------------------------------------------------------------------------
-- 3. Writer: idempotently create a cloud decision request
-- ---------------------------------------------------------------------------

create or replace function owner.create_decision_request(
  p_merchant uuid,
  p_branch uuid,
  p_device uuid,
  p_requested_by text,
  p_action_type text,
  p_target_entity_id text,
  p_target_description text,
  p_requested_value bigint,
  p_policy_limit bigint,
  p_transaction_id text,
  p_revision_number integer default 1,
  p_payload_hash text default null,
  p_policy_version text default null,
  p_expires_at timestamptz default null
) returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_tx text := nullif(pg_catalog.btrim(coalesce(p_transaction_id, '')), '');
  v_hash text := nullif(pg_catalog.btrim(coalesce(p_payload_hash, '')), '');
  v_row owner.decision_requests;
begin
  if not exists (
    select 1
    from public.devices d
    where d.id = p_device
      and d.merchant_id = p_merchant
      and d.branch_id = p_branch
      and d.role = 'writer'
      and d.status = 'active'
  ) then
    raise exception 'active writer device is required for this branch';
  end if;

  if nullif(pg_catalog.btrim(coalesce(p_requested_by, '')), '') is null
     or nullif(pg_catalog.btrim(coalesce(p_action_type, '')), '') is null then
    raise exception 'decision requester and action_type are required';
  end if;

  if v_tx is not null and v_hash is not null then
    select * into v_row
    from owner.decision_requests
    where merchant_id = p_merchant
      and branch_id = p_branch
      and transaction_id = v_tx
      and payload_hash = v_hash
      and status = 'pending'
    limit 1;
    if found then
      return pg_catalog.jsonb_build_object(
        'id', v_row.id,
        'merchant_id', v_row.merchant_id,
        'branch_id', v_row.branch_id,
        'status', v_row.status,
        'transaction_id', v_row.transaction_id,
        'revision_number', v_row.revision_number,
        'payload_hash', v_row.payload_hash,
        'policy_version', v_row.policy_version,
        'expires_at', v_row.expires_at,
        'duplicate', true,
        'created_at', v_row.created_at
      );
    end if;
  end if;

  insert into owner.decision_requests (
    merchant_id,
    branch_id,
    requested_by,
    action_type,
    target_entity_id,
    target_description,
    requested_value,
    policy_limit,
    status,
    transaction_id,
    revision_number,
    payload_hash,
    policy_version,
    expires_at,
    updated_at
  ) values (
    p_merchant,
    p_branch,
    pg_catalog.btrim(p_requested_by),
    pg_catalog.btrim(p_action_type),
    p_target_entity_id,
    p_target_description,
    coalesce(p_requested_value, 0),
    coalesce(p_policy_limit, 0),
    'pending',
    v_tx,
    greatest(coalesce(p_revision_number, 1), 1),
    v_hash,
    nullif(pg_catalog.btrim(coalesce(p_policy_version, '')), ''),
    p_expires_at,
    pg_catalog.now()
  )
  on conflict (merchant_id, branch_id, transaction_id, payload_hash)
    where status = 'pending' and transaction_id is not null
  do nothing
  returning * into v_row;

  if not found then
    select * into v_row
    from owner.decision_requests
    where merchant_id = p_merchant
      and branch_id = p_branch
      and transaction_id = v_tx
      and payload_hash = v_hash
      and status = 'pending'
    limit 1;
  end if;

  return pg_catalog.jsonb_build_object(
    'id', v_row.id,
    'merchant_id', v_row.merchant_id,
    'branch_id', v_row.branch_id,
    'status', v_row.status,
    'transaction_id', v_row.transaction_id,
    'revision_number', v_row.revision_number,
    'payload_hash', v_row.payload_hash,
    'policy_version', v_row.policy_version,
    'expires_at', v_row.expires_at,
    'duplicate', false,
    'created_at', v_row.created_at
  );
end;
$$;

-- ---------------------------------------------------------------------------
-- 4. Owner: one-way CAS decision resolution (first valid decision wins)
-- ---------------------------------------------------------------------------

create or replace function owner.resolve_decision_v2(
  p_merchant uuid,
  p_request_id uuid,
  p_decision text,
  p_reviewer_id text,
  p_reviewer_device_id uuid,
  p_note text default null,
  p_emergency_override boolean default false
) returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_note text := nullif(pg_catalog.btrim(coalesce(p_note, '')), '');
  v_reviewer text := nullif(pg_catalog.btrim(coalesce(p_reviewer_id, '')), '');
  v_row owner.decision_requests;
begin
  if p_decision not in ('approved', 'rejected', 'cancelled') then
    raise exception 'unsupported decision outcome';
  end if;
  if v_reviewer is null then
    raise exception 'reviewer_id is required';
  end if;
  if p_decision = 'rejected' and v_note is null then
    raise exception 'a rejection requires a reason';
  end if;
  if p_emergency_override and v_note is null then
    raise exception 'an emergency override requires a reason';
  end if;

  perform owner.assert_owner_branch_access(p_merchant, p_reviewer_device_id, null);

  select * into v_row
  from owner.decision_requests
  where id = p_request_id
  for update;

  if not found then
    raise exception 'decision request not found';
  end if;
  if v_row.merchant_id <> p_merchant then
    raise exception 'decision request belongs to another merchant';
  end if;
  if not owner.assert_owner_branch_access(p_merchant, p_reviewer_device_id, v_row.branch_id) then
    raise exception 'owner device is not assigned to this branch';
  end if;

  if v_row.status = 'pending'
     and v_row.expires_at is not null
     and v_row.expires_at <= pg_catalog.now() then
    update owner.decision_requests
    set status = 'expired',
        resolved_at = pg_catalog.now(),
        updated_at = pg_catalog.now()
    where id = p_request_id
      and merchant_id = p_merchant
      and status = 'pending';

    perform sync.enqueue_control_event(
      p_merchant,
      v_row.branch_id,
      'approval_request',
      v_row.id::text,
      'decision',
      pg_catalog.jsonb_build_object(
        'request_id', v_row.id,
        'status', 'expired',
        'resolved_at', pg_catalog.now(),
        'transaction_id', v_row.transaction_id,
        'payload_hash', v_row.payload_hash,
        'policy_version', v_row.policy_version,
        'expires_at', v_row.expires_at
      )
    );
    raise exception 'decision request has expired';
  end if;

  update owner.decision_requests
  set status = p_decision,
      reviewer_id = v_reviewer,
      reviewer_device_id = p_reviewer_device_id,
      reason = v_note,
      emergency_override = coalesce(p_emergency_override, false),
      resolved_at = pg_catalog.now(),
      updated_at = pg_catalog.now()
  where id = p_request_id
    and merchant_id = p_merchant
    and status = 'pending'
  returning * into v_row;

  if not found then
    raise exception 'decision request was already resolved';
  end if;

  perform sync.enqueue_control_event(
    p_merchant,
    v_row.branch_id,
    'approval_request',
    v_row.id::text,
    'decision',
    pg_catalog.jsonb_build_object(
      'request_id', v_row.id,
      'status', v_row.status,
      'reviewer_id', v_row.reviewer_id,
      'reviewer_device_id', v_row.reviewer_device_id,
      'reason', v_row.reason,
      'emergency_override', v_row.emergency_override,
      'resolved_at', v_row.resolved_at,
      'transaction_id', v_row.transaction_id,
      'payload_hash', v_row.payload_hash,
      'policy_version', v_row.policy_version,
      'expires_at', v_row.expires_at
    )
  );

  return pg_catalog.jsonb_build_object(
    'id', v_row.id,
    'merchant_id', v_row.merchant_id,
    'branch_id', v_row.branch_id,
    'status', v_row.status,
    'reviewer_id', v_row.reviewer_id,
    'reviewer_device_id', v_row.reviewer_device_id,
    'reason', v_row.reason,
    'emergency_override', v_row.emergency_override,
    'resolved_at', v_row.resolved_at,
    'transaction_id', v_row.transaction_id,
    'payload_hash', v_row.payload_hash,
    'policy_version', v_row.policy_version,
    'expires_at', v_row.expires_at
  );
end;
$$;

-- ---------------------------------------------------------------------------
-- 5. Writer: consume an approved decision exactly once (never posts a sale)
-- ---------------------------------------------------------------------------

create or replace function owner.consume_decision(
  p_merchant uuid,
  p_branch uuid,
  p_device uuid,
  p_request_id uuid,
  p_transaction_id text,
  p_payload_hash text,
  p_policy_version text
) returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_row owner.decision_requests;
begin
  if not exists (
    select 1
    from public.devices d
    where d.id = p_device
      and d.merchant_id = p_merchant
      and d.branch_id = p_branch
      and d.role = 'writer'
      and d.status = 'active'
  ) then
    raise exception 'active writer device is required for this branch';
  end if;

  select * into v_row
  from owner.decision_requests
  where id = p_request_id
  for update;

  if not found then
    raise exception 'decision request not found';
  end if;
  if v_row.merchant_id <> p_merchant or v_row.branch_id <> p_branch then
    raise exception 'decision request belongs to another scope';
  end if;
  if v_row.expires_at is not null and v_row.expires_at <= pg_catalog.now() then
    if v_row.status in ('pending', 'approved') then
      update owner.decision_requests
      set status = 'expired', updated_at = pg_catalog.now()
      where id = p_request_id and merchant_id = p_merchant;
    end if;
    raise exception 'decision request has expired';
  end if;
  if v_row.status <> 'approved' then
    raise exception 'decision request is not approved for consumption';
  end if;
  if coalesce(v_row.transaction_id, p_transaction_id) is distinct from p_transaction_id
     or coalesce(v_row.payload_hash, p_payload_hash) is distinct from p_payload_hash
     or coalesce(v_row.policy_version, p_policy_version) is distinct from p_policy_version then
    raise exception 'decision request binding does not match current transaction or policy';
  end if;

  update owner.decision_requests
  set status = 'consumed',
      consumed_at = pg_catalog.now(),
      consumed_transaction_id = p_transaction_id,
      updated_at = pg_catalog.now()
  where id = p_request_id
    and merchant_id = p_merchant
    and branch_id = p_branch
    and status = 'approved'
  returning * into v_row;

  if not found then
    raise exception 'decision request could not be consumed';
  end if;

  return pg_catalog.jsonb_build_object(
    'id', v_row.id,
    'status', v_row.status,
    'consumed_at', v_row.consumed_at,
    'consumed_transaction_id', v_row.consumed_transaction_id
  );
end;
$$;

-- ---------------------------------------------------------------------------
-- 6. Owner: list decisions with expiry sweep and branch scoping
-- ---------------------------------------------------------------------------

create or replace function owner.list_decisions(
  p_merchant uuid,
  p_owner_device uuid,
  p_branch uuid default null,
  p_status text default null,
  p_limit integer default 50
) returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_has_explicit boolean;
  v_limit integer := least(greatest(coalesce(p_limit, 50), 1), 200);
begin
  perform owner.assert_owner_branch_access(p_merchant, p_owner_device, null);
  if p_branch is not null
     and not owner.assert_owner_branch_access(p_merchant, p_owner_device, p_branch) then
    raise exception 'owner device is not assigned to this branch';
  end if;

  update owner.decision_requests
  set status = 'expired',
      resolved_at = coalesce(resolved_at, pg_catalog.now()),
      updated_at = pg_catalog.now()
  where merchant_id = p_merchant
    and status = 'pending'
    and expires_at is not null
    and expires_at <= pg_catalog.now();

  select exists (
    select 1
    from owner.owner_branch_memberships m
    where m.merchant_id = p_merchant
      and m.owner_device_id = p_owner_device
  ) into v_has_explicit;

  return coalesce((
    select pg_catalog.jsonb_agg(pg_catalog.to_jsonb(r) order by r.created_at desc)
    from (
      select
        d.id,
        d.merchant_id,
        d.branch_id,
        d.requested_by,
        d.action_type,
        d.target_entity_id,
        d.target_description,
        d.requested_value,
        d.policy_limit,
        d.status,
        d.reviewer_id,
        d.reviewer_device_id,
        d.reason,
        d.emergency_override,
        d.transaction_id,
        d.revision_number,
        d.payload_hash,
        d.policy_version,
        d.expires_at,
        d.consumed_at,
        d.consumed_transaction_id,
        d.resolved_at,
        d.created_at
      from owner.decision_requests d
      where d.merchant_id = p_merchant
        and (p_branch is null or d.branch_id = p_branch)
        and (p_status is null or d.status = p_status)
        and (
          not v_has_explicit
          or exists (
            select 1
            from owner.owner_branch_memberships m
            where m.merchant_id = p_merchant
              and m.owner_device_id = p_owner_device
              and m.branch_id = d.branch_id
          )
        )
      order by d.created_at desc
      limit v_limit
    ) r
  ), '[]'::jsonb);
end;
$$;

-- ---------------------------------------------------------------------------
-- 7. Owner: multi-branch pulse freshness & watermark read model
-- ---------------------------------------------------------------------------

create or replace function owner.get_pulse_summary(
  p_merchant uuid,
  p_owner_device uuid,
  p_branch uuid default null
) returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_has_explicit boolean;
  v_server_time timestamptz := pg_catalog.now();
  v_branches jsonb;
begin
  perform owner.assert_owner_branch_access(p_merchant, p_owner_device, null);
  if p_branch is not null
     and not owner.assert_owner_branch_access(p_merchant, p_owner_device, p_branch) then
    raise exception 'owner device is not assigned to this branch';
  end if;

  select exists (
    select 1
    from owner.owner_branch_memberships m
    where m.merchant_id = p_merchant
      and m.owner_device_id = p_owner_device
  ) into v_has_explicit;

  select coalesce(pg_catalog.jsonb_agg(pg_catalog.to_jsonb(item) order by item.branch_name), '[]'::jsonb)
  into v_branches
  from (
    select
      b.id as branch_id,
      b.name as branch_name,
      b.business_time_zone,
      greatest(
        br.last_ack_at,
        lb.last_received_at
      ) as last_ack_at,
      greatest(
        coalesce(br.last_sequence, 0),
        coalesce(rp.last_sequence, 0),
        coalesce(lb.last_sequence, 0)
      ) as last_sequence,
      coalesce(pending.pending_count, 0) as pending_approvals_count,
      v_server_time as server_time
    from public.branches b
    left join owner.branch_reads br
      on br.merchant_id = b.merchant_id
     and br.branch_id = b.id
    left join sync.read_pointers rp
      on rp.merchant_id = b.merchant_id
     and rp.branch_id = b.id
    left join lateral (
      select max(sb.received_at) as last_received_at,
             max(sb.sequence) as last_sequence
      from sync.bundles sb
      where sb.merchant_id = b.merchant_id
        and sb.branch_id = b.id
    ) lb on true
    left join lateral (
      select count(*)::integer as pending_count
      from owner.decision_requests dr
      where dr.merchant_id = b.merchant_id
        and dr.branch_id = b.id
        and dr.status = 'pending'
        and (dr.expires_at is null or dr.expires_at > v_server_time)
    ) pending on true
    where b.merchant_id = p_merchant
      and (p_branch is null or b.id = p_branch)
      and (
        not v_has_explicit
        or exists (
          select 1
          from owner.owner_branch_memberships m
          where m.merchant_id = p_merchant
            and m.owner_device_id = p_owner_device
            and m.branch_id = b.id
        )
      )
  ) item;

  return pg_catalog.jsonb_build_object(
    'merchant_id', p_merchant,
    'server_time', v_server_time,
    'branches', v_branches
  );
end;
$$;

-- ---------------------------------------------------------------------------
-- 8. Privileges
-- ---------------------------------------------------------------------------

revoke execute on function owner.assert_owner_branch_access(uuid, uuid, uuid)
  from public, anon, authenticated;
revoke execute on function owner.create_decision_request(
  uuid, uuid, uuid, text, text, text, text, bigint, bigint, text, integer, text, text, timestamptz
) from public, anon, authenticated;
revoke execute on function owner.resolve_decision_v2(
  uuid, uuid, text, text, uuid, text, boolean
) from public, anon, authenticated;
revoke execute on function owner.consume_decision(
  uuid, uuid, uuid, uuid, text, text, text
) from public, anon, authenticated;
revoke execute on function owner.list_decisions(uuid, uuid, uuid, text, integer)
  from public, anon, authenticated;
revoke execute on function owner.get_pulse_summary(uuid, uuid, uuid)
  from public, anon, authenticated;

grant execute on function owner.assert_owner_branch_access(uuid, uuid, uuid) to service_role;
grant execute on function owner.create_decision_request(
  uuid, uuid, uuid, text, text, text, text, bigint, bigint, text, integer, text, text, timestamptz
) to service_role;
grant execute on function owner.resolve_decision_v2(
  uuid, uuid, text, text, uuid, text, boolean
) to service_role;
grant execute on function owner.consume_decision(
  uuid, uuid, uuid, uuid, text, text, text
) to service_role;
grant execute on function owner.list_decisions(uuid, uuid, uuid, text, integer) to service_role;
grant execute on function owner.get_pulse_summary(uuid, uuid, uuid) to service_role;
