/* ============================================================
   驗每月損益：系統／補登／還沒補三種月份、費用照大類加總、系統月跟訂單對得上
   2026-12-04 · 搭配 sql/pending/2026-12-04_每月損益.sql（要先跑那一份）

   🔴 會寫入，但最後一定整個回滾（raise 'migi_rollback'），資料庫不會留下任何一筆。要在 Supabase SQL Editor 跑。
   樣本自己造：用一間「沒有任何訂單」的實體門市、2019 年的日期。直接叫內部函式 _fin_pnl_core，不經過登入身分。
   ============================================================ */
do $$
declare
  v_org   uuid;
  v_store uuid;
  v_msg   text := '';
  v_j     jsonb;
  v_m     jsonb;
  v_big   uuid;
  v_n     bigint;
begin
  select s.id, s.org_id into v_store, v_org from stores s
   where s.deleted_at is null and not coalesce(s.is_virtual, false)
     and not exists (select 1 from orders o where o.store_id = s.id)
     and not exists (select 1 from fin_entries e where e.store_id = s.id)
   order by s.created_at limit 1;
  if v_store is null then
    v_msg := '🔴 找不到沒有訂單也沒有登記的實體門市，整份測不了';
    raise exception 'migi_rollback';
  end if;

  -- 樣本：1 月開店投資（起點）、2 月補登營收、3 月只有費用、4 月什麼都沒有
  insert into fin_entries (org_id, store_id, entry_date, kind, category_code, amount, note) values
    (v_org, v_store, '2019-01-10', 'capex',   'cap_equipment', 500000, '麻將桌'),
    (v_org, v_store, '2019-02-01', 'revenue', 'venue_fee',     80000, null),
    (v_org, v_store, '2019-02-01', 'revenue', 'fnb',           20000, null),
    (v_org, v_store, '2019-03-05', 'expense', 'occ_rent',      60000, '租金'),
    (v_org, v_store, '2019-03-08', 'expense', 'ops_power',      9000, '電費'),
    (v_org, v_store, '2019-03-20', 'expense', 'ops_repair',     1000, '修冷氣');

  v_j := public._fin_pnl_core(v_org, v_store);

  -- ① 起點是開店投資那個月、終點是這個月
  v_msg := v_msg || E'\n' || case when v_j->0->>'month' = '2019-01-01'
                                   and (v_j->(jsonb_array_length(v_j) - 1)->>'month') = to_char(date_trunc('month', (now() at time zone 'Asia/Taipei')::date), 'YYYY-MM-DD')
                                  then '✅' else '🔴' end
        || ' ① 從 ' || coalesce(v_j->0->>'month', '?') || ' 到 ' || coalesce(v_j->(jsonb_array_length(v_j) - 1)->>'month', '?') || '（期望 2019-01-01 到這個月 1 號）';

  -- ② 1 月：只有開店投資 ⇒ 還沒補、營收 null、費用 0（開店投資不算費用）
  v_m := v_j->0;
  v_msg := v_msg || E'\n' || case when v_m->>'src' = 'miss' and v_m->'rev_total' = 'null'::jsonb and (v_m->>'exp_total')::bigint = 0 then '✅' else '🔴' end
        || ' ② 1 月：' || coalesce(v_m->>'src', '?') || '、營收 ' || coalesce(v_m->>'rev_total', 'null') || '、費用 ' || coalesce(v_m->>'exp_total', '?');

  -- ③ 2 月：補登 100,000（檯費 80,000 ＋ 餐飲 20,000）
  v_m := v_j->1;
  v_msg := v_msg || E'\n' || case when v_m->>'src' = 'man' and (v_m->>'rev_total')::bigint = 100000
                                   and (v_m->'rev'->>'venue_fee')::bigint = 80000 and (v_m->'rev'->>'fnb')::bigint = 20000 then '✅' else '🔴' end
        || ' ③ 2 月：' || coalesce(v_m->>'src', '?') || '、營收 ' || coalesce(v_m->>'rev_total', 'null') || '（期望 man、100000）';

  -- ④ 3 月：沒有營收 ⇒ 還沒補；費用 70,000，場地 60,000、營運 10,000（電費 ＋ 修冷氣都在營運）
  v_m := v_j->2;
  v_msg := v_msg || E'\n' || case when v_m->>'src' = 'miss' and (v_m->>'exp_total')::bigint = 70000
                                   and (v_m->'exp'->>'grp_occ')::bigint = 60000 and (v_m->'exp'->>'grp_ops')::bigint = 10000 then '✅' else '🔴' end
        || ' ④ 3 月：' || coalesce(v_m->>'src', '?') || '、費用 ' || coalesce(v_m->>'exp_total', '?') || ' ' || coalesce((v_m->'exp')::text, '');

  -- ⑤ 4 月：兩樣都沒有 ⇒ 還沒補、費用 0（中間空著的月份照樣列出來）
  v_m := v_j->3;
  v_msg := v_msg || E'\n' || case when v_m->>'month' = '2019-04-01' and v_m->>'src' = 'miss' and (v_m->>'exp_total')::bigint = 0 then '✅' else '🔴' end
        || ' ⑤ 4 月：' || coalesce(v_m->>'month', '?') || ' ' || coalesce(v_m->>'src', '?');

  -- ⑥ 系統月跟訂單對得上：拿訂單最多那間店，最近一個系統月的營收 ＝ 那個月非測試已付款訂單的 payable 合計
  select s.id into v_big from stores s
   where exists (select 1 from orders o where o.store_id = s.id and o.status = 'paid')
   order by (select count(*) from orders o where o.store_id = s.id and o.status = 'paid') desc limit 1;
  select x into v_m from jsonb_array_elements(public._fin_pnl_core(v_org, v_big)) x
   where x->>'src' in ('sys', 'mix') order by x->>'month' desc limit 1;
  if v_m is null then
    v_msg := v_msg || E'\n⚪ ⑥ 沒有系統月，測不了';
  else
    select coalesce(sum(o.payable), 0) into v_n
      from orders o join members mb on mb.id = o.member_id
     where o.store_id = v_big and o.status = 'paid' and o.deleted_at is null and not mb.is_test and o.paid_at is not null
       and date_trunc('month', public._biz_date(o.paid_at))::date = (v_m->>'month')::date;
    v_msg := v_msg || E'\n' || case when (v_m->>'rev_total')::bigint = v_n and v_n > 0 then '✅' else '🔴' end
          || ' ⑥ ' || (v_m->>'month') || ' 系統營收 ' || coalesce(v_m->>'rev_total', 'null') || '，訂單合計 ' || v_n;
  end if;

  raise exception 'migi_rollback';
exception when others then
  perform set_config('migi.pnl', v_msg || case when sqlerrm = 'migi_rollback' then '' else E'\n🔴 中途出錯：' || sqlerrm end, true);
end $$;

select coalesce(nullif(current_setting('migi.pnl', true), ''), '🔴 沒有訊息') as "驗每月損益（已回滾，沒留下任何一筆）";
