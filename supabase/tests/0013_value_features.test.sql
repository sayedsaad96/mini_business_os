begin;
select plan(13);
create temp table vf as select admin.provision_merchant('op','vf','{"business_name":"Scope","phone":"012","trial_days":30}') x;
create temp view scope_vf as select (x->>'merchant_id')::uuid m,(x->>'branch_id')::uuid b from vf;
create temp table code_vf as select public.admin_issue_activation_code('op',m,b)->>'code' code from scope_vf;
select public.redeem_activation_code_v2(code,'counter','value-0013','windows') from code_vf;
create temp view dev_vf as select id d,merchant_id m,branch_id b from public.devices where fingerprint='value-0013';
select is((select public.get_device_licence(d)->'value_features' from dev_vf),'[]'::jsonb,'old plans opt out');
select admin.save_plan(null,'op','super_admin','{"plan_code":"pilot","currency":"EGP","period_days":30,"amount_minor":10000,"max_branches":2,"max_devices":3,"features":["lost_sales","other"]}');
select admin.transition_subscription(null,'op','super_admin',m,'change_plan',null,null,null,'pilot') from dev_vf;
select is((select public.get_device_licence(d)->'value_features' from dev_vf),'["lost_sales"]'::jsonb,'known signed features only');
insert into admin.feature_flags(flag_key,scope_type,scope_value,enabled)
  select 'replacement_cost','branch',b::text,true from dev_vf;
select is((select public.get_device_licence(d)->'value_features' from dev_vf),'["lost_sales"]'::jsonb,'rollout cannot grant unpaid features');
update private.plans set features='["lost_sales","purchase_planner","replacement_cost"]' where plan_code='pilot';
select is((select public.get_device_licence(d)->'value_features' from dev_vf),'["lost_sales","purchase_planner","replacement_cost"]'::jsonb,'planner requires both sources');
insert into admin.feature_flags(flag_key,scope_type,scope_value,enabled)
  select 'lost_sales','branch',b::text,false from dev_vf;
select is((select public.get_device_licence(d)->'value_features' from dev_vf),'["replacement_cost"]'::jsonb,'disabled dependency revokes planner');
update admin.feature_flags set enabled=true where flag_key='lost_sales' and scope_value=(select b::text from dev_vf);
create temp view demand as select dev_vf.*,(now() at time zone 'Africa/Cairo')::date today,
  '{"sales":"0","count":"0","collections":"0","expenses":"0","receivables":"0","payables":"0","cash":"0","shifts":"0","demand_requests":"3","demand_recovered_minor":"15000","demand_available":"1","phone":"private"}'::jsonb totals from dev_vf;
select lives_ok($$select owner.publish_branch_totals(m,b,d,1,0,today,totals) from demand$$,'summary accepted');
select is((select totals->>'demand_recovered_minor' from owner.branch_financial_snapshots where device_id=(select d from demand)),'15000','confirmed totals only');
select ok(not (select totals ? 'phone' from owner.branch_financial_snapshots where device_id=(select d from demand)),'no customer data');
select throws_ok($$select owner.publish_branch_totals(m,b,d,2,0,today,totals) from demand$$,'snapshot writer, business date or sequence mismatch','old epoch rejected');
select throws_ok($$select owner.publish_branch_totals(m,gen_random_uuid(),d,1,0,today,totals) from demand$$,'snapshot writer, business date or sequence mismatch','other branch denied');
select admin.transition_subscription(null,'op','super_admin',m,'suspend','hold') from dev_vf;
select is((select public.get_device_licence(d)->'value_features' from dev_vf),'[]'::jsonb,'suspended denied');
select owner.publish_branch_totals(m,b,d,1,0,today,totals) from demand;
select ok(not (select totals ? 'demand_requests' from owner.branch_financial_snapshots where device_id=(select d from demand)),'no unlicensed counters');
select ok(not has_function_privilege('authenticated','private.value_features(uuid,uuid)','execute'),'server only');
select * from finish();
rollback;
