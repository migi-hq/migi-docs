/* ============================================================
   驗費用分類三層：細項掛大類、提醒改成「同細項就算對上」、固定費用照樣帶
   2026-12-04 · 搭配 sql/pending/2026-12-04_費用分類改三層.sql（要先跑那一份）

   🔴 會寫入，但最後一定整個回滾（raise 'migi_rollback'），資料庫不會留下任何一筆。要在 Supabase SQL Editor 跑。
   ⚠ 同一天稍早的 sql/checks/2026-12-04_驗每月費用登記.sql 用的是舊的 8 類代碼，這一份跑過之後那份就跑不動了（舊類別已刪）。
   樣本自己造：第一間實體門市、2019 年的日期。直接叫內部函式，不經過登入身分。
   ============================================================ */
do $$
declare
  v_org   uuid;
  v_store uuid;
  v_msg   text := '';
  v_n     int;
  v_j     jsonb;
  v_txt   text;
begin
  select s.id, s.org_id into v_store, v_org from stores s
   where s.deleted_at is null and not coalesce(s.is_virtual, false)
   order by s.created_at limit 1;
  if v_store is null then
    v_msg := '🔴 找不到實體門市，整份測不了';
    raise exception 'migi_rollback';
  end if;

  -- ① 正對照：10 月有電費一筆、飲料進貨兩筆（兩家廠商），11 月什麼都沒有 → 提醒 3 筆
  insert into fin_entries (org_id, store_id, entry_date, kind, category_code, amount, note) values
    (v_org, v_store, '2019-10-05', 'expense', 'ops_power',  500, '10 月電費'),
    (v_org, v_store, '2019-10-08', 'expense', 'cogs_drink', 300, '甲廠商'),
    (v_org, v_store, '2019-10-20', 'expense', 'cogs_drink', 200, '乙廠商');
  v_j := public._fin_pending(v_store, '2019-11-01');
  v_msg := v_msg || E'\n' || case when jsonb_array_length(v_j) = 3 then '✅' else '🔴' end
        || ' ① 11 月還沒登記 ' || jsonb_array_length(v_j) || ' 筆（期望 3）';

  -- ② 用「電費」細項登記、沒寫備註 → 電費的提醒消掉（同細項就算對上）
  insert into fin_entries (org_id, store_id, entry_date, kind, category_code, amount, note)
  values (v_org, v_store, '2019-11-06', 'expense', 'ops_power', 520, null);
  v_j := public._fin_pending(v_store, '2019-11-01');
  select string_agg(x->>'code', '、' order by x->>'date') into v_txt from jsonb_array_elements(v_j) x;
  v_msg := v_msg || E'\n' || case when v_txt = 'cogs_drink、cogs_drink' then '✅' else '🔴' end
        || ' ② 電費登記之後剩：' || coalesce(v_txt, '（沒有）') || '（期望兩筆飲料進貨）';

  -- ③ 飲料進貨登記一筆 → 只抵掉一筆，還剩後面那家（照筆數一筆抵一筆）
  insert into fin_entries (org_id, store_id, entry_date, kind, category_code, amount, note)
  values (v_org, v_store, '2019-11-09', 'expense', 'cogs_drink', 310, '甲廠商');
  v_j := public._fin_pending(v_store, '2019-11-01');
  select string_agg(x->>'note', '、') into v_txt from jsonb_array_elements(v_j) x;
  v_msg := v_msg || E'\n' || case when jsonb_array_length(v_j) = 1 and v_txt = '乙廠商' then '✅' else '🔴' end
        || ' ③ 登記一筆飲料進貨之後剩：' || coalesce(v_txt, '（沒有）') || '（期望 乙廠商）';

  -- ④ 別的細項不能抵：11 月登記「零嘴進貨」（同大類、不同細項），飲料進貨的提醒還在
  insert into fin_entries (org_id, store_id, entry_date, kind, category_code, amount, note)
  values (v_org, v_store, '2019-11-10', 'expense', 'cogs_snack', 150, '乙廠商');
  v_j := public._fin_pending(v_store, '2019-11-01');
  v_msg := v_msg || E'\n' || case when jsonb_array_length(v_j) = 1 then '✅' else '🔴' end
        || ' ④ 登記零嘴進貨之後還剩 ' || jsonb_array_length(v_j) || ' 筆（期望 1：同大類不同細項不能抵）';

  -- ⑤ 固定費用照樣帶（新細項代碼）：租金 1/31 固定 → 帶到 3 月
  insert into fin_entries (org_id, store_id, entry_date, kind, category_code, amount, note, is_fixed)
  values (v_org, v_store, '2019-01-31', 'expense', 'occ_rent', 1000, '1 月房租', true);
  v_n := public._fin_carry(v_store, '2019-03-10');
  select string_agg(to_char(entry_date, 'MM-DD') || ' ' || note, '、' order by entry_date) into v_txt
    from fin_entries where store_id = v_store and source = 'carried' and category_code = 'occ_rent'
     and entry_date between '2019-01-01' and '2019-12-31';
  v_msg := v_msg || E'\n' || case when v_n = 2 and v_txt = '02-28 2 月房租、03-31 3 月房租' then '✅' else '🔴' end
        || ' ⑤ 固定租金帶了 ' || v_n || ' 筆：' || coalesce(v_txt, '（沒有）');

  -- ⑥ 大類不能直接記帳（資料層：大類自己沒有掛大類 ⇒ 用它記帳的細項判斷會找不到）
  select count(*) into v_n from fin_categories where is_group and (parent_code is not null or kind <> 'expense');
  v_msg := v_msg || E'\n' || case when v_n = 0 then '✅' else '🔴' end || ' ⑥ 大類都是費用、沒有掛在別的大類下（' || v_n || ' 個不對）';

  raise exception 'migi_rollback';
exception when others then
  perform set_config('migi.fin3', v_msg || case when sqlerrm = 'migi_rollback' then '' else E'\n🔴 中途出錯：' || sqlerrm end, true);
end $$;

select coalesce(nullif(current_setting('migi.fin3', true), ''), '🔴 沒有訊息') as "驗費用分類三層（已回滾，沒留下任何一筆）";
