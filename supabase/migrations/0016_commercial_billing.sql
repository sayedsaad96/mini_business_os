-- Commercial data belongs to the operator. Never post a SaaS payment to a shop's ledger.
create table private.provisioning (
  actor text not null, key text not null, payload jsonb not null, result jsonb not null,
  primary key(actor,key)
);
revoke execute on function public.admin_record_payment(text,uuid,bigint,text,integer,text,text),
  public.admin_set_subscription_status(text,uuid,text) from service_role;
create table private.invoices (
  id uuid primary key default gen_random_uuid(),
  merchant_id uuid not null references public.merchants(id),
  plan_code text not null references private.plans,
  amount_minor bigint not null check(amount_minor>0),
  currency text not null, period_days integer not null,
  paid_minor bigint not null default 0 check(paid_minor between 0 and amount_minor),
  due_at timestamptz not null, created_at timestamptz not null default now(),
  request_key text not null, unique(merchant_id,request_key), unique(merchant_id,id)
);
create unique index one_open_invoice on private.invoices(merchant_id) where paid_minor < amount_minor;
alter table public.subscription_payments add column invoice_id uuid,
  add foreign key(merchant_id,invoice_id) references private.invoices(merchant_id,id);
create table private.renewals (
  id uuid primary key default gen_random_uuid(), merchant_id uuid not null references public.merchants,
  created_at timestamptz not null default now(), status text not null default 'open'
);
create unique index one_open_renewal on private.renewals(merchant_id) where status='open';

create function admin.provision_merchant(p_actor text,p_key text,p_payload jsonb)
returns jsonb language plpgsql security definer set search_path='' as $$
declare
  old private.provisioning;
  result jsonb;
  days integer := coalesce((p_payload->>'trial_days')::int,14);
  trial boolean := coalesce((p_payload->>'start_trial')::boolean,false);
begin
  if nullif(btrim(p_key),'') is null or length(p_key)>160 then raise exception 'creation key required'; end if;
  perform pg_advisory_xact_lock(hashtextextended(p_actor||':'||p_key,0));
  select * into old from private.provisioning where actor=p_actor and key=p_key;
  if found then
    if old.payload is distinct from p_payload then raise exception 'creation key conflict'; end if;
    return old.result;
  end if;
  if days not between 1 and 3660 or (trial and days not in (14,30)) then raise exception 'invalid period'; end if;
  result := public.admin_create_merchant(p_actor,p_payload->>'business_name',p_payload->>'contact_name',
    p_payload->>'phone',coalesce(p_payload->>'business_preset','general_trade'),coalesce(p_payload->>'currency','EGP'),
    coalesce(p_payload->>'branch_name','الفرع الرئيسي'),coalesce(p_payload->>'business_time_zone','Africa/Cairo'),
    case when trial then 0 else days end,case when trial then 0 else coalesce((p_payload->>'grace_days')::int,0) end);
  if trial then
    update public.subscriptions set status='trial',pending_trial_days=days where merchant_id=(result->>'merchant_id')::uuid;
    result := result || jsonb_build_object('subscription_status','trial','current_period_end',null,'pending_trial_days',days);
  end if;
  insert into private.provisioning values(p_actor,p_key,p_payload,result);
  return result;
end $$;

create function admin.save_plan(p_user uuid,p_actor text,p_role text,p_plan jsonb)
returns jsonb language plpgsql security definer set search_path='' as $$
declare before_plan private.plans; saved private.plans;
begin
  select * into before_plan from private.plans where plan_code=p_plan->>'plan_code' for update;
  insert into private.plans values (p_plan->>'plan_code',(p_plan->>'amount_minor')::bigint,
    upper(p_plan->>'currency'),(p_plan->>'period_days')::int,(p_plan->>'max_branches')::int,
    (p_plan->>'max_devices')::int,coalesce(p_plan->'features','[]'))
  on conflict(plan_code) do update set amount_minor=excluded.amount_minor,currency=excluded.currency,
    period_days=excluded.period_days,max_branches=excluded.max_branches,max_devices=excluded.max_devices,features=excluded.features
  returning * into saved;
  perform admin.write_audit(p_user,p_actor,p_role,'plan_saved',null,'plan',saved.plan_code,null,to_jsonb(before_plan),to_jsonb(saved));
  return to_jsonb(saved);
end $$;

