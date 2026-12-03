/* ============================================================
   驗「營收與費用登記」四支函式的行為
   2026-12-03 · 在 Supabase 後台的 SQL Editor 執行（會在交易裡造樣本，最後全部回滾，一列都不留）

   ⚠ 先跑過 sql/pending/2026-12-03_營收與費用登記.sql 才能跑這一份。
   ⚠ 這一份**故意 raise** 來回滾（它不該留下任何東西）；訊息在例外處理器裡存起來，最後一支 SELECT 讀出來。

   樣本：借一位總部身分（staff.role = 'hq' 且有 auth_uid 的那一列）與第一間不是虛擬的門市，
        日期用 2020-01-15～17（遠早於任何真的資料）。
   ============================================================ */
do $$
declare
  v_msg   text := '';
  v_uid   uuid;
  v_store uuid;
  r       jsonb;
  n       int;
  v_id    uuid;
begin
  begin
    select s.auth_uid into v_uid from staff s
     where s.role = 'hq' and s.auth_uid is not null and s.deleted_at is null limit 1;
    select st.id into v_store from stores st
     where st.deleted_at is null and not st.is_virtual order by st.code limit 1;
    if v_uid is null or v_store is null then
      v_msg := '🔴 找不到樣本：總部身分 ' || coalesce(v_uid::text, '（沒有）') || '／門市 ' || coalesce(v_store::text, '（沒有）');
      raise exception 'migi_rollback';
    end if;

    -- ① 沒登入：四支都要擋
    perform set_config('request.jwt.claims', '{}', true);
    r := public.admin_fin_set_revenue_tx(v_store, date '2020-01-15', 'venue_fee', 1000);
    v_msg := v_msg || case when r->>'reason' = 'forbidden' then '✅' else '🔴' end || ' ① 沒登入寫營收被擋：' || coalesce(r->>'reason', r::text) || E'\n';
    r := public.admin_fin_month_tx(v_store, date '2020-01-01');
    v_msg := v_msg || case when r->>'reason' = 'forbidden' then '✅' else '🔴' end || ' ①b 沒登入讀月份被擋：' || coalesce(r->>'reason', '讀到了') || E'\n';

    -- 換成總部身分
    perform set_config('request.jwt.claims',
      jsonb_build_object('sub', v_uid::text, 'role', 'authenticated')::text, true);

    -- ② 寫一格
    r := public.admin_fin_set_revenue_tx(v_store, date '2020-01-15', 'venue_fee', 1000);
    select count(*) into n from fin_entries where store_id = v_store and entry_date = date '2020-01-15' and deleted_at is null;
    v_msg := v_msg || case when (r->>'ok')::boolean and n = 1 then '✅' else '🔴' end || ' ② 寫一格：' || coalesce(r->>'reason', 'ok') || '，列數 ' || n || E'\n';

    -- ③ 同一格再寫一次：是改不是多一列
    r := public.admin_fin_set_revenue_tx(v_store, date '2020-01-15', 'venue_fee', 1500);
    select count(*) into n from fin_entries where store_id = v_store and entry_date = date '2020-01-15' and category_code = 'venue_fee' and deleted_at is null;
    v_msg := v_msg || case when n = 1 and (select amount from fin_entries where store_id = v_store and entry_date = date '2020-01-15' and category_code = 'venue_fee' and deleted_at is null) = 1500
                           then '✅' else '🔴' end || ' ③ 同一格再寫：列數 ' || n || '（要 1）、金額改成 1500' || E'\n';

    -- ④ 金額 0 是合法的（公休）
    r := public.admin_fin_set_revenue_tx(v_store, date '2020-01-16', 'fnb', 0);
    v_msg := v_msg || case when (r->>'ok')::boolean then '✅' else '🔴' end || ' ④ 金額 0 可以存：' || coalesce(r->>'reason', 'ok') || E'\n';

    -- ⑤ 清空一格（null）
    r := public.admin_fin_set_revenue_tx(v_store, date '2020-01-15', 'venue_fee', null);
    select count(*) into n from fin_entries where store_id = v_store and entry_date = date '2020-01-15' and category_code = 'venue_fee' and deleted_at is null;
    v_msg := v_msg || case when n = 0 then '✅' else '🔴' end || ' ⑤ 清空一格：剩 ' || n || ' 列（要 0）' || E'\n';

    -- ⑤b 清空之後再填：要寫得進去（唯一索引不擋已清空的）
    r := public.admin_fin_set_revenue_tx(v_store, date '2020-01-15', 'venue_fee', 800);
    v_msg := v_msg || case when (r->>'ok')::boolean then '✅' else '🔴' end || ' ⑤b 清空後再填：' || coalesce(r->>'reason', 'ok') || E'\n';

    -- ⑥ 擋：負數、未來日期、拿費用類別當營收
    r := public.admin_fin_set_revenue_tx(v_store, date '2020-01-17', 'venue_fee', -5);
    v_msg := v_msg || case when r->>'reason' = 'bad_amount' then '✅' else '🔴' end || ' ⑥ 負數被擋：' || coalesce(r->>'reason', 'ok') || E'\n';
    r := public.admin_fin_set_revenue_tx(v_store, ((now() at time zone 'Asia/Taipei')::date + 1), 'venue_fee', 100);
    v_msg := v_msg || case when r->>'reason' = 'bad_date' then '✅' else '🔴' end || ' ⑥b 明天的日期被擋：' || coalesce(r->>'reason', 'ok') || E'\n';
    r := public.admin_fin_set_revenue_tx(v_store, date '2020-01-17', 'rent', 100);
    v_msg := v_msg || case when r->>'reason' = 'bad_category' then '✅' else '🔴' end || ' ⑥c 費用類別當營收被擋：' || coalesce(r->>'reason', 'ok') || E'\n';

    -- ⑦ 費用：新增、修改、刪除
    r := public.admin_fin_save_entry_tx(null, v_store, date '2020-01-15', 'rent', 30000, '  一月房租  ');
    v_id := (r->>'id')::uuid;
    v_msg := v_msg || case when (r->>'ok')::boolean and (select kind = 'expense' and note = '一月房租' from fin_entries where id = v_id)
                           then '✅' else '🔴' end || ' ⑦ 新增費用（類別帶出種類、備註去空白）：' || coalesce(r->>'reason', 'ok') || E'\n';
    r := public.admin_fin_save_entry_tx(v_id, v_store, date '2020-01-15', 'rent', 32000, null);
    v_msg := v_msg || case when (r->>'ok')::boolean and (select amount = 32000 from fin_entries where id = v_id)
                           then '✅' else '🔴' end || ' ⑦b 修改費用：' || coalesce(r->>'reason', 'ok') || E'\n';
    r := public.admin_fin_save_entry_tx(null, v_store, date '2020-01-15', 'venue_fee', 100, null);
    v_msg := v_msg || case when r->>'reason' = 'bad_category' then '✅' else '🔴' end || ' ⑦c 營收類別當費用被擋：' || coalesce(r->>'reason', 'ok') || E'\n';
    r := public.admin_fin_save_entry_tx(null, v_store, date '2020-01-15', 'rent', 0, null);
    v_msg := v_msg || case when r->>'reason' = 'bad_amount' then '✅' else '🔴' end || ' ⑦d 費用金額 0 被擋：' || coalesce(r->>'reason', 'ok') || E'\n';

    -- ⑧ 開店投資：押金是一個類別
    r := public.admin_fin_save_entry_tx(null, v_store, date '2020-01-10', 'cap_deposit', 200000, '店面押金');
    v_msg := v_msg || case when (r->>'ok')::boolean and (select kind = 'capex' from fin_entries where id = (r->>'id')::uuid)
                           then '✅' else '🔴' end || ' ⑧ 開店投資（押金）：' || coalesce(r->>'reason', 'ok') || E'\n';

    -- ⑨ 讀一個月：剛寫的都在
    r := public.admin_fin_month_tx(v_store, date '2020-01-20');
    v_msg := v_msg || case when (r->>'ok')::boolean
                             and jsonb_array_length(r->'revenue') = 2
                             and jsonb_array_length(r->'expenses') = 1
                             and jsonb_array_length(r->'capex') = 1
                             and jsonb_array_length(r->'categories') = 16
                             and (r->'months'->0->>'revenue')::int = 800
                             and (r->'months'->0->>'expense')::int = 32000
                           then '✅' else '🔴' end
             || ' ⑨ 讀一個月：營收 ' || coalesce(jsonb_array_length(r->'revenue')::text, '?') || ' 格（要 2）、費用 '
             || coalesce(jsonb_array_length(r->'expenses')::text, '?') || ' 筆（要 1）、開店投資 '
             || coalesce(jsonb_array_length(r->'capex')::text, '?') || ' 筆（要 1）、月合計 '
             || coalesce(r->'months'->0->>'revenue', '?') || '／' || coalesce(r->'months'->0->>'expense', '?') || '（要 800／32000）' || E'\n';

    -- ⑩ 刪除費用；刪第二次要說找不到
    r := public.admin_fin_delete_entry_tx(v_id);
    v_msg := v_msg || case when (r->>'ok')::boolean then '✅' else '🔴' end || ' ⑩ 刪除費用：' || coalesce(r->>'reason', 'ok') || E'\n';
    r := public.admin_fin_delete_entry_tx(v_id);
    v_msg := v_msg || case when r->>'reason' = 'not_found' then '✅' else '🔴' end || ' ⑩b 再刪一次說找不到：' || coalesce(r->>'reason', 'ok') || E'\n';

    raise exception 'migi_rollback';
  exception when others then
    -- 訊息一定在這裡存（存在成功路徑上會跟著被回滾掉）
    perform set_config('migi.fin_check',
      case when sqlerrm = 'migi_rollback' then v_msg
           else v_msg || '🔴 中途出錯：' || sqlerrm end, false);
  end;
end $$;

select coalesce(nullif(current_setting('migi.fin_check', true), ''), '🔴 沒有訊息 —— 檢查沒跑到') as "驗營收與費用登記（共 18 格，全部回滾）"
union all
select '回滾之後 2020-01 的樣本還剩 ' || count(*)::text || ' 列（要 0）'
  from fin_entries where entry_date between date '2020-01-01' and date '2020-01-31';
