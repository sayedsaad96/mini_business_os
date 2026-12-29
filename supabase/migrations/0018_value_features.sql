-- Only signed plan entitlements can grant access. Rollout overrides may revoke it.
create function private.value_features(p_merchant uuid,p_branch uuid)
returns jsonb language sql stable security definer set search_path='' as $$
  with grants as (
    select f.key from public.subscriptions s join private.plans p using(plan_code)
    cross join lateral jsonb_array_elements_text(p.features) f(key)
    where s.merchant_id=p_merchant and f.key in ('lost_sales','replacement_cost','purchase_planner')
      and admin.resolve_feature_flags(p_merchant,p_branch)->f.key = 'true'::jsonb
  )
  select coalesce(jsonb_agg(distinct key order by key),'[]'::jsonb) from grants
    where key<>'purchase_planner' or (select count(distinct key) from grants)=3;
$$;
revoke execute on function private.value_features(uuid,uuid) from public,anon,authenticated;

create or replace function public.get_device_licence(p_device_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_device public.devices;
  v_merchant_status text;
  v_branch_status text;
  v_sub_status text;
  v_period_end timestamptz;
  v_deadline timestamptz;
  v_epoch integer;
  v_valid_until timestamptz;
  v_grace_until timestamptz;
  v_status text;
begin
  select * into v_device from public.devices where id = p_device_id;
  if not found then
    raise exception 'device not found';
  end if;

  select status into v_merchant_status from public.merchants where id = v_device.merchant_id;
  select status into v_branch_status from public.branches where id = v_device.branch_id;
  select status, current_period_end, private.access_deadline(subscriptions)
    into v_sub_status, v_period_end, v_deadline
    from public.subscriptions where merchant_id = v_device.merchant_id;
  if v_device.role = 'writer' then
    select max(epoch) into v_epoch
      from sync.writer_epochs
      where merchant_id = v_device.merchant_id
        and device_id = v_device.id
        and branch_id = v_device.branch_id
        and status = 'active';
  else
    v_epoch := 0;
  end if;

  if v_period_end is null then
    select expires_at into v_period_end
      from public.entitlements where device_id = v_device.id;
  end if;
  v_valid_until := coalesce(v_period_end, pg_catalog.now());

  v_status := case
    when v_device.status <> 'active'
      or coalesce(v_branch_status, '') <> 'active'
      or coalesce(v_merchant_status, '') <> 'active'
      or now() >= coalesce(v_deadline, v_valid_until)
      or (v_sub_status is not null and v_deadline is null)
      or (v_device.role = 'writer' and v_epoch is null)
    then 'suspended'
    else 'active'
  end;

  v_grace_until := case when v_status='active' then coalesce(v_deadline,v_valid_until)
    else v_valid_until end;

  return jsonb_build_object(
    'merchant_id', v_device.merchant_id,
    'branch_id', v_device.branch_id,
    'device_id', v_device.id,
    'writer_id', v_device.writer_id,
    'writer_epoch', coalesce(v_epoch, 0),
    'device_role', v_device.role,
    'subscription_status', v_status,
    'value_features', case when v_status='active' then
      private.value_features(v_device.merchant_id,v_device.branch_id) else '[]'::jsonb end,
    'raw_subscription_status', coalesce(v_sub_status, 'active'),
    'valid_until', v_valid_until,
    'offline_grace_until', v_grace_until,
    'issued_at', pg_catalog.now()
  );
end;
$$;

create or replace function owner.publish_branch_totals(
  p_merchant uuid, p_branch uuid, p_device uuid, p_epoch integer,
  p_sequence bigint, p_date date, p_totals jsonb
) returns boolean language plpgsql security definer set search_path = '' as $$
declare
  metric text;
  safe_totals jsonb := '{}';
begin
  if p_sequence is null or p_sequence < 0 or p_epoch is null or p_epoch < 1 then
    raise exception 'invalid snapshot sequence';
  end if;
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(
    concat_ws(':', p_merchant, p_branch, p_device, p_epoch), 0));
  perform 1 from public.devices d
    join public.branches b on b.id = d.branch_id and b.merchant_id = d.merchant_id
    join sync.writer_epochs e on e.merchant_id=d.merchant_id and e.device_id=d.id
    where d.merchant_id=p_merchant and d.branch_id=p_branch and d.id=p_device
      and d.role='writer' and d.status='active' and e.status='active' and e.epoch=p_epoch
      and (now() at time zone b.business_time_zone)::date = p_date
    for share of d,e;
  if not found or p_sequence <> coalesce((select last_sequence from sync.device_sequences
    where merchant_id=p_merchant and branch_id=p_branch and device_id=p_device and writer_epoch=p_epoch),0)
  then raise exception 'snapshot writer, business date or sequence mismatch'; end if;

  foreach metric in array array['sales','count','collections','expenses','receivables','payables','cash','shifts'] loop
    if coalesce(p_totals->>metric,'') !~ '^-?[0-9]{1,19}$' then
      raise exception 'invalid snapshot total';
    end if;
    safe_totals := safe_totals || jsonb_build_object(metric, (p_totals->>metric)::bigint::text);
  end loop;
  -- Optional counters never block the financial snapshot or transmit customer details.
  if p_totals ? 'demand_requests' and (public.get_device_licence(p_device)->'value_features') ? 'lost_sales' then
    foreach metric in array array['demand_requests','demand_recovered_minor','demand_available'] loop
      if p_totals->>metric ~ '^[0-9]{1,18}$' then
        safe_totals := safe_totals || jsonb_build_object(metric, (p_totals->>metric)::bigint::text);
      end if;
    end loop;
  end if;
  insert into owner.branch_financial_snapshots values
    (p_merchant,p_branch,p_device,p_epoch,p_sequence,p_date,safe_totals,now())
  on conflict (merchant_id,branch_id) do update set
    device_id=excluded.device_id, writer_epoch=excluded.writer_epoch,
    device_sequence=excluded.device_sequence, business_date=excluded.business_date,
    totals=excluded.totals, published_at=excluded.published_at;
  return true;
