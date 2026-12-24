-- 優惠券可以限定哪幾間店用（2026-12-24 使用者：「先補」；📄 docs/07-營運商業/加盟拆帳規則.md）
--
--   coupons.store_ids   只能在這幾間店用；null ＝ 全部門市都能用
--   擋在哪              _cart_pricing（計價核心）。POS 報價、系統自動挑券、實際結帳都叫它 ⇒ 三個地方一起擋，畫面與實收一樣
--                       不是這間店的券：POS 彈窗反灰並寫「只能在哪裡使用」，自動挑券跳過
--   成本算門市的券      一定要選哪幾間店能用 —— 不選的話，客人拿到別間店用，會變成收券的店替發券的店付錢
--   已經發出去的券      不能再改門市（同折扣內容）；停用這張、另建一張
--   客人看得到          好處說明後面自動加「，限 ○○店」（_coupon_benefit 一份，App、POS、後台共用）
--
--   五支函式多一個參數（都有預設值），還沒更新的舊 POS、舊後台照樣能用。
--   現有 5 張測試券不動（全部門市）。

alter table public.coupons add column if not exists store_ids uuid[];
alter table public.coupons drop constraint if exists coupons_store_ids_chk;
alter table public.coupons add constraint coupons_store_ids_chk check (store_ids is null or cardinality(store_ids) > 0);
comment on column public.coupons.store_ids is '只能在這幾間店用；null ＝ 全部門市。發出去之後不能改';

create or replace function public._coupon_store_label(p_coupon_id uuid)
returns text language sql stable security definer set search_path to 'public' as $function$
  -- 「限 MAYU 高雄自由店」；四間以上只寫幾間；全部門市都能用 ⇒ null
  select case when c.store_ids is null then null
              when cardinality(c.store_ids) > 3 then '限 ' || cardinality(c.store_ids) || ' 間門市'
              else '限 ' || (select string_agg(s.name, '、' order by s.name) from stores s where s.id = any(c.store_ids)) end
    from coupons c where c.id = p_coupon_id;
$function$;

create or replace function pg_temp.swap(p_def text, p_old text, p_new text) returns text language plpgsql as $f$
begin
  if (length(p_def) - length(replace(p_def, p_old, ''))) / length(p_old) <> 1 then
    raise exception '要換的那一句不是剛好出現一次：%', left(p_old, 80);
  end if;
  return replace(p_def, p_old, p_new);
end $f$;

