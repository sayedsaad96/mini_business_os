-- No device or anonymous auth user can mint their own phone-verification ticket.
create table private.otp_limits (
  phone text not null, action text not null, since timestamptz not null,
  last_attempt timestamptz not null, attempts int not null, primary key(phone,action)
);
create table private.phone_tickets (
  token uuid primary key default gen_random_uuid(), auth_id uuid not null,
  phone text not null, expires_at timestamptz not null default now()+interval '5 minutes'
);
create table private.trial_accounts (
  auth_id uuid primary key, phone text unique not null, merchant_id uuid unique not null references public.merchants,
  branch_id uuid not null references public.branches, last_code uuid references public.activation_codes
);
create function admin.otp_allow(p_phone text,p_action text) returns boolean
language plpgsql security definer set search_path='' as $$
declare lim private.otp_limits;
begin
  if p_action not in ('send','verify') or p_phone !~ '^[+][1-9][0-9]{7,14}$' then return false; end if;
  insert into private.otp_limits values(p_phone,p_action,now(),now(),1)
    on conflict(phone,action) do nothing;
  if found then return true; end if;
  select * into strict lim from private.otp_limits where phone=p_phone and action=p_action for update;
  if p_action='send' and lim.last_attempt>now()-interval '60 seconds' then return false; end if;
  if lim.since<=now()-interval '1 hour' then lim.since:=now(); lim.attempts:=0; end if;
  if lim.attempts >= (case p_action when 'send' then 5 else 10 end) then return false; end if;
  update private.otp_limits set since=lim.since,last_attempt=now(),attempts=lim.attempts+1 where phone=p_phone and action=p_action;
  return true;
end $$;

create function admin.phone_ticket(p_user uuid,p_phone text) returns jsonb
language plpgsql security definer set search_path='' as $$
declare k uuid;
begin
  delete from private.phone_tickets where auth_id=p_user or expires_at<=now();
  insert into private.phone_tickets(auth_id,phone) values(p_user,p_phone) returning token into k;
  return jsonb_build_object('access_token',k);
end $$;

-- For duplicate review only. A contact match never authenticates a caller.
create function private.contact_digits(value text) returns text
language sql immutable strict set search_path='' as $$
  select case when digits ~ '^01[0125][0-9]{8}$' then '2'||digits
              when left(digits,2)='00' then substr(digits,3) else digits end
  from (select regexp_replace(translate(value,'٠١٢٣٤٥٦٧٨٩۰۱۲۳۴۵۶۷۸۹','01234567890123456789'),'[^0-9]','','g') digits) q
$$;
revoke all on function private.contact_digits(text) from public,anon,authenticated;

create function admin.enrol_trial(p_ticket uuid,p_name text,p_branch text,p_recovery boolean,p_days int)
returns jsonb language plpgsql security definer set search_path='' as $$
declare
  identity_row private.phone_tickets;
  account private.trial_accounts;
  created jsonb;
  issued jsonb;
  permanent text;
begin
  delete from private.phone_tickets where token=p_ticket and expires_at>now() returning * into identity_row;
  if not found then raise exception 'verification expired'; end if;
  perform pg_advisory_xact_lock(hashtextextended(identity_row.phone,1));
  select * into account from private.trial_accounts
    where auth_id=identity_row.auth_id or phone=identity_row.phone for update;
  if found then
    if account.auth_id<>identity_row.auth_id or account.phone<>identity_row.phone then
      return jsonb_build_object('existing',true);
    end if;
  else
    -- A contact phone from manual provisioning is NOT a verified account.
    -- Escalate a match for review, never return that merchant's credentials.
    if exists(select 1 from public.merchants where private.contact_digits(phone) =
       private.contact_digits(identity_row.phone)) then return jsonb_build_object('existing',true); end if;
    if p_recovery then return jsonb_build_object('not_found',true); end if;
    if p_days not in (14,30) or length(btrim(p_name)) not between 1 and 150 or length(btrim(p_branch)) not between 1 and 120
      then raise exception 'invalid trial'; end if;
    created:=admin.provision_merchant('verified-trial',identity_row.auth_id::text,jsonb_build_object(
      'start_trial',true,'trial_days',p_days,'business_name',p_name,'branch_name',p_branch,'phone',identity_row.phone));
    insert into private.trial_accounts(auth_id,phone,merchant_id,branch_id) values(
      identity_row.auth_id,identity_row.phone,(created->>'merchant_id')::uuid,(created->>'branch_id')::uuid)
      returning * into account;
  end if;
  select code into permanent from public.merchants where id=account.merchant_id for update;
  perform 1 from public.branches where id=account.branch_id for update;
  if exists(select 1 from public.devices where merchant_id=account.merchant_id)
    or not exists(select 1 from public.subscriptions where merchant_id=account.merchant_id and pending_trial_days is not null and status='trial')
    then return jsonb_build_object('existing',true,'merchant_code',permanent); end if;
  if account.last_code is not null then
    perform public.admin_cancel_activation_code('verified-trial',account.last_code,'superseded before activation');
  end if;
  issued:=public.admin_issue_activation_code('verified-trial',account.merchant_id,account.branch_id,1);
  update private.trial_accounts set last_code=(issued->>'code_id')::uuid where auth_id=account.auth_id;
  return jsonb_build_object('code',issued->>'code');
