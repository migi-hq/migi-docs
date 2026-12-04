/* ============================================================
   驗每月費用登記：固定費用帶入、還沒登記的提醒、記住上次的類別
   2026-12-04 · 搭配 sql/pending/2026-12-04_每月費用登記_固定費用與提醒.sql（要先跑那一份）

   🔴 這一份會寫入，但最後一定整個回滾（raise 'migi_rollback'），資料庫不會留下任何一筆。
     要在 Supabase SQL Editor 跑（唯讀 MCP 寫不進去）。
   樣本自己造：用第一間實體門市、2019 年的日期（線上沒有那幾年的登記），
   只有最後一格用到這個月（測「還沒到那一天不帶」）。
   直接叫三支內部函式（_fin_carry／_fin_pending／_fin_recall），不經過登入身分。
   ============================================================ */
do $$
declare
  v_org   uuid;
  v_store uuid;
  v_msg   text := '';
  v_n     int;
  v_j     jsonb;
  v_rent  uuid;
  v_elec  uuid;
  v_snack uuid;
  v_today date := (now() at time zone 'Asia/Taipei')::date;
  v_m0    date := date_trunc('month', (now() at time zone 'Asia/Taipei')::date)::date;
  v_txt   text;
begin
  select s.id, s.org_id into v_store, v_org from stores s
   where s.deleted_at is null and not coalesce(s.is_virtual, false)
   order by s.created_at limit 1;
  if v_store is null then
    v_msg := '🔴 找不到實體門市，整份測不了';
    raise exception 'migi_rollback';
  end if;

  -- ① 固定費用一路帶：1/31 房租 → 2/28、3/31、4/30，備註換月份
  insert into fin_entries (org_id, store_id, entry_date, kind, category_code, amount, note, is_fixed)
  values (v_org, v_store, '2019-01-31', 'expense', 'rent', 1000, '1 月房租', true) returning id into v_rent;
  v_n := public._fin_carry(v_store, '2019-04-10');
  select string_agg(to_char(entry_date, 'MM-DD') || ' ' || note, '、' order by entry_date) into v_txt
    from fin_entries where store_id = v_store and source = 'carried' and category_code = 'rent'
     and entry_date between '2019-01-01' and '2019-12-31';
  v_msg := v_msg || E'\n' || case when v_n = 3 and v_txt = '02-28 2 月房租、03-31 3 月房租、04-30 4 月房租'
                                  then '✅' else '🔴' end
        || ' ① 固定費用帶了 ' || v_n || ' 筆：' || coalesce(v_txt, '（沒有）') || '（期望 3 筆，月底帶到月底）';

  -- ② 再跑一次不會重複
  v_n := public._fin_carry(v_store, '2019-04-10');
  v_msg := v_msg || E'\n' || case when v_n = 0 then '✅' else '🔴' end || ' ② 再打開一次帶了 ' || v_n || ' 筆（期望 0）';

  -- ③ 刪掉 4 月那筆 → 打開 6 月：4 月不長回來，5、6 月也不帶（鏈斷了）
  update fin_entries set deleted_at = now()
   where store_id = v_store and source = 'carried' and entry_date = '2019-04-30';
  v_n := public._fin_carry(v_store, '2019-06-10');
  select count(*) into v_txt from fin_entries
   where store_id = v_store and category_code = 'rent' and deleted_at is null and entry_date between '2019-01-01' and '2019-12-31';
  v_msg := v_msg || E'\n' || case when v_n = 0 and v_txt = '3' then '✅' else '🔴' end
        || ' ③ 刪掉 4 月之後帶了 ' || v_n || ' 筆、房租還在的 ' || v_txt || ' 筆（期望 0 與 3：1、2、3 月）';

  -- ④ 那個月已經手動打過同一筆就不帶（補帳時先打了 7 月，之後才在 5 月勾固定）
  insert into fin_entries (org_id, store_id, entry_date, kind, category_code, amount, note, is_fixed)
  values (v_org, v_store, '2019-07-10', 'expense', 'admin', 800, '7 月保全', false),
         (v_org, v_store, '2019-05-10', 'expense', 'admin', 800, '5 月保全', true);
  v_n := public._fin_carry(v_store, '2019-08-10');
  select string_agg(to_char(entry_date, 'MM-DD') || ' ' || note || case when source = 'carried' then '（帶入）' else '' end, '、' order by entry_date)
    into v_txt
    from fin_entries where store_id = v_store and category_code = 'admin' and deleted_at is null
     and entry_date between '2019-01-01' and '2019-12-31';
  v_msg := v_msg || E'\n' || case when v_n = 1 and v_txt = '05-10 5 月保全、06-10 6 月保全（帶入）、07-10 7 月保全' then '✅' else '🔴' end
        || ' ④ 帶了 ' || v_n || ' 筆：' || coalesce(v_txt, '（沒有）') || '（期望只帶 6 月，7 月已經有就不帶）';

  -- ⑤ 提醒的正對照：10 月有三筆、11 月什麼都沒有 → 提醒三筆
  insert into fin_entries (org_id, store_id, entry_date, kind, category_code, amount, note)
  values (v_org, v_store, '2019-10-05', 'expense', 'utilities', 500, '電費') returning id into v_elec;
  insert into fin_entries (org_id, store_id, entry_date, kind, category_code, amount, note)
  values (v_org, v_store, '2019-10-08', 'expense', 'cogs', 300, '飲料進貨');
  insert into fin_entries (org_id, store_id, entry_date, kind, category_code, amount, note)
  values (v_org, v_store, '2019-10-20', 'expense', 'cogs', 200, '零食') returning id into v_snack;
  v_j := public._fin_pending(v_store, '2019-11-01');
  v_msg := v_msg || E'\n' || case when jsonb_array_length(v_j) = 3 then '✅' else '🔴' end
        || ' ⑤ 11 月還沒登記 ' || jsonb_array_length(v_j) || ' 筆（期望 3：電費、飲料進貨、零食）';

  -- ⑥ 11 月自己登記了同類別同備註的「飲料進貨」→ 剩 2 筆（同類別的「零食」不能被它抵掉）
  insert into fin_entries (org_id, store_id, entry_date, kind, category_code, amount, note)
  values (v_org, v_store, '2019-11-09', 'expense', 'cogs', 310, '飲料進貨');
  v_j := public._fin_pending(v_store, '2019-11-01');
  select string_agg(x->>'note', '、' order by x->>'date') into v_txt from jsonb_array_elements(v_j) x;
  v_msg := v_msg || E'\n' || case when v_txt = '電費、零食' then '✅' else '🔴' end
        || ' ⑥ 登記了飲料進貨之後剩：' || coalesce(v_txt, '（沒有）') || '（期望 電費、零食）';

  -- ⑦ 「零食」按這個月沒有 → 剩電費
  insert into fin_entry_skips (entry_id, store_id) values (v_snack, v_store);
  v_j := public._fin_pending(v_store, '2019-11-01');
  select string_agg(x->>'note', '、') into v_txt from jsonb_array_elements(v_j) x;
  v_msg := v_msg || E'\n' || case when v_txt = '電費' then '✅' else '🔴' end
        || ' ⑦ 零食按「這個月沒有」之後剩：' || coalesce(v_txt, '（沒有）') || '（期望 電費）';

  -- ⑧ 從提醒那一列登記電費（指著上個月那筆，備註不同也算）→ 0 筆
  insert into fin_entries (org_id, store_id, entry_date, kind, category_code, amount, note, from_entry_id)
  values (v_org, v_store, '2019-11-05', 'expense', 'utilities', 520, '電費、水費', v_elec);
  v_j := public._fin_pending(v_store, '2019-11-01');
  v_msg := v_msg || E'\n' || case when jsonb_array_length(v_j) = 0 then '✅' else '🔴' end
        || ' ⑧ 從提醒登記電費之後剩 ' || jsonb_array_length(v_j) || ' 筆（期望 0）';

  -- ⑨ 固定費用不會出現在提醒裡（它自己會帶）：3 月的上個月只有固定的房租
  v_j := public._fin_pending(v_store, '2019-03-01');
  v_msg := v_msg || E'\n' || case when jsonb_array_length(v_j) = 0 then '✅' else '🔴' end
        || ' ⑨ 3 月的提醒 ' || jsonb_array_length(v_j) || ' 筆（期望 0：2 月只有固定的房租）';

  -- ⑩ 記住上次：打開 12 月，「電費」帶出水電類別、房租的備註換成 12 月
  v_j := public._fin_recall(v_store, '2019-12-01');
  v_msg := v_msg || E'\n'
        || case when exists (select 1 from jsonb_array_elements(v_j) x where x->>'note' = '電費' and x->>'code' = 'utilities')
                 and exists (select 1 from jsonb_array_elements(v_j) x where x->>'note' = '12 月房租' and x->>'code' = 'rent')
                 and not exists (select 1 from jsonb_array_elements(v_j) x where x->>'note' like '%月房租' and x->>'note' <> '12 月房租')
                then '✅' else '🔴' end
        || ' ⑩ 記住上次：' || (select string_agg(x->>'note' || '→' || (x->>'code'), '、') from jsonb_array_elements(v_j) x);

  -- ⑪ 這個月還沒到那一天的不帶、已經過了的會帶（用真的「這個月」）
  if extract(day from v_today) < 28 then
    insert into fin_entries (org_id, store_id, entry_date, kind, category_code, amount, note, is_fixed)
    values (v_org, v_store, (v_m0 - interval '1 month')::date + 27, 'expense', 'marketing', 900, '測試月底廣告', true),
           (v_org, v_store, (v_m0 - interval '1 month')::date,      'expense', 'fees',      700, '測試月初月費', true);
    v_n := public._fin_carry(v_store, v_m0);
    select string_agg(note, '、') into v_txt from fin_entries
     where store_id = v_store and source = 'carried' and entry_date >= v_m0 and note like '測試%';
    v_msg := v_msg || E'\n' || case when v_n = 1 and v_txt = '測試月初月費' then '✅' else '🔴' end
          || ' ⑪ 這個月帶了 ' || v_n || ' 筆：' || coalesce(v_txt, '（沒有）') || '（期望只有月初那筆，28 號還沒到）';
  else
    v_msg := v_msg || E'\n⚪ ⑪ 今天已經 28 號以後，「還沒到那一天」測不了，下個月初再跑一次';
  end if;

  raise exception 'migi_rollback';
exception when others then
  perform set_config('migi.fin', v_msg || case when sqlerrm = 'migi_rollback' then '' else E'\n🔴 中途出錯：' || sqlerrm end, true);
end $$;

select coalesce(nullif(current_setting('migi.fin', true), ''), '🔴 沒有訊息') as "驗每月費用登記（已回滾，沒留下任何一筆）";
