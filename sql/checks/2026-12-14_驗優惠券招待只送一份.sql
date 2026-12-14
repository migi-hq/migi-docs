/* ============================================================
   2026-12-14 · 驗：招待只送一份、指定商品券自動用、好處說明（整筆回滾，什麼都不留）
   要先跑 sql/pending/2026-12-14_優惠券好處說明與招待只送一份.sql。
   樣本自己造：測試03、兩樣飲料（90、50）＋一份主食（80）＋暢打、六張券。
   ============================================================ */
do $$
declare
  v_msg text := ''; v_m uuid; v_org uuid;
  p_a uuid; p_b uuid; p_c uuid; p_day uuid;
  c_drk uuid; c_fnb uuid; c_item uuid; c_bday uuid; c_pct uuid; c_gen uuid;
  m_drk uuid; m_item uuid; m_bday uuid; m_pct uuid;
  j jsonb; n bigint; ids uuid[]; t text;
begin
  begin
    select id, org_id into v_m, v_org from members where phone = '0910000003' and is_test and deleted_at is null;
    if v_m is null then raise exception '找不到測試03'; end if;
    update members set tier_override = 'bubble_tea' where id = v_m;   -- 檯費不打折，算式單純
    update member_coupons set status = 'used', used_at = now() where member_id = v_m and status = 'active';
    select id into p_day from products where org_id = v_org and sku = 'SVC-TBL-DAY' and deleted_at is null;

    insert into products (org_id, sku, name, category, subcategory, revenue_type, unit_price)
      values (v_org, 'FNB-DRK-ZZT1', '測試貴飲料', 'fnb', 'DRK', 'fnb', 90) returning id into p_a;
    insert into products (org_id, sku, name, category, subcategory, revenue_type, unit_price)
      values (v_org, 'FNB-DRK-ZZT2', '測試便宜飲料', 'fnb', 'DRK', 'fnb', 50) returning id into p_b;
    insert into products (org_id, sku, name, category, subcategory, revenue_type, unit_price)
      values (v_org, 'FNB-MEAL-ZZT3', '測試主食', 'fnb', 'MEAL', 'fnb', 80) returning id into p_c;

    insert into coupons (org_id, name, kind, discount_type) values (v_org, '測飲料', 'fnb', 'free') returning id into c_drk;
    insert into coupons (org_id, name, kind, discount_type) values (v_org, '測餐飲', 'fnb', 'free') returning id into c_fnb;
    insert into coupons (org_id, name, kind, discount_type, free_product_id) values (v_org, '測主食', 'generic', 'free', p_c) returning id into c_item;
    insert into coupons (org_id, name, kind, discount_type, free_product_id) values (v_org, '測生日', 'birthday', 'free', p_day) returning id into c_bday;
    insert into coupons (org_id, name, kind, discount_type, discount_value, min_spend, max_discount) values (v_org, '測85折', 'fnb', 'percent', 15, 200, 100) returning id into c_pct;
    insert into coupons (org_id, name, kind, discount_type, discount_value) values (v_org, '測全品項', 'generic', 'fixed', 100) returning id into c_gen;
    insert into coupon_scopes (org_id, coupon_id, scope_type, scope_value) values
      (v_org, c_drk, 'subcategory', 'DRK'), (v_org, c_fnb, 'revenue_type', 'fnb'), (v_org, c_pct, 'revenue_type', 'fnb');
    insert into member_coupons (org_id, member_id, coupon_id, expires_at) values (v_org, v_m, c_drk,  now() + interval '9 days') returning id into m_drk;
    insert into member_coupons (org_id, member_id, coupon_id, expires_at) values (v_org, v_m, c_item, now() + interval '9 days') returning id into m_item;
    insert into member_coupons (org_id, member_id, coupon_id, expires_at) values (v_org, v_m, c_bday, now() + interval '9 days') returning id into m_bday;
    insert into member_coupons (org_id, member_id, coupon_id, expires_at) values (v_org, v_m, c_pct,  now() + interval '9 days') returning id into m_pct;

    -- ⓐ 貴的 1 杯、便宜的 3 杯，一張飲料券 ⇒ 只免 90
    j := jsonb_build_array(jsonb_build_object('product_id', p_b, 'qty', 3), jsonb_build_object('product_id', p_a, 'qty', 1));
    n := (public._cart_pricing(v_org, v_m, j, array[m_drk], 0) ->> 'coupon_discount')::bigint;
    v_msg := case when n = 90 then '✅ ⓐ 4 杯飲料一張招待券：只免最貴的那一杯 90' else '🔴 ⓐ 免了 ' || coalesce(n::text, 'null') || '（期望 90）' end;

    -- ⓑ 同一樣 3 份 ⇒ 只免 1 份
    j := jsonb_build_array(jsonb_build_object('product_id', p_c, 'qty', 3));
    n := (public._cart_pricing(v_org, v_m, j, array[m_item], 0) ->> 'coupon_discount')::bigint;
    v_msg := v_msg || E'\n' || case when n = 80 then '✅ ⓑ 同一樣點 3 份：只免 1 份 80' else '🔴 ⓑ 免了 ' || coalesce(n::text, 'null') || '（期望 80）' end;

    -- ⓒ 正對照：打折的券不受影響（3 份 240 的 15% ＝ 36）
    n := (public._cart_pricing(v_org, v_m, j, array[m_pct], 0) ->> 'coupon_discount')::bigint;
    v_msg := v_msg || E'\n' || case when n = 36 then '✅ ⓒ 85 折照樣折全部 3 份（36）' else '🔴 ⓒ 折了 ' || coalesce(n::text, 'null') || '（期望 36）' end;

    -- ⓓ 自動挑券：主食券、飲料券、生日券都自動用；折掉 80＋90＋300
    j := jsonb_build_array(jsonb_build_object('product_id', p_c, 'qty', 2), jsonb_build_object('product_id', p_a, 'qty', 1),
                           jsonb_build_object('product_id', p_day, 'qty', 1));
    ids := array(select jsonb_array_elements_text(public._auto_coupons(v_org, v_m, j, 0) -> 'ids')::uuid);
    n := (public._cart_pricing(v_org, v_m, j, ids, 0) ->> 'coupon_discount')::bigint;
    v_msg := v_msg || E'\n' || case when ids @> array[m_item, m_drk, m_bday] and cardinality(ids) = 3 and n = 470
      then '✅ ⓓ 主食券、飲料券、生日券一起自動用，共折 470'
      else '🔴 ⓓ 用了 ' || cardinality(ids) || ' 張、折 ' || coalesce(n::text, 'null') || '（期望 3 張 470）' end;

    -- ⓔ 說明的字
    t := concat_ws('｜', public._coupon_benefit(c_drk), public._coupon_benefit(c_fnb), public._coupon_benefit(c_item),
                         public._coupon_benefit(c_bday), public._coupon_benefit(c_pct), public._coupon_benefit(c_gen));
    v_msg := v_msg || E'\n' || case when t = '飲料免費招待 1 杯｜餐飲免費招待 1 份｜測試主食免費招待 1 份｜當日暢打不限時數｜餐飲 85 折，滿 $200 可用，最多折 $100｜全品項折 $100'
      then '✅ ⓔ 說明：' else '🔴 ⓔ 說明跟預期不同：' end || coalesce(t, 'null');

    raise exception 'migi_rollback';
  exception when others then
    if sqlerrm = 'migi_rollback' then perform set_config('migi.t', v_msg, true);
    else perform set_config('migi.t', coalesce(v_msg, '') || E'\n🔴 中途出錯：' || sqlerrm, true);
    end if;
  end;
end $$;

select coalesce(nullif(current_setting('migi.t', true), ''), '🔴 沒有訊息') as "驗證";
