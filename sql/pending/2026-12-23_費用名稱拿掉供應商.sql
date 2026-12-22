-- 費用名稱拿掉「供應商：」（2026-12-23 使用者：「供應商：品項 數量 為什麼要這樣寫 為何不單獨列供應商欄位」）
--
-- 供應商改成費用明細自己的一欄（讀進貨單上的那一家），名稱只寫買了什麼。
--   改之前　友利水餃：水餃 10 包
--   改之後　水餃 10 包
--
-- 做三件事：
--   ① 之後入庫、退貨自動記的費用，名稱不再加供應商
--   ② 費用明細多回傳退貨那一筆的供應商（退貨也要填得進供應商欄）
--   ③ 現有從進貨單來的費用，把名稱前面的「供應商：」拿掉（只動名稱，金額、日期、細項、門市都不動）
-- 三支函式都是 CREATE OR REPLACE、簽名不變，不用重新授權。整份在同一個交易裡，有一處對不上就整份不做。

do $$
declare
  f     text;
  n     int;
  v_was bigint;
  v_now bigint;
begin
  -- ① 入庫
  select pg_get_functiondef(p.oid) into strict f from pg_proc p
   where p.pronamespace = 'public'::regnamespace and p.prokind = 'f' and p.proname = 'admin_inv_receipt_post_tx';
  if position('left(coalesce(v_sup || ''：'', '''') || g.names, 200), ''receipt''' in f) = 0 then
    raise exception '入庫那一支跟預期的不一樣，先不要改，請告訴 Claude';
  end if;
  f := replace(f, 'left(coalesce(v_sup || ''：'', '''') || g.names, 200), ''receipt''', 'left(g.names, 200), ''receipt''');
  f := replace(f, '名稱「供應商：品項、品項」', '名稱只寫買了什麼，供應商看進貨單');
  execute f;

  -- ① 退貨
  select pg_get_functiondef(p.oid) into strict f from pg_proc p
   where p.pronamespace = 'public'::regnamespace and p.prokind = 'f' and p.proname = 'admin_inv_return_save_tx';
  if position('left(''退貨・'' || coalesce(v_sup || ''：'', '''') || g.names, 200)' in f) = 0 then
    raise exception '退貨那一支跟預期的不一樣，先不要改，請告訴 Claude';
  end if;
  f := replace(f, 'left(''退貨・'' || coalesce(v_sup || ''：'', '''') || g.names, 200)', 'left(''退貨・'' || g.names, 200)');
  execute f;

  -- ② 費用明細：退貨那一筆也回傳供應商
  select pg_get_functiondef(p.oid) into strict f from pg_proc p
   where p.pronamespace = 'public'::regnamespace and p.prokind = 'f' and p.proname = 'admin_fin_range_tx';
  if position('''kind'', ''return'', ''doc_no'', y.doc_no, ''id'', y.receipt_id)' in f) = 0 then
    raise exception '費用明細那一支跟預期的不一樣，先不要改，請告訴 Claude';
  end if;
  f := replace(f, '''kind'', ''return'', ''doc_no'', y.doc_no, ''id'', y.receipt_id)',
                  '''kind'', ''return'', ''doc_no'', y.doc_no, ''id'', y.receipt_id, ''supplier'', (select s.name from inv_suppliers s where s.id = y.supplier_id))');
  execute f;

  -- ③ 現有的名稱
  select coalesce(sum(amount), 0) into v_was from fin_entries where receipt_id is not null and deleted_at is null;
  update fin_entries e
     set note = substr(e.note, char_length(s.name) + 2)
    from inv_receipts r join inv_suppliers s on s.id = r.supplier_id
   where r.id = e.receipt_id and e.deleted_at is null
     and left(e.note, char_length(s.name) + 1) = s.name || '：'
     and char_length(e.note) > char_length(s.name) + 1;
  get diagnostics n = row_count;
  select coalesce(sum(amount), 0) into v_now from fin_entries where receipt_id is not null and deleted_at is null;
  if v_was <> v_now then
    raise exception '金額變了（% → %），整份不做', v_was, v_now;
  end if;
  perform set_config('migi.n', n::text, true);
  perform set_config('migi.amt', v_was::text, true);
end $$;

select '① 這次改了幾筆名稱（預期 808 上下，之後有新進貨會多一點）' as 檢查,
       coalesce(nullif(current_setting('migi.n', true), ''), '🔴 沒有值') || ' 筆' as 結果
union all
select '② 名稱前面還有供應商的',
       case when count(*) = 0 then '✅ 0 筆' else '🔴 ' || count(*) || ' 筆' end
  from fin_entries e join inv_receipts r on r.id = e.receipt_id join inv_suppliers s on s.id = r.supplier_id
 where e.deleted_at is null and left(e.note, char_length(s.name) + 1) = s.name || '：'
union all
select '③ 名稱變成空白的',
       case when count(*) = 0 then '✅ 0 筆' else '🔴 ' || count(*) || ' 筆' end
  from fin_entries where receipt_id is not null and deleted_at is null and btrim(coalesce(note, '')) = ''
union all
select '④ 合計沒有變',
       case when sum(amount)::text = current_setting('migi.amt', true) then '✅ ' else '🔴 ' end || to_char(sum(amount), 'FM999,999,999') || ' 元'
  from fin_entries where receipt_id is not null and deleted_at is null
union all
select '⑤ 每一筆都查得到供應商',
       case when count(*) filter (where r.supplier_id is null) = 0 then '✅ ' || count(*) || ' 筆' else '⚪ ' || count(*) filter (where r.supplier_id is null) || ' 筆的進貨單沒填供應商' end
  from fin_entries e join inv_receipts r on r.id = e.receipt_id where e.deleted_at is null
union all
select '⑥ 三支函式：各一支、登入的人叫得動、已改好',
       case when count(*) = 3 and bool_and(has_function_privilege('authenticated', p.oid, 'execute'))
             and bool_and(case p.proname when 'admin_fin_range_tx' then pg_get_functiondef(p.oid) like '%''supplier'', (select s.name%'
                               else pg_get_functiondef(p.oid) not like '%coalesce(v_sup || ''：''%' end)
            then '✅ 3 支' else '🔴 有一支不對' end
  from pg_proc p where p.pronamespace = 'public'::regnamespace and p.prokind = 'f'
   and p.proname in ('admin_inv_receipt_post_tx', 'admin_inv_return_save_tx', 'admin_fin_range_tx')
union all
select '⑦ 舉例', (select string_agg(note, ' ／ ') from (select note from fin_entries where receipt_id is not null and deleted_at is null order by entry_date desc, created_at desc limit 3) x);
