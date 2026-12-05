-- ════════════════════════════════════════════════════════════════
-- 2026-12-05 每月固定費用的帶入，認得「2026年11月」這種名稱
--
-- 起因（使用者截圖）：10:44 把「2026年11月店租」勾成每月固定，系統立刻帶進 12 月，
--   結果 12 月有兩筆店租（匯入的「2026年12月店租」＋ 帶進來的「2026年11月店租」）。
--   _fin_carry 原本只認名稱開頭的「N 月」：
--     · 改名只換「11 月」 ⇒ 「2026年11月店租」帶到 12 月名稱不變
--     · 「那個月已經有同一筆就不帶」的比對也只去掉「N 月」 ⇒ 認不出「2026年12月店租」就是同一筆
--
-- 這份做三件事：
--   ① 新增兩支小函式，名稱裡的月份規則只有一份：
--        _fin_note_key(備註)        去掉開頭的「YYYY年M月」或「M 月」，拿來比「是不是同一筆」
--        _fin_note_shift(備註, 月)  把開頭的年月換成那個月（跨年連年份一起換）
--      _fin_carry 改叫它們（其餘一行不動）
--   ② 12 月帶進來的那一筆「2026年11月店租」軟刪除（deleted_at，可以救回）
--      ⚠ 刪掉之後 11 月那一筆的帶入就斷了（_fin_carry 看的是「有沒有帶過」，不看刪了沒）——這是既有規則
--   ③ 改把「2026年12月店租」勾成每月固定 ⇒ 2027/01/01 帶入「2027年1月店租」
-- ════════════════════════════════════════════════════════════════

create or replace function public._fin_note_key(p_note text)
returns text language sql immutable set search_path = public as $$
  select regexp_replace(coalesce(p_note, ''), '^(\d{4}\s*年\s*\d{1,2}\s*月|\d{1,2}\s*月)', '')
$$;

create or replace function public._fin_note_shift(p_note text, p_m date)
returns text language sql immutable set search_path = public as $$
  select case
    when p_note ~ '^\d{4}\s*年\s*\d{1,2}\s*月'
      then regexp_replace(p_note, '^\d{4}(\s*)年(\s*)\d{1,2}(\s*)月',
                          extract(year from p_m)::int || '\1年\2' || extract(month from p_m)::int || '\3月')
    else regexp_replace(p_note, '^\d{1,2}(\s*)月', extract(month from p_m)::int || '\1月')
  end
$$;

create or replace function public._fin_carry(p_store uuid, p_upto date)
 returns integer
 language plpgsql
 security definer
 set search_path to 'public'
as $function$
declare
  v_today date := (now() at time zone 'Asia/Taipei')::date;
  v_last  date := least(date_trunc('month', p_upto)::date, date_trunc('month', v_today)::date);
  v_m     date;
  v_eom   date;
  v_day   date;
  v_n     int := 0;
  r       record;
begin
  -- 從最早一筆固定費用的下一個月開始，一個月一個月往下帶（前一個月帶出來的，下一圈會再往下帶）
  select date_trunc('month', min(e.entry_date))::date into v_m
    from fin_entries e
   where e.store_id = p_store and e.kind = 'expense' and e.is_fixed and e.deleted_at is null;
  if v_m is null then return 0; end if;
  v_m := (v_m + interval '1 month')::date;

  while v_m <= v_last loop
    v_eom := (v_m + interval '1 month' - interval '1 day')::date;
    for r in
      select e.* from fin_entries e
       where e.store_id = p_store and e.kind = 'expense' and e.is_fixed and e.deleted_at is null
         and e.entry_date >= (v_m - interval '1 month')::date and e.entry_date < v_m
         -- 停用的細項不再帶（2026-12-04 費用分類管理）
         and exists (select 1 from fin_categories k where k.code = e.category_code and k.is_active)
         and not exists (select 1 from fin_entries c where c.from_entry_id = e.id and c.source = 'carried')
         -- 那個月已經有同類別、同備註（開頭的年月不算，2026-12-05 起也認「2026年11月」）的一筆就不帶
         and not exists (select 1 from fin_entries t
                          where t.store_id = p_store and t.kind = 'expense' and t.deleted_at is null
                            and t.entry_date >= v_m and t.entry_date <= v_eom
                            and t.category_code = e.category_code
                            and public._fin_note_key(t.note) = public._fin_note_key(e.note))
       order by e.entry_date, e.created_at
    loop
      -- 月底那天帶到月底；其他照同一天，超過那個月的天數就落在月底
      if r.entry_date = (date_trunc('month', r.entry_date) + interval '1 month' - interval '1 day')::date then
        v_day := v_eom;
      else
        v_day := least(v_m + (extract(day from r.entry_date)::int - 1), v_eom);
      end if;
      continue when v_day > v_today;   -- 還沒到那一天，之後打開再帶

      insert into fin_entries (org_id, store_id, entry_date, kind, category_code, amount, note,
                               is_fixed, from_entry_id, source)
      values (r.org_id, p_store, v_day, 'expense', r.category_code, r.amount,
              public._fin_note_shift(r.note, v_m),
              true, r.id, 'carried')
      on conflict (from_entry_id) where source = 'carried' do nothing;
      if found then v_n := v_n + 1; end if;
    end loop;
    v_m := (v_m + interval '1 month')::date;
  end loop;
  return v_n;
end $function$;

-- ② 12 月重複帶進來的那一筆（id 指定，不靠名稱）
update fin_entries set deleted_at = now(), updated_at = now()
 where id = '00b37e9c-85ce-4f9e-9263-b1af7b28b84d' and source = 'carried' and deleted_at is null;

-- ③ 改由 12 月那一筆當每月固定
update fin_entries set is_fixed = true, updated_at = now()
 where id = '193bdf63-7fd4-4ea6-bba5-9a3436d78844' and deleted_at is null;

-- ── 驗證（單一 SELECT）──
select
  case when public._fin_note_shift('2026年12月店租', date '2027-01-01') = '2027年1月店租' then '✅' else '🔴' end
    || ' ① 跨年改名：' || public._fin_note_shift('2026年12月店租', date '2027-01-01') as "①",
  case when public._fin_note_shift('11 月勞健保', date '2026-12-01') = '12 月勞健保'
        and public._fin_note_shift('加盟月費', date '2026-12-01') = '加盟月費' then '✅' else '🔴' end
    || ' ② 舊寫法「N 月」照舊、沒有月份的不動' as "②",
  case when public._fin_note_key('2026年11月店租') = public._fin_note_key('2026年12月店租')
        and public._fin_note_key('2026年11月店租') = '店租' then '✅' else '🔴' end
    || ' ③ 比對時兩筆店租認得是同一筆' as "③",
  case when pg_get_functiondef('public._fin_carry'::regproc) ~ '_fin_note_shift\(r\.note' then '✅' else '🔴' end
    || ' ④ _fin_carry 改叫新的改名函式' as "④",
  (select case when count(*) = 1 then '✅' else '🔴' end || ' ⑤ 12 月店租剩 ' || count(*) || ' 筆'
     from fin_entries where store_id = '22222222-2222-2222-2222-222222222222' and deleted_at is null
      and kind = 'expense' and entry_date between '2026-12-01' and '2026-12-31'
      and public._fin_note_key(note) = '店租') as "⑤",
  (select case when is_fixed then '✅' else '🔴' end || ' ⑥ 「' || note || '」是每月固定'
     from fin_entries where id = '193bdf63-7fd4-4ea6-bba5-9a3436d78844') as "⑥";