do $$
declare d text; a text; q text;
begin
  if to_regprocedure('public._cart_pricing(uuid,uuid,jsonb,uuid[],bigint)') is not null then
    -- 計價核心
    d := pg_get_functiondef('public._cart_pricing(uuid,uuid,jsonb,uuid[],bigint)'::regprocedure);
    d := pg_temp.swap(d, 'p_advisor_cut bigint DEFAULT 0)', 'p_advisor_cut bigint DEFAULT 0, p_store_id uuid DEFAULT NULL::uuid)');
    d := pg_temp.swap(d, 'select c.name as c_name, mc.used_at, mc.status, mc.expires_at, mc.valid_from', 'select c.id as coupon_id, c.store_ids, c.name as c_name, mc.used_at, mc.status, mc.expires_at, mc.valid_from');
    d := pg_temp.swap(d, '      if cp.valid_from is not null and cp.valid_from > now() then',
      '      -- 2026-12-24：限定門市的券。不知道是哪間店也擋（寧可不給用，不要算錯是誰的成本）
      if cp.store_ids is not null and (p_store_id is null or not (p_store_id = any(cp.store_ids))) then
        raise exception ''券 % 只能在 % 使用'', cp.c_name,
          coalesce((select string_agg(s.name, ''、'' order by s.name) from stores s where s.id = any(cp.store_ids)), ''指定的門市'');
      end if;
      if cp.valid_from is not null and cp.valid_from > now() then');
    -- 自動挑券
    a := pg_get_functiondef('public._auto_coupons(uuid,uuid,jsonb,bigint)'::regprocedure);
    a := pg_temp.swap(a, 'p_advisor_cut bigint DEFAULT 0)', 'p_advisor_cut bigint DEFAULT 0, p_store_id uuid DEFAULT NULL::uuid)');
    a := pg_temp.swap(a, 'p_items, null, p_advisor_cut)', 'p_items, null, p_advisor_cut, p_store_id)');
    a := pg_temp.swap(a, 'v_ids || c.id, p_advisor_cut)', 'v_ids || c.id, p_advisor_cut, p_store_id)');
    -- POS 報價：有桌次就用那一場的門市，快速結帳用 POS 送來的
    q := pg_get_functiondef('public.pos_quote_tx(uuid,uuid,text,uuid[],jsonb,uuid[],uuid[],boolean)'::regprocedure);
    q := pg_temp.swap(q, 'p_auto_coupons boolean DEFAULT false)', 'p_auto_coupons boolean DEFAULT false, p_store_id uuid DEFAULT NULL::uuid)');
    q := pg_temp.swap(q, 'select id, org_id, status into v_s from table_sessions', 'select id, org_id, status, store_id into v_s from table_sessions');
    q := pg_temp.swap(q, '    if exists (select 1 from session_players', '    p_store_id := v_s.store_id;
    if exists (select 1 from session_players');
    q := pg_temp.swap(q, 'v_items, null, v_adv_cut)', 'v_items, null, v_adv_cut, p_store_id)');
    q := pg_temp.swap(q, 'array[oc.id], v_adv_cut)', 'array[oc.id], v_adv_cut, p_store_id)');
    q := pg_temp.swap(q, 'v_items, v_adv_cut)', 'v_items, v_adv_cut, p_store_id)');
    q := pg_temp.swap(q, 'v_ids, v_adv_cut)', 'v_ids, v_adv_cut, p_store_id)');

    drop function public.pos_quote_tx(uuid, uuid, text, uuid[], jsonb, uuid[], uuid[], boolean);
    drop function public._auto_coupons(uuid, uuid, jsonb, bigint);
    drop function public._cart_pricing(uuid, uuid, jsonb, uuid[], bigint);
    execute d; execute a; execute q;
    -- 實際結帳
    execute pg_temp.swap(pg_get_functiondef('public.checkout_tx(uuid,uuid,jsonb,uuid[],bigint,jsonb,text,uuid,jsonb)'::regprocedure),
      'coalesce((p_advisor ->> ''cut'')::bigint, 0));', 'coalesce((p_advisor ->> ''cut'')::bigint, 0), p_store_id);');
  end if;

  d := pg_get_functiondef('public._coupon_benefit(uuid)'::regprocedure);
  if d not like '%_coupon_store_label%' then
    execute pg_temp.swap(d, '''，最多折 $'' || c.max_discount::text else '''' end', '''，最多折 $'' || c.max_discount::text else '''' end
  || coalesce(''，'' || public._coupon_store_label(c.id), '''')');
  end if;

  d := pg_get_functiondef('public.admin_list_coupons_tx()'::regprocedure);
  if d not like '%store_ids%' then
    execute pg_temp.swap(d, '''cost_bearer'', c.cost_bearer,', '''cost_bearer'', c.cost_bearer, ''store_ids'', c.store_ids, ''store_label'', public._coupon_store_label(c.id),');
  end if;

  if to_regprocedure('public.admin_upsert_coupon_tx(uuid,text,text,numeric,uuid,jsonb,numeric,numeric,integer,date,text)') is not null then
    d := pg_get_functiondef('public.admin_upsert_coupon_tx(uuid,text,text,numeric,uuid,jsonb,numeric,numeric,integer,date,text)'::regprocedure);
    d := pg_temp.swap(d, 'p_cost_bearer text)', 'p_cost_bearer text, p_store_ids uuid[] DEFAULT NULL::uuid[])');
    d := pg_temp.swap(d, 'v_bday boolean := false;', 'v_stores uuid[]; v_bday boolean := false;');
    d := pg_temp.swap(d, '  -- 分類由內容推：生日券 → birthday', '  -- 2026-12-24 限定門市：去掉重複、照固定順序排，才能跟舊的比對；空的 ＝ 全部門市
  v_stores := nullif(array(select distinct x from unnest(p_store_ids) x where x is not null order by x), ''{}''::uuid[]);
  if v_stores is not null and (select count(*) from stores st where st.id = any(v_stores) and st.org_id = v_org and st.deleted_at is null and not st.is_virtual) <> cardinality(v_stores) then
    return jsonb_build_object(''ok'', false, ''reason'', ''bad_store'', ''message'', ''選的門市裡有找不到的，請重新選一次'');
  end if;
  if p_cost_bearer = ''store'' and v_stores is null
     and not exists (select 1 from coupons o where o.id = p_id and o.cost_bearer = ''store'' and o.store_ids is null
                        and exists (select 1 from member_coupons mc where mc.coupon_id = o.id)) then
    return jsonb_build_object(''ok'', false, ''reason'', ''need_store'', ''message'', ''成本算門市的券，要選哪幾間店能用；全部門市都能用的券，成本要算總部'');
  end if;

  -- 分類由內容推：生日券 → birthday');
    d := pg_temp.swap(d, 'valid_days, valid_until, cost_bearer, created_by, updated_by)', 'valid_days, valid_until, cost_bearer, store_ids, created_by, updated_by)');
    d := pg_temp.swap(d, 'p_valid_until, p_cost_bearer, v_staff, v_staff)', 'p_valid_until, p_cost_bearer, v_stores, v_staff, v_staff)');
    d := pg_temp.swap(d, 'or v_old.max_discount is distinct from p_max_discount', 'or v_old.max_discount is distinct from p_max_discount
      or v_old.store_ids is distinct from v_stores');
    d := pg_temp.swap(d, 'cost_bearer = p_cost_bearer, updated_by = v_staff', 'cost_bearer = p_cost_bearer, store_ids = v_stores, updated_by = v_staff');
    d := pg_temp.swap(d, '不能再改折扣內容（', '不能再改折扣內容與可用門市（');
    drop function public.admin_upsert_coupon_tx(uuid, text, text, numeric, uuid, jsonb, numeric, numeric, integer, date, text);
    execute d;
  end if;
end $$;

grant execute on function public.pos_quote_tx(uuid, uuid, text, uuid[], jsonb, uuid[], uuid[], boolean, uuid) to authenticated;
grant execute on function public.admin_upsert_coupon_tx(uuid, text, text, numeric, uuid, jsonb, numeric, numeric, integer, date, text, uuid[]) to authenticated;

-- ── 行為測試：真的建券、發券、報價、結帳；做完整段回滾 ───────────────────────
do $$
declare
  v_own uuid; v_org uuid; v_m uuid; v_s1 uuid; v_s2 uuid; v_pid uuid; v_price bigint;
  v_c uuid; v_c2 uuid; v_mc uuid; v_mc2 uuid; v_items jsonb; v_j jsonb; v_err text; v_msg text := ''; ok boolean;
  v_fnb jsonb := '[{"type":"revenue_type","value":"fnb"}]'::jsonb;
begin
  ok := (public.admin_upsert_coupon_tx(null, 'x', 'fixed', 10, null, v_fnb, null, null, 30, null, 'hq', null) ->> 'reason') = 'forbidden';
  v_msg := v_msg || case when ok then '✅' else '🔴' end || ' ⓐ 沒登入的人不能建券' || E'\n';

  select auth_uid, org_id into v_own, v_org from staff where role = 'owner' and auth_uid is not null and deleted_at is null limit 1;
  select id into v_s1 from stores where org_id = v_org and code = 'S01';
  select id into v_s2 from stores where org_id = v_org and code <> 'S01' and not is_virtual and deleted_at is null order by code limit 1;
  select m.id into v_m from members m join wallets w on w.member_id = m.id
   where m.org_id = v_org and m.is_test and m.deleted_at is null
     and not exists (select 1 from member_coupons mc where mc.member_id = m.id and mc.used_at is null) order by m.created_at limit 1;
  if v_m is null then
    select m.id into v_m from members m join wallets w on w.member_id = m.id where m.org_id = v_org and m.is_test and m.deleted_at is null order by m.created_at limit 1;
  end if;
  select id, unit_price into v_pid, v_price from products
   where org_id = v_org and revenue_type = 'fnb' and discountable and is_active and deleted_at is null and unit_price >= 30 order by sku limit 1;
  if v_own is null or v_s1 is null or v_s2 is null or v_m is null or v_pid is null then
    v_msg := v_msg || '⚪ 找不到執行長身分、兩間門市、測試帳號或餐飲商品，後面測不了';
  else
    perform set_config('request.jwt.claims', jsonb_build_object('sub', v_own, 'role', 'authenticated')::text, true);
    begin
      -- 測試帳號身上原本的券先當作用過，才不會干擾自動挑券（整段會回滾）
      update member_coupons set status = 'used', used_at = now() where member_id = v_m and used_at is null;
      v_items := jsonb_build_array(jsonb_build_object('product_id', v_pid, 'qty', 1));

      -- ⓑ 成本算門市卻沒選店、選到不存在的店：擋下
      ok := (public.admin_upsert_coupon_tx(null, '限店測試', 'fixed', 10, null, v_fnb, null, null, 30, null, 'store', null) ->> 'reason') = 'need_store'
        and (public.admin_upsert_coupon_tx(null, '限店測試', 'fixed', 10, null, v_fnb, null, null, 30, null, 'store', array[gen_random_uuid()]) ->> 'reason') = 'bad_store';
      v_msg := v_msg || case when ok then '✅' else '🔴' end || ' ⓑ 成本算門市卻沒選店、選到不存在的店都擋下' || E'\n';

      -- ⓒ 建一張只限自由店的、一張全部門市的，各發一張
      v_j := public.admin_upsert_coupon_tx(null, '限店測試', 'fixed', 10, null, v_fnb, null, null, 30, null, 'store', array[v_s1, v_s1]);
      v_c := (v_j ->> 'id')::uuid;
      v_c2 := (public.admin_upsert_coupon_tx(null, '全店測試', 'fixed', 5, null, v_fnb, null, null, 30, null, 'hq', null) ->> 'id')::uuid;
      ok := (select store_ids = array[v_s1] and cost_bearer = 'store' from coupons where id = v_c) and (select store_ids is null from coupons where id = v_c2);
      ok := ok and (public.admin_grant_coupon_tx(v_c, array[v_m], 1, '測試') ->> 'ok')::boolean and (public.admin_grant_coupon_tx(v_c2, array[v_m], 1, '測試') ->> 'ok')::boolean;
      select id into v_mc from member_coupons where coupon_id = v_c and member_id = v_m;
      select id into v_mc2 from member_coupons where coupon_id = v_c2 and member_id = v_m;
      ok := ok and public._coupon_benefit(v_c) like '%，限 %' and public._coupon_benefit(v_c2) not like '%，限 %'
        and exists (select 1 from jsonb_array_elements(public.admin_list_coupons_tx() -> 'rows') r where r ->> 'id' = v_c::text and r -> 'store_ids' = jsonb_build_array(v_s1));
      v_msg := v_msg || case when ok then '✅' else '🔴' end || ' ⓒ 建券發券成功，客人看到的說明：「' || coalesce(public._coupon_benefit(v_c), '') || '」' || E'\n';

      -- ⓓ 快速結帳報價：在自由店自動用限店那張；在別間店不能用並寫原因，自動改用全店那張
      v_j := public.pos_quote_tx(null, v_m, 'opener', null, v_items, null, null, true, v_s1);
      ok := (v_j ->> 'ok')::boolean and v_j -> 'applied_coupon_ids' = jsonb_build_array(v_mc) and (v_j ->> 'payable')::bigint = v_price - 10;
      v_j := public.pos_quote_tx(null, v_m, 'opener', null, v_items, null, null, true, v_s2);
      ok := ok and (v_j ->> 'ok')::boolean and v_j -> 'applied_coupon_ids' = jsonb_build_array(v_mc2) and (v_j ->> 'payable')::bigint = v_price - 5;
      select o ->> 'message' into v_err from jsonb_array_elements(v_j -> 'coupon_options') o where o ->> 'member_coupon_id' = v_mc::text and not (o ->> 'ok')::boolean;
      ok := ok and v_err like '%只能在%使用%';
      v_msg := v_msg || case when ok then '✅' else '🔴' end || ' ⓓ 報價：自由店能用，別間店反灰：「' || coalesce(v_err, '（沒有原因）') || '」' || E'\n';

      -- ⓔ 沒送門市的舊 POS：限店那張不給用，全店那張照常
      v_j := public.pos_quote_tx(null, v_m, 'opener', null, v_items, null, null, true);
      ok := (v_j ->> 'ok')::boolean and v_j -> 'applied_coupon_ids' = jsonb_build_array(v_mc2);
      v_msg := v_msg || case when ok then '✅' else '🔴' end || ' ⓔ 還沒更新的舊 POS 照樣能報價，只是不會用到限店的券' || E'\n';

      -- ⓕ 實際結帳：在別間店擋下、券還在
      v_err := '（沒有擋）';
      begin
        perform public.checkout_tx(v_m, v_s2, v_items, array[v_mc], 0, jsonb_build_array(jsonb_build_object('method', 'credit_card', 'amount', v_price - 10)), 'cpstore-1', null);
      exception when others then v_err := sqlerrm;
      end;
      ok := v_err like '%只能在%使用%' and (select used_at is null from member_coupons where id = v_mc);
      v_msg := v_msg || case when ok then '✅' else '🔴' end || ' ⓕ 在別間店結帳擋下，券沒有被用掉' || E'\n';

      -- ⓖ 在自由店結帳成功，記下成本算門市、折 10 元
      v_j := public.checkout_tx(v_m, v_s1, v_items, array[v_mc], 0, jsonb_build_array(jsonb_build_object('method', 'credit_card', 'amount', v_price - 10)), 'cpstore-2', null);
      ok := (v_j ->> 'payable')::bigint = v_price - 10
        and (select used_at is not null and cost_bearer = 'store' and discounted_amount = 10 from member_coupons where id = v_mc);
      v_msg := v_msg || case when ok then '✅' else '🔴' end || ' ⓖ 在自由店結帳成功，記下成本算門市、折 10 元' || E'\n';

      -- ⓗ 發出去之後不能改門市，改名字可以
      ok := (public.admin_upsert_coupon_tx(v_c, '限店測試', 'fixed', 10, null, v_fnb, null, null, 30, null, 'store', array[v_s2]) ->> 'reason') = 'issued_locked'
        and (public.admin_upsert_coupon_tx(v_c, '限店測試二', 'fixed', 10, null, v_fnb, null, null, 30, null, 'store', array[v_s1]) ->> 'ok')::boolean;
      v_msg := v_msg || case when ok then '✅' else '🔴' end || ' ⓗ 發出去之後不能改門市，改名字可以' || E'\n';
      raise exception 'migi_rollback';
    exception when others then
      if sqlerrm <> 'migi_rollback' then v_msg := v_msg || '🔴 測到一半出錯：' || sqlerrm; end if;
    end;
    perform set_config('request.jwt.claims', '', true);
  end if;
  perform set_config('migi.coupon_store', v_msg, true);
end $$;

-- 驗證（單一 SELECT）
select '① 改了參數的四支各只有一個版本' as 檢查,
       case when (select count(*) from pg_proc where pronamespace = 'public'::regnamespace and proname in ('_cart_pricing', '_auto_coupons', 'pos_quote_tx', 'admin_upsert_coupon_tx')) = 4 then '✅' else '🔴' end as 結果
union all
select '② 報價與存券：登入的人叫得動、沒登入的叫不動；計價核心前端叫不動',
       case when has_function_privilege('authenticated', 'public.pos_quote_tx(uuid,uuid,text,uuid[],jsonb,uuid[],uuid[],boolean,uuid)', 'execute')
             and has_function_privilege('authenticated', 'public.admin_upsert_coupon_tx(uuid,text,text,numeric,uuid,jsonb,numeric,numeric,integer,date,text,uuid[])', 'execute')
             and not has_function_privilege('anon', 'public.pos_quote_tx(uuid,uuid,text,uuid[],jsonb,uuid[],uuid[],boolean,uuid)', 'execute')
             and not has_function_privilege('anon', 'public.admin_upsert_coupon_tx(uuid,text,text,numeric,uuid,jsonb,numeric,numeric,integer,date,text,uuid[])', 'execute')
             and not has_function_privilege('authenticated', 'public._cart_pricing(uuid,uuid,jsonb,uuid[],bigint,uuid)', 'execute')
             and not has_function_privilege('authenticated', 'public._auto_coupons(uuid,uuid,jsonb,bigint,uuid)', 'execute') then '✅' else '🔴' end
union all
select '③ 實際結帳有把門市交給計價核心',
       case when (select pg_get_functiondef('public.checkout_tx(uuid,uuid,jsonb,uuid[],bigint,jsonb,text,uuid,jsonb)'::regprocedure)) like '%''cut'')::bigint, 0), p_store_id)%' then '✅' else '🔴' end
union all
select '④ 測試資料都回滾了：券 ' || (select count(*) from public.coupons where deleted_at is null) || ' 種、發出 ' || (select count(*) from public.member_coupons) || ' 張、還沒用 '
       || (select count(*) from public.member_coupons where used_at is null) || ' 張、限定門市的 ' || (select count(*) from public.coupons where store_ids is not null),
       case when (select count(*) from public.coupons where name in ('限店測試', '限店測試二', '全店測試')) = 0 and (select count(*) from public.coupons where store_ids is not null) = 0 then '✅' else '🔴' end
union all
select '⑤ 行為測試' || E'\n' || coalesce(nullif(current_setting('migi.coupon_store', true), ''), '🔴 沒有訊息'),
       case when current_setting('migi.coupon_store', true) like '%ⓗ%' and current_setting('migi.coupon_store', true) not like '%🔴%'
             and current_setting('migi.coupon_store', true) not like '%⚪%' then '✅' else '🔴' end;
