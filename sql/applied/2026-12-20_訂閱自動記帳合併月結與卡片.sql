-- 2026-12-20 訂閱自動記帳 _sub_post：合併兩份同一天的改動
--
-- 起因：兩份 SQL 都改了 _sub_post，後跑的蓋掉先跑的 ——
--   ① 2026-12-20_月結與匯出.sql（先跑）：扣款日落在已結算月份 ⇒ 每月費用記在下一個還沒結算的月份 1 號
--   ② 2026-12-20_訂閱扣款各記一張卡.sql（後跑）：扣款帶入訂閱目前的卡
--   線上現在只有 ②，① 那段不見了（已結算的月份會被排程寫進去，然後被月結的觸發器擋下、整批扣款失敗）。
-- 這一份兩段都留，函式本體照 ① 的版本，只多 card_id 一處。

create or replace function public._sub_post(p_today date default null::date)
 returns integer
 language plpgsql
 security definer
 set search_path to 'public'
as $function$
declare
  v_today date := coalesce(p_today, (now() at time zone 'Asia/Taipei')::date);
  s subscriptions%rowtype; v_next date; v_entry uuid; v_charge uuid; v_n int := 0;
  v_store uuid; v_day date; v_end date;   -- 月結（2026-12-20）
begin
  for s in select * from subscriptions where is_active and next_on <= v_today order by next_on for update loop
    while s.next_on <= v_today loop
      -- 卡片（2026-12-20）：帶入訂閱目前用的卡，換卡只影響之後的扣款
      insert into sub_charges (org_id, sub_id, charge_on, amount, estimated, card_id)
      values (s.org_id, s.id, s.next_on, s.twd, s.currency <> 'TWD', s.card_id)
      on conflict (sub_id, charge_on) do nothing returning id into v_charge;
      if v_charge is not null then
        v_store := coalesce(s.store_id, public._hq_store(s.org_id));
        if v_store is not null then
          -- 月結（2026-12-20）：扣款日落在已結算的月份 ⇒ 記在下一個還沒結算的月份的 1 號（扣款紀錄照舊是真的扣款日）
          v_end := public._fin_closed_through(v_store);
          v_day := case when v_end is not null and s.next_on <= v_end then v_end + 1 else s.next_on end;
          insert into fin_entries (org_id, store_id, entry_date, kind, category_code, amount, note, source)
          values (s.org_id, v_store, v_day, 'expense', s.category_code, s.twd, s.name, 'sub') returning id into v_entry;
          update sub_charges set entry_id = v_entry where id = v_charge;
        end if;
        v_n := v_n + 1;
      end if;
      v_next := public._sub_next(s.next_on, s.cycle, s.anchor_day);
      -- 最晚取消日跟著往後推，離扣款日的天數不變
      if s.cancel_by is not null then s.cancel_by := v_next - (s.next_on - s.cancel_by); end if;
      s.next_on := v_next;
    end loop;
    update subscriptions set next_on = s.next_on, cancel_by = s.cancel_by where id = s.id;
  end loop;
  return v_n;
end $function$;

-- 驗證（單一 SELECT；期望全是 true）
select
  pg_get_functiondef('public._sub_post(date)'::regprocedure) ~ 's\.card_id\)' as "① 扣款帶卡片",
  pg_get_functiondef('public._sub_post(date)'::regprocedure) ~ '_fin_closed_through\(v_store\)' as "② 已結算月份改記下一個月",
  (select count(*) from pg_proc where pronamespace = 'public'::regnamespace and proname = '_sub_post') = 1 as "③ 只有一個版本";
