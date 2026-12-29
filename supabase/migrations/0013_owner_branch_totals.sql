-- Only the current writer can publish a snapshot, and only at its acknowledged
-- sequence. A subsequent post or writer replacement immediately invalidates it.
create table owner.branch_financial_snapshots (
  merchant_id uuid not null,
  branch_id uuid not null,
  device_id uuid not null,
  writer_epoch integer not null,
  device_sequence bigint not null,
  business_date date not null,
  totals jsonb not null,
  published_at timestamptz not null default now(),
  primary key (merchant_id, branch_id)
);
alter table owner.branch_financial_snapshots enable row level security;
revoke all on owner.branch_financial_snapshots from public, anon, authenticated;

create function owner.publish_branch_totals(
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
create function owner.get_pulse_with_totals(p_merchant uuid,p_owner_device uuid,p_branch uuid default null)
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
