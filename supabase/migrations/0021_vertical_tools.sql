-- Only signed plan entitlements can grant access. Rollout overrides may revoke it.
create or replace function private.value_features(p_merchant uuid,p_branch uuid)
returns jsonb language sql stable security definer set search_path='' as $$
  with grants as (
    select f.key from public.subscriptions s join private.plans p using(plan_code)
    cross join lateral jsonb_array_elements_text(p.features) f(key)
    where s.merchant_id=p_merchant and f.key in ('lost_sales','replacement_cost','purchase_planner','opportunities','owner_digest','slow_stock','collections','review_alerts','vertical_tools')
      and admin.resolve_feature_flags(p_merchant,p_branch)->f.key = 'true'::jsonb
  )
  select coalesce(jsonb_agg(distinct key order by key),'[]'::jsonb) from grants
    where key<>'purchase_planner' or (select count(distinct key) from grants where key in ('lost_sales','replacement_cost'))=2;
$$;
revoke execute on function private.value_features(uuid,uuid) from public,anon,authenticated;