-- Only block new capacity, never delete or retire a device during a downgrade.
create function private.enforce_capacity() returns trigger language plpgsql security definer set search_path='' as $$
declare limits private.plans;
begin
  if new.status<>'active' or (tg_op='UPDATE' and old.status='active') then return new; end if;
  perform 1 from public.merchants where id=new.merchant_id for update;
  select p.* into limits from private.plans p join public.subscriptions s using(plan_code) where s.merchant_id=new.merchant_id;
  if not found then return new; end if;
  if new.status='active' and (tg_op='INSERT' or old.status<>'active') then
    if tg_table_name='branches' and (select count(*) from public.branches where merchant_id=new.merchant_id and status='active')>=limits.max_branches
      then raise exception 'branch limit reached'; end if;
    if tg_table_name='devices' and (select count(*) from public.devices where merchant_id=new.merchant_id and status='active')>=limits.max_devices
      then raise exception 'device limit reached'; end if;
  end if;
  return new;
end $$;
create trigger plan_branch_cap before insert or update of status on public.branches for each row execute function private.enforce_capacity();
create trigger plan_device_cap before insert or update of status on public.devices for each row execute function private.enforce_capacity();

create function admin.open_invoice(p_user uuid,p_actor text,p_role text,p_merchant uuid,p_plan text,p_due timestamptz,p_key text)
returns jsonb language plpgsql security definer set search_path='' as $$
declare bill private.invoices;
begin
  if nullif(btrim(p_key),'') is null or p_due is null then raise exception 'invoice key and due date required'; end if;
  perform 1 from public.merchants where id=p_merchant for update;
  select * into bill from private.invoices where merchant_id=p_merchant and request_key=p_key;
  if found then
    if bill.plan_code is distinct from p_plan or bill.due_at is distinct from p_due then raise exception 'invoice key conflict'; end if;
    return to_jsonb(bill);
  end if;
  if exists(select 1 from private.invoices where merchant_id=p_merchant and paid_minor<amount_minor) then raise exception 'outstanding invoice exists'; end if;
  insert into private.invoices(merchant_id,plan_code,amount_minor,currency,period_days,due_at,request_key)
    select p_merchant,plan_code,amount_minor,currency,period_days,p_due,p_key from private.plans where plan_code=p_plan
    returning * into bill;
  if not found then raise exception 'plan not found'; end if;
  perform admin.write_audit(p_user,p_actor,p_role,'invoice_opened',p_merchant,'invoice',bill.id::text,null,null,to_jsonb(bill));
  return to_jsonb(bill);
end $$;

create function admin.pay_invoice(p_user uuid,p_actor text,p_role text,p_merchant uuid,p_invoice uuid,
  p_amount bigint,p_method text,p_key text,p_notes text)
returns jsonb language plpgsql security definer set search_path='' as $$
declare
  bill private.invoices; sub public.subscriptions; prior public.subscription_payments;
  paid boolean; starts timestamptz; ends timestamptz; pay_id uuid;
begin
  if nullif(trim(p_key),'') is null or nullif(trim(p_method),'') is null or coalesce(p_amount,0)<=0 then
    raise exception 'payment key, positive amount and method required';
  end if;
  perform 1 from public.merchants where id=p_merchant for update;
  select * into strict bill from private.invoices where merchant_id=p_merchant and id=p_invoice for update;
  select * into prior from public.subscription_payments where merchant_id=p_merchant and idempotency_key=p_key;
  if found then
    if prior.invoice_id is distinct from p_invoice or prior.amount_minor<>p_amount or prior.method<>p_method then
      raise exception 'payment key conflict';
    end if;
    return jsonb_build_object('duplicate',true,'payment_id',prior.id,'paid_minor',bill.paid_minor,
      'status',case when bill.paid_minor=bill.amount_minor then 'paid' else 'partial' end);
  end if;
  if p_amount>bill.amount_minor-bill.paid_minor then raise exception 'payment exceeds outstanding amount'; end if;
  select * into strict sub from public.subscriptions where merchant_id=p_merchant for update;
  update private.invoices set paid_minor=paid_minor+p_amount where id=p_invoice returning * into bill;
  paid := bill.paid_minor=bill.amount_minor;
  starts := greatest(now(),sub.current_period_end);
  ends := case when paid then starts + bill.period_days*interval '24 hours' else starts end;
  insert into public.subscription_payments(merchant_id,invoice_id,amount_minor,currency,method,period_days,
    period_start,period_end,notes,recorded_by,idempotency_key)
  values(p_merchant,p_invoice,p_amount,bill.currency,p_method,bill.period_days,starts,ends,p_notes,p_actor,p_key)
  returning id into pay_id;
  if paid then
    update public.subscriptions set current_period_start=starts,current_period_end=ends,plan_code=bill.plan_code,
      pending_trial_days=null,explicit_grace_until=null, updated_at=now(),updated_by=p_actor,
      status=case when status in ('suspended','restricted','cancelled') then status else 'active' end
      where merchant_id=p_merchant;
    update public.merchants set plan_code=bill.plan_code where id=p_merchant;
    update private.renewals set status='paid' where merchant_id=p_merchant and status='open';
  end if;
  perform admin.write_audit(p_user,p_actor,p_role,'invoice_payment',p_merchant,'payment',pay_id::text,p_notes,
    null,jsonb_build_object('invoice_id',p_invoice,'amount_minor',p_amount,'extended',paid,'period_end',ends));
  return jsonb_build_object('duplicate',false,'payment_id',pay_id,'paid_minor',bill.paid_minor,'period_end',ends,
    'status',case when paid then 'paid' else 'partial' end);