end $$;

-- Changes submitted by a writer are proposals. The device token proves the
-- branch, not a local staff member's cloud identity. Only operators may approve.
alter table public.merchants add column profile_version bigint not null default 0;
create table private.profile_requests (
  merchant_id uuid not null references public.merchants, device_id uuid not null references public.devices,
  request_id text not null, expected_version bigint not null, changes jsonb not null,
  state text not null check(state in ('pending','approved','rejected','conflict')),
  created_at timestamptz not null default now(), primary key(device_id,request_id)
);
create function private.advance_profile() returns trigger language plpgsql security definer set search_path='' as $$
begin
  if (old.business_name,old.phone) is distinct from (new.business_name,new.phone) then
    new.profile_version:=old.profile_version+1;
    insert into private.profile_history(merchant_id,device_id,previous_name,business_name,actor)
    values(old.id,nullif(current_setting('mbos.profile_device',true),'')::uuid,old.business_name,new.business_name,
      coalesce(nullif(current_setting('mbos.profile_operator',true),''),'operator'));
    update private.profile_requests set state='conflict' where merchant_id=old.id and state='pending';
  end if;
  return new;
end $$;
create trigger advance_profile before update of business_name,phone on public.merchants
  for each row execute function private.advance_profile();

create function admin.device_profile(p_device uuid,p_merchant uuid,p_branch uuid,p_epoch int,p_change jsonb)
returns jsonb language plpgsql security definer set search_path='' as $$
declare
  m public.merchants;
  proposal private.profile_requests;
  request_key text:=p_change->>'id';
begin
  if not exists(select 1 from public.devices d join sync.writer_epochs w on w.device_id=d.id
    where d.id=p_device and d.branch_id=p_branch and d.merchant_id=p_merchant and d.status='active'
      and d.role='writer' and w.branch_id=p_branch and w.merchant_id=p_merchant and w.status='active' and w.epoch=p_epoch)
    then raise exception 'device scope mismatch'; end if;
  select * into strict m from public.merchants where id=p_merchant for update;
  if (public.get_device_licence(p_device)->>'subscription_status') is distinct from 'active' then raise exception 'inactive device'; end if;
  if request_key is not null then
    if length(request_key) not between 1 and 80 or (p_change->>'version') is null
      or not (p_change ? 'business_name' or p_change ? 'phone')
      or (p_change ? 'business_name' and coalesce(length(trim(p_change->>'business_name')),0) not between 1 and 150)
      or length(p_change->>'phone')>32
      or (p_change-array['version','id','phone','business_name','editor'])<>'{}'::jsonb then raise exception 'invalid profile change'; end if;
    insert into private.profile_requests(merchant_id,device_id,request_id,expected_version,changes,state)
    values(p_merchant,p_device,request_key,(p_change->>'version')::bigint,p_change,
      case when m.profile_version=(p_change->>'version')::bigint then 'pending' else 'conflict' end)
    on conflict(device_id,request_id) do nothing;
    select * into strict proposal from private.profile_requests where device_id=p_device and request_id=request_key;
    if proposal.changes<>p_change or proposal.merchant_id<>p_merchant then raise exception 'profile key conflict'; end if;
  end if;
  return jsonb_build_object('merchant_id',m.id,'business_name',m.business_name,'phone',m.phone,
    'version',m.profile_version,'state',coalesce(proposal.state,'current'));
end $$;