end;
$$;

-- Reuse the existing membership-filtered branch list. Never add a branch
-- through a totals join, even if an old snapshot for that branch still exists.
create or replace function owner.get_pulse_with_totals(p_merchant uuid,p_owner_device uuid,p_branch uuid default null)
returns jsonb language sql stable security definer set search_path = '' as $$
  with pulse as (select owner.get_pulse_summary(p_merchant,p_owner_device,p_branch) as data)
  select data || jsonb_build_object('branches',coalesce((
    select jsonb_agg(item || jsonb_build_object('totals', snap.totals,'published_at',snap.published_at) order by ord)
    from jsonb_array_elements(data->'branches') with ordinality as branch(item,ord)
    left join lateral (
      select s.totals,s.published_at from owner.branch_financial_snapshots s
      join public.devices d on d.id=s.device_id and d.merchant_id=s.merchant_id and d.branch_id=s.branch_id
      join sync.writer_epochs e on e.device_id=d.id and e.merchant_id=s.merchant_id and e.epoch=s.writer_epoch
      left join sync.device_sequences seq on seq.merchant_id=s.merchant_id and seq.branch_id=s.branch_id
        and seq.device_id=s.device_id and seq.writer_epoch=s.writer_epoch
      where s.merchant_id=p_merchant and s.branch_id=(item->>'branch_id')::uuid
        and d.status='active' and d.role='writer' and e.status='active'
        and coalesce(seq.last_sequence,0)=s.device_sequence
        and s.business_date=(now() at time zone (item->>'business_time_zone'))::date
    ) snap on true
  ), '[]'::jsonb)) from pulse;
$$;
revoke execute on function owner.publish_branch_totals(uuid,uuid,uuid,integer,bigint,date,jsonb) from public,anon,authenticated;
revoke execute on function owner.get_pulse_with_totals(uuid,uuid,uuid) from public,anon,authenticated;
grant execute on function owner.publish_branch_totals(uuid,uuid,uuid,integer,bigint,date,jsonb) to service_role;
grant execute on function owner.get_pulse_with_totals(uuid,uuid,uuid) to service_role;