end $$;


-- Restrict the legacy entry point while an invoice is outstanding.
create function private.guard_legacy_payment() returns trigger language plpgsql security definer set search_path='' as $$
begin
  if new.invoice_id is null then
    perform 1 from public.merchants where id=new.merchant_id for update;
    if exists(select 1 from private.invoices where merchant_id=new.merchant_id and paid_minor<amount_minor) then
      raise exception 'allocate payment to the open invoice';
    end if;
    if exists(select 1 from public.subscriptions s join private.plans p using(plan_code)
        where s.merchant_id=new.merchant_id) then
      raise exception 'registered plans require an invoice';
    end if;
  end if;
  return new;
end $$;
create trigger guard_legacy_payment before insert on public.subscription_payments for each row execute function private.guard_legacy_payment();

create function admin.request_renewal(p_device uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
declare d public.devices; req private.renewals;
begin
  select * into strict d from public.devices where id=p_device and status='active';
  if d.role='writer' and not exists(select 1 from sync.writer_epochs where device_id=d.id and status='active') then
    raise exception 'retired device';
  end if;
  perform 1 from public.merchants where id=d.merchant_id for update;
  insert into private.renewals(merchant_id) values(d.merchant_id)
    on conflict(merchant_id) where status='open' do update set status='open' returning * into req;
  return to_jsonb(req);
end $$;

create table private.profile_history (
  id uuid primary key default gen_random_uuid(),merchant_id uuid not null references public.merchants,
  device_id uuid references public.devices,previous_name text not null,business_name text not null,
  changed_at timestamptz not null default now(),actor text not null
);
create function admin.commercial_overview()
returns jsonb language sql stable security definer set search_path='' as $$
  select jsonb_build_object(
    'plans',coalesce((select jsonb_agg(p order by plan_code) from private.plans p),'[]'),
    'invoices',coalesce((select jsonb_agg((to_jsonb(i)-'request_key')||jsonb_build_object('status',
      case when paid_minor=amount_minor then 'paid' when due_at<now() then 'overdue'
           when paid_minor>0 then 'partial' else 'due' end) order by created_at desc) from private.invoices i),'[]'),
    'requests',coalesce((select jsonb_agg(r order by created_at desc) from private.renewals r where status='open'),'[]'),
    'history',coalesce((select jsonb_agg(h order by changed_at desc) from private.profile_history h),'[]'),
    'collections',coalesce((select jsonb_agg(t) from (select currency,sum(amount_minor) amount_minor
       from public.subscription_payments group by currency) t),'[]'),
    'trials',(select count(*) from public.subscriptions where status='trial' and private.access_deadline(subscriptions)>now()),
    'expiring',(select count(*) from public.subscriptions where status in ('active','trial','grace')
        and current_period_end>now() and current_period_end<=now()+interval '7 days'),
    'overdue',(select count(*) from private.invoices where paid_minor<amount_minor and due_at<now()))
$$;
revoke all on function private.enforce_capacity(),private.guard_legacy_payment() from public,anon,authenticated;
revoke all on private.provisioning,private.plans,private.invoices,private.renewals,private.profile_history from public,anon,authenticated;


create or replace function admin.record_payment_idempotent(
  p_actor_user_id uuid,
  p_actor_email text,
  p_actor_role text,
  p_merchant_id uuid,
  p_amount_minor bigint,
  p_method text,
  p_period_days integer,
  p_currency text default 'EGP',
  p_notes text default null,
  p_idempotency_key text default null,
  p_request_id text default null
) returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_key text := nullif(trim(coalesce(p_idempotency_key, '')), '');
  v_curr text := coalesce(nullif(trim(p_currency), ''), 'EGP');
  v_hash text := pg_catalog.encode(
    extensions.digest(
      p_merchant_id::text || '|' || p_amount_minor::text || '|' || v_curr || '|' || trim(coalesce(p_method, '')) || '|' || p_period_days::text,
      'sha256'
    ),
    'hex'
  );
  v_existing public.subscription_payments;
  v_sub public.subscriptions;
  v_start timestamptz;
  v_end timestamptz;
  v_payment_id uuid := pg_catalog.gen_random_uuid();
  v_actor text := coalesce(nullif(trim(p_actor_email), ''), p_actor_user_id::text, 'operator');
begin
  if p_amount_minor <= 0 or p_period_days < 1 or p_period_days > 3660 or coalesce(trim(p_method), '') = '' then
    raise exception 'invalid payment parameters';
  end if;
  perform 1 from public.merchants where id=p_merchant_id for update;
  if not found then
    raise exception 'merchant not found';
  end if;

  if v_key is not null then
    select * into v_existing from public.subscription_payments
    where merchant_id = p_merchant_id and idempotency_key = v_key;
    if found then
      if v_existing.request_hash is distinct from v_hash then
        raise exception 'idempotency_conflict: payment key reused with different payload';
      end if;
      return jsonb_build_object(
        'payment_id', v_existing.id,
        'period_start', v_existing.period_start,
        'period_end', v_existing.period_end,
        'subscription_status', (select status from public.subscriptions where merchant_id=p_merchant_id),
        'duplicate', true
      );
    end if;
  end if;

  select * into v_sub from public.subscriptions where merchant_id = p_merchant_id for update;
  v_start := case
    when found and v_sub.current_period_end > pg_catalog.now()
      then v_sub.current_period_end
    else pg_catalog.now()
  end;
  v_end := v_start + make_interval(days => p_period_days);

  insert into public.subscription_payments (
    id, merchant_id, amount_minor, currency, method, period_days,
    period_start, period_end, notes, recorded_by, idempotency_key, request_hash
  ) values (
    v_payment_id, p_merchant_id, p_amount_minor, v_curr, trim(p_method), p_period_days,
    v_start, v_end, p_notes, v_actor, v_key, v_hash
  );

  insert into public.subscriptions (
    merchant_id, status, current_period_start, current_period_end, updated_at, updated_by
  ) values (
    p_merchant_id, 'active', v_start, v_end, pg_catalog.now(), v_actor
  ) on conflict (merchant_id) do update set
    status = case when subscriptions.status in ('suspended','restricted','cancelled') then subscriptions.status else 'active' end,
    pending_trial_days = null, explicit_grace_until = null,
    current_period_start = excluded.current_period_start,
    current_period_end = excluded.current_period_end,
    status_reason = case when subscriptions.status in ('suspended','restricted','cancelled') then subscriptions.status_reason end,
    updated_at = pg_catalog.now(),
    updated_by = excluded.updated_by;

  perform admin.write_audit(
    p_actor_user_id, v_actor, p_actor_role, 'payment_recorded',
    p_merchant_id, 'payment', v_payment_id::text, p_notes,
    null, jsonb_build_object('amount_minor', p_amount_minor, 'currency', v_curr, 'period_days', p_period_days, 'period_end', v_end),
    p_request_id
  );

  return jsonb_build_object(
    'payment_id', v_payment_id,
    'period_start', v_start,
    'period_end', v_end,
    'subscription_status', (select status from public.subscriptions where merchant_id=p_merchant_id),
    'duplicate', false
  );
end;
$$;

revoke all on function admin.provision_merchant(text,text,jsonb),
  admin.save_plan(uuid,text,text,jsonb),
  admin.open_invoice(uuid,text,text,uuid,text,timestamptz,text),
  admin.pay_invoice(uuid,text,text,uuid,uuid,bigint,text,text,text),
  admin.request_renewal(uuid),
  admin.commercial_overview() from public, anon, authenticated;
grant execute on function admin.provision_merchant(text,text,jsonb),
  admin.save_plan(uuid,text,text,jsonb),
  admin.open_invoice(uuid,text,text,uuid,text,timestamptz,text),
  admin.pay_invoice(uuid,text,text,uuid,uuid,bigint,text,text,text),
  admin.request_renewal(uuid),
  admin.commercial_overview() to service_role;
