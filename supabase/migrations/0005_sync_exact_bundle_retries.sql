create or replace function sync.push_bundle(p_bundle jsonb)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_merchant uuid := (p_bundle ->> 'merchant_id')::uuid;
  v_branch uuid := (p_bundle ->> 'branch_id')::uuid;
  v_device uuid := (p_bundle ->> 'device_id')::uuid;
  v_epoch integer := (p_bundle ->> 'writer_epoch')::integer;
  v_event uuid := (p_bundle ->> 'event_id')::uuid;
  v_sequence bigint := coalesce(p_bundle ->> 'device_sequence', p_bundle ->> 'sequence')::bigint;
  v_version integer := (p_bundle ->> 'schema_version')::integer;
  v_transaction text := p_bundle ->> 'transaction_id';
  v_action text := p_bundle ->> 'action';
  v_hash text := p_bundle ->> 'payload_hash';
  v_payload jsonb := case when p_bundle ? 'effects' then p_bundle
    else coalesce(p_bundle -> 'payload', '{}'::jsonb) end;
  v_existing sync.bundles%rowtype;
begin
  if v_merchant is null or v_branch is null or v_device is null or v_event is null
     or coalesce(v_epoch, 0) <= 0 or coalesce(v_sequence, 0) <= 0
     or coalesce(v_version, 0) <= 0 or nullif(v_transaction, '') is null
     or nullif(v_action, '') is null or nullif(v_hash, '') is null
     or jsonb_typeof(v_payload) <> 'object' then
    raise exception 'bundle identity is incomplete';
  end if;

  -- Writer replacement takes the epoch lock before updating the device.
  perform 1 from sync.writer_epochs
    where merchant_id = v_merchant and device_id = v_device
      and epoch = v_epoch and status = 'active'
    for share;
  if not found then
    raise exception 'writer epoch is retired or unknown';
  end if;

  perform 1 from public.devices
    where id = v_device and merchant_id = v_merchant and branch_id = v_branch
      and status = 'active'
    for share;
  if not found then
    raise exception 'device is not the active writer for this branch';
  end if;

  insert into sync.bundles (
    merchant_id, branch_id, device_id, transaction_id, action, payload_hash,
    schema_version, writer_epoch, sequence, event_id, payload
  ) values (
    v_merchant, v_branch, v_device, v_transaction, v_action, v_hash,
    v_version, v_epoch, v_sequence, v_event, v_payload
  ) on conflict (merchant_id, event_id) do nothing;
  if found then
    return jsonb_build_object('event_id', v_event, 'ok', true, 'duplicate', false, 'payload_hash', v_hash);
  end if;

  select * into strict v_existing from sync.bundles
    where merchant_id = v_merchant and event_id = v_event;
  if (v_existing.branch_id, v_existing.device_id, v_existing.writer_epoch,
      v_existing.sequence, v_existing.transaction_id, v_existing.action,
      v_existing.schema_version, v_existing.payload_hash, v_existing.payload)
      is distinct from (v_branch, v_device, v_epoch, v_sequence, v_transaction,
        v_action, v_version, v_hash, v_payload) then
    raise exception 'bundle identity conflicts with the accepted event';
  end if;

  return jsonb_build_object('event_id', v_event, 'ok', true, 'duplicate', true, 'payload_hash', v_hash);
end;
$$;

-- Only a trusted API service can call these routines. The caller verifies
-- device identity and scope before forwarding a request.
grant usage on schema sync to service_role;
revoke execute on function sync.push_bundle(jsonb) from public, anon, authenticated;
revoke execute on function sync.pull_delta(uuid, uuid, text) from public, anon, authenticated;
grant execute on function sync.push_bundle(jsonb) to service_role;
grant execute on function sync.pull_delta(uuid, uuid, text) to service_role;
