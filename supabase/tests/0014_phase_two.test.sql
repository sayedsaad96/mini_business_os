begin;
select plan(10);
create temp table org as select admin.provision_merchant('op','phase_b','{"business_name":"Phase B","phone":"011","trial_days":30}') x;
create temp view phase_b as select (x->>'merchant_id')::uuid m,(x->>'branch_id')::uuid b from org;
create temp table issued_b as select public.admin_issue_activation_code('op',m,b)->>'code' code from phase_b;
select public.redeem_activation_code_v2(code,'counter','value-0014','windows') from issued_b;
insert into public.devices(merchant_id,branch_id,fingerprint,device_name,platform,writer_id,role,status)
select m,b,'phase-b-owner','owner','android',null,'owner','active' from phase_b;
create temp view running_b as select m,b, d.id writer, o.id viewer,
 (now() at time zone 'Africa/Cairo')::date today,
 '{"sales":"120000","count":"1","collections":"30000","expenses":"12","receivables":"0","payables":"0","cash":"0","shifts":"0","digest_variance":"-150","digest_profit":"3400","customer":"private"}'::jsonb totals
 from phase_b join public.devices d on d.merchant_id=m and d.role='writer' join public.devices o on o.merchant_id=m and o.role='owner';
select admin.save_plan(null,'op','super_admin','{"plan_code":"phase_b","currency":"EGP","period_days":30,"amount_minor":10000,"max_branches":2,"max_devices":3,"features":["opportunities","owner_digest","slow_stock","purchase_planner"]}');
select admin.transition_subscription(null,'op','super_admin',m,'change_plan',null,null,null,'phase_b') from phase_b;
select is((select public.get_device_licence(writer)->'value_features' from running_b),'["opportunities","owner_digest","slow_stock"]'::jsonb,'phase B keys without accidental planner activation');
select ok((select (public.get_device_licence(viewer)->'value_features') ? 'owner_digest' from running_b),'the paired owner receives the digest entitlement');
select owner.publish_branch_totals(m,b,writer,1,0,today,totals) from running_b;
create temp view read_b as select owner.get_pulse_with_totals(m,viewer)->'branches'->0 x,today from running_b;
select is((select x->>'business_date' from read_b),(select today::text from read_b),'original branch date included');
select is((select x->'totals'->>'digest_variance' from read_b),'-150','signed closed shift variance');
select is((select x->'totals'->>'digest_profit' from read_b),'3400','profit if known');
select ok((select not (x->'totals' ? 'customer') from read_b),'no nonaggregate data');
insert into admin.feature_flags(flag_key,scope_type,scope_value,enabled) select 'owner_digest','branch',b::text,false from running_b;
select ok((select not ((public.get_device_licence(viewer)->'value_features') ? 'owner_digest') from running_b),'the paired owner loses the disabled entitlement');
select ok((select not (x->'totals' ? 'digest_profit') from read_b),'existing snapshot restricted after disable');
select owner.publish_branch_totals(m,b,writer,1,0,today,totals) from running_b;
select ok((select not (totals ? 'digest_variance') from owner.branch_financial_snapshots where device_id=(select writer from running_b)),'unlicensed device cannot publish new optional data');
select is((select x->'totals'->>'sales' from read_b),'120000','ordinary branch totals preserved');
select * from finish();
rollback;