create function admin.review_profile(p_user uuid,p_actor text,p_role text,p_merchant uuid,p_device uuid,p_key text,p_approve boolean)
returns jsonb language plpgsql security definer set search_path='' as $$
declare m public.merchants; proposal private.profile_requests;
begin
  select * into strict m from public.merchants where id=p_merchant for update;
  select * into strict proposal from private.profile_requests
    where merchant_id=p_merchant and device_id=p_device and request_id=p_key for update;
  if proposal.state not in ('pending','conflict') then raise exception 'already reviewed'; end if;
  if p_approve and (proposal.expected_version<>m.profile_version or proposal.state='conflict')
    then raise exception 'profile conflict'; end if;
  update private.profile_requests set state=case when p_approve then 'approved' else 'rejected' end
    where device_id=p_device and request_id=p_key;
  if p_approve then
    if not exists(select 1 from public.devices where id=p_device and merchant_id=p_merchant and status='active')
      then raise exception 'inactive device'; end if;
    perform set_config('mbos.profile_device',p_device::text,true);
    perform set_config('mbos.profile_operator',p_actor,true);
    update public.merchants set business_name=coalesce(trim(proposal.changes->>'business_name'),business_name),
      phone=case when proposal.changes ? 'phone' then nullif(trim(proposal.changes->>'phone'),'') else phone end where id=p_merchant;
    perform set_config('mbos.profile_device','',true);
    perform set_config('mbos.profile_operator','',true);
  end if;
  perform admin.write_audit(p_user,p_actor,p_role,'profile_reviewed',p_merchant,'device',p_device::text,
    null,null,jsonb_build_object('request_id',p_key,'approved',p_approve));
  return jsonb_build_object('approved',p_approve);
end $$;
revoke all on private.trial_accounts,private.otp_limits,private.phone_tickets,private.profile_requests from public,anon,authenticated;
revoke all on function private.advance_profile() from public,anon,authenticated;

create or replace function admin.commercial_overview()
returns jsonb language sql stable security definer set search_path='' as $$
  select jsonb_build_object(
    'profile_requests',coalesce((select jsonb_agg(x order by created_at desc) from private.profile_requests x where state in ('pending','conflict')),'[]'),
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
revoke all on function admin.otp_allow(text,text),
  admin.phone_ticket(uuid,text),
  admin.enrol_trial(uuid,text,text,boolean,int),
  admin.device_profile(uuid,uuid,uuid,int,jsonb),
  admin.review_profile(uuid,text,text,uuid,uuid,text,boolean) from public, anon, authenticated;
grant execute on function admin.otp_allow(text,text),
  admin.phone_ticket(uuid,text),
  admin.enrol_trial(uuid,text,text,boolean,int),
  admin.device_profile(uuid,uuid,uuid,int,jsonb),
  admin.review_profile(uuid,text,text,uuid,uuid,text,boolean) to service_role;

create or replace function public.admin_list_merchants(p_search text default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_rows jsonb;
begin
  select coalesce(jsonb_agg(row_to_json(r) order by r.created_at desc), '[]'::jsonb)
  into v_rows
  from (
    select
      m.id as merchant_id,
      m.code as merchant_code,
      m.business_name,
      m.contact_name,
      m.phone,
      m.status as merchant_status,
      m.business_preset,
      m.currency,
      s.status as subscription_status,
      s.current_period_start,
      case when s.pending_trial_days is null then s.current_period_end end as current_period_end,
      s.pending_trial_days,
      private.access_deadline(s) as access_until,
      coalesce((select case when i.paid_minor=i.amount_minor then 'paid'
        when i.due_at<now() then 'overdue' when i.paid_minor>0 then 'partial' else 'due' end
        from private.invoices i where i.merchant_id=m.id
        order by (i.paid_minor<i.amount_minor) desc, i.created_at desc limit 1),'unknown') as payment_status,
      exists(select 1 from private.profile_requests pr where pr.merchant_id=m.id and pr.state in ('pending','conflict')) as profile_pending,
      s.grace_days,
      (select count(*) from public.branches b where b.merchant_id = m.id) as branch_count,
      (select count(*) from public.devices d where d.merchant_id = m.id and d.status = 'active') as active_device_count,
      coalesce(
        (select max(b.received_at) from sync.bundles b where b.merchant_id = m.id),
        (select max(d.last_sync_at) from public.devices d where d.merchant_id = m.id)
      ) as last_sync_at,
      m.created_at
    from public.merchants m
    left join public.subscriptions s on s.merchant_id = m.id
    where coalesce(trim(p_search), '') = ''
       or m.business_name ilike '%'||p_search||'%'
       or coalesce(m.contact_name, '') ilike '%'||p_search||'%'
       or coalesce(m.phone, '') ilike '%'||p_search||'%'
       or m.code ilike '%'||p_search||'%'
  ) r;
  return v_rows;
end;
$$;
