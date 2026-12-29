-- Writer snapshots must disappear immediately when their sequence is obsolete.
begin;
select plan(10);

do $$
declare
  m uuid := gen_random_uuid();
  b uuid := gen_random_uuid();
  w uuid := gen_random_uuid();
  d uuid := gen_random_uuid();
  o uuid := gen_random_uuid();
  totals jsonb := '{"sales":"123","count":"1","collections":"20","expenses":"2","receivables":"103","payables":"4","cash":"18","shifts":"1"}';
begin
  insert into public.merchants(id,code,business_name,business_preset) values(m,'MER-PULSE','Pulse','general_trade');
  insert into public.branches(id,merchant_id,code,name,business_time_zone) values(b,m,'B1','One','Africa/Cairo');
  insert into public.writer_identities(id,merchant_id,branch_id) values(w,m,b);
  insert into public.devices(id,merchant_id,branch_id,fingerprint,device_name,platform,writer_id,role,status)
    values (d,m,b,'writer-pulse','Till','windows',w,'writer','active'),
           (o,m,b,'owner-pulse','Owner','android',null,'owner','active');
  insert into sync.writer_epochs(merchant_id,device_id,branch_id,epoch) values(m,d,b,1);
  perform set_config('audit.pulse_merchant',m::text,true);
  perform set_config('audit.pulse_owner',o::text,true);
  perform set_config('audit.pulse_branch',b::text,true);
  perform set_config('audit.pulse_device',d::text,true);
  perform set_config('audit.pulse_data',totals::text,true);
end;
$$;
select ok(has_schema_privilege('service_role','owner','usage'), 'gateway can reach owner RPCs');
select ok(has_schema_privilege('service_role','admin','usage'), 'gateway can reach operator RPCs');
select ok(has_schema_privilege('service_role','sync','usage'), 'gateway can reach sync RPCs');
select ok(not exists (
  select 1 from (values ('anon'),('authenticated')) r(role_name)
  cross join (values ('owner'),('admin'),('sync')) s(schema_name)
  where has_schema_privilege(r.role_name,s.schema_name,'usage')
), 'client roles have no direct schema access to gateway RPCs');
set local role service_role;
select ok(owner.publish_branch_totals(current_setting('audit.pulse_merchant')::uuid,
  current_setting('audit.pulse_branch')::uuid,current_setting('audit.pulse_device')::uuid,1,0,
  (now() at time zone 'Africa/Cairo')::date,current_setting('audit.pulse_data')::jsonb),
  'gateway publishes a snapshot using the service role');
select is(owner.get_pulse_with_totals(current_setting('audit.pulse_merchant')::uuid,
  current_setting('audit.pulse_owner')::uuid) #>> '{branches,0,totals,sales}', '123', 'owner receives exact acknowledged totals');
select throws_ok($$select owner.publish_branch_totals(current_setting('audit.pulse_merchant')::uuid,
  current_setting('audit.pulse_branch')::uuid,current_setting('audit.pulse_owner')::uuid,1,0,
  (now() at time zone 'Africa/Cairo')::date,current_setting('audit.pulse_data')::jsonb)$$,
  'P0001','snapshot writer, business date or sequence mismatch','owner cannot publish');
select throws_ok($$select owner.publish_branch_totals(current_setting('audit.pulse_merchant')::uuid,
  current_setting('audit.pulse_branch')::uuid,current_setting('audit.pulse_device')::uuid,1,1,
  (now() at time zone 'Africa/Cairo')::date,current_setting('audit.pulse_data')::jsonb)$$,
  'P0001','snapshot writer, business date or sequence mismatch','unacknowledged sequence cannot publish');
reset role;
insert into sync.device_sequences(merchant_id,branch_id,device_id,writer_epoch,last_sequence)
values(current_setting('audit.pulse_merchant')::uuid,current_setting('audit.pulse_branch')::uuid,
       current_setting('audit.pulse_device')::uuid,1,1);
select ok((owner.get_pulse_with_totals(current_setting('audit.pulse_merchant')::uuid,
  current_setting('audit.pulse_owner')::uuid) #>> '{branches,0,totals}') is null, 'later posting invalidates old financial data');
select ok(not has_function_privilege('authenticated','owner.publish_branch_totals(uuid,uuid,uuid,integer,bigint,date,jsonb)','EXECUTE'),
  'authenticated clients cannot publish through RPC directly');
select * from finish();
rollback;
