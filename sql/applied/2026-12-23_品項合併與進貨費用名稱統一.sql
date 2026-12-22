/* ============================================================
   名稱統一：合併重複的湯匙、進貨單帶進每月費用的名稱一律寫數量
   2026-12-23 使用者：「好」；之後補充「沙茶醬分大小罐、番茄醬醬油品牌可能不一樣」⇒ 醬料都不併

   ① 免洗湯匙 → 元寶彎湯匙PS（都是一包 45），舊紀錄 2 行接過去，舊品項刪掉
      沙茶醬、醬油、番茄醬、辣椒醬：舊帳不知道牌子與大小 ⇒ 維持原名，跟有品牌的分開；只把預設供應商從合懋改成旺來昌
   ② 新函式 _inv_receipt_names(進貨單, 細項)：「水餃 10 包、…」全系統唯一一份
        · 數字有千分位（同 _inv_po_qty）；寫「包數不明」的照原樣；舊帳有另外寫名稱的（餅乾、鍋具…）用那個名稱
   ③ 入庫函式 admin_inv_receipt_post_tx 改叫它（原本算庫存的不寫數量，不算庫存的才寫）；其他邏輯一個字都沒動
   ④ 現有的每月費用照同一支重寫（約 292 筆）；大順店紙杯後面的「（含運費 N）」保留
   · 只改名稱：日期、金額、數量、細項都不動
   🔴 對不上就整份中止。重跑也會中止。
   ============================================================ */

-- ② 名稱只有這一份
create or replace function public._inv_receipt_names(p_receipt uuid, p_category text)
returns text language sql stable security definer set search_path to 'public' as $function$
  select string_agg(
           case when i.id is null or l.note like '%不明%' then l.note
                else (case when r.is_history and l.note is not null then l.note else i.name end)
                     || ' ' || public._inv_po_qty(l.qty) || ' ' || i.unit end, '、' order by l.line_no)
    from inv_receipt_lines l
    join inv_receipts r on r.id = l.receipt_id
    left join inv_items i on i.id = l.item_id
   where l.receipt_id = p_receipt and l.category_code = p_category;
$function$;
revoke execute on function public._inv_receipt_names(uuid, text) from public, anon, authenticated;

create temp table _chk (k text primary key, v bigint);

do $$
declare
  v_org uuid := '11111111-1111-1111-1111-111111111111';
  v_owner uuid := (select id from staff where role = 'owner' and auth_uid is not null and deleted_at is null limit 1);
  p record; v_old uuid; v_new uuid; v_n int; v_lines int := 0; v_def text; v_from text; v_to text;
begin
  insert into _chk select 'sum', sum(amount) from fin_entries where source = 'receipt' and deleted_at is null;
  insert into _chk select 'cnt', count(*) from fin_entries where source = 'receipt' and deleted_at is null;
  insert into _chk select 'qty', sum(qty)::bigint from inv_receipt_lines;

  -- ① 合併
  for p in select * from (values ('免洗湯匙', '元寶彎湯匙PS')) v(o, n) loop
    select id into v_old from inv_items where org_id = v_org and name = p.o;
    select id into v_new from inv_items where org_id = v_org and name = p.n;
    if v_old is null or v_new is null then raise exception '找不到品項：% 或 %', p.o, p.n; end if;
    if (select unit || cost_category from inv_items where id = v_old) <> (select unit || cost_category from inv_items where id = v_new) then
      raise exception '% 跟 % 的單位或細項不一樣', p.o, p.n; end if;
    update inv_receipt_lines set item_id = v_new, note = case when note = p.o then p.n else note end where item_id = v_old;
    get diagnostics v_n = row_count;
    v_lines := v_lines + v_n;
    delete from inv_items where id = v_old;   -- 還有別的資料指著它就會被外鍵擋下、整份中止
  end loop;
  if v_lines <> 2 then raise exception '接過去的明細是 % 行（應該是 2）', v_lines; end if;

  update inv_items set supplier_id = (select id from inv_suppliers where org_id = v_org and name = '旺來昌'), updated_at = now(), updated_by_staff_id = v_owner
   where org_id = v_org and name in ('沙茶醬', '醬油', '番茄醬', '辣椒醬');

  -- ③ 入庫函式：只換組名稱的那一段
  v_from := 'string_agg(coalesce(i.name || case when l.kind = ''expense'' then '' '' || trim_scale(l.qty) || '' '' || i.unit else '''' end, l.note), ''、'' order by l.line_no) names';
  v_to   := 'public._inv_receipt_names(v_id, l.category_code) names';
  v_def  := pg_get_functiondef('public.admin_inv_receipt_post_tx'::regproc);
  if (length(v_def) - length(replace(v_def, v_from, ''))) <> length(v_from) then raise exception '入庫函式裡組名稱的那一段跟預期不一樣'; end if;
  execute replace(v_def, v_from, v_to);

  -- ④ 現有的重寫
  update fin_entries e
     set note = x.nw, updated_at = now(), updated_by_staff_id = v_owner
    from (select f.id, left(coalesce(s.name || '：', '') || public._inv_receipt_names(r.id, f.category_code)
                            || coalesce(substring(f.note from '（含運費 [0-9,]+）$'), ''), 200) nw
            from fin_entries f join inv_receipts r on r.id = f.receipt_id left join inv_suppliers s on s.id = r.supplier_id
           where f.source = 'receipt' and f.deleted_at is null) x
   where x.id = e.id and x.nw is not null and x.nw <> e.note;
  get diagnostics v_n = row_count;
  insert into _chk values ('chg', v_n);
end $$;

-- 驗證（單一 SELECT）
select * from (values
  (1, '湯匙併好了，四種醬料還在而且是旺來昌', (select string_agg(i.name || ' ' || s.name, '、' order by i.name) from inv_items i join inv_suppliers s on s.id = i.supplier_id where i.name in ('元寶彎湯匙PS', '沙茶醬', '醬油', '番茄醬', '辣椒醬')),
      not exists (select 1 from inv_items where name = '免洗湯匙')
      and (select count(*) = 3 from inv_receipt_lines l join inv_items i on i.id = l.item_id where i.name = '元寶彎湯匙PS')
      and (select count(*) = 4 from inv_items i join inv_suppliers s on s.id = i.supplier_id where i.name in ('沙茶醬', '醬油', '番茄醬', '辣椒醬') and s.name = '旺來昌')),
  (2, '改了幾筆名稱', (select v || ' 筆' from _chk where k = 'chg'), (select v between 285 and 300 from _chk where k = 'chg')),
  (3, '每一筆名稱都有數量（包數不明、沒品項的除外）',
      (select string_agg(note, '／') from (select note from fin_entries where source = 'receipt' and deleted_at is null and note ~ '水餃|紙杯' order by entry_date desc limit 3) z),
      not exists (select 1 from fin_entries where source = 'receipt' and deleted_at is null and note !~ ' [0-9.,]+ [^ ]+' and note !~ '不明|散裝麵')
      and not exists (select 1 from fin_entries where source = 'receipt' and deleted_at is null and note ~ ' [0-9]{4,} ')),
  (4, '金額、筆數、數量都沒動', (select sum(amount) || ' 元 ' || count(*) || ' 筆' from fin_entries where source = 'receipt' and deleted_at is null),
      (select sum(amount) = (select v from _chk where k = 'sum') and count(*) = (select v from _chk where k = 'cnt') from fin_entries where source = 'receipt' and deleted_at is null)
      and (select sum(qty)::bigint = (select v from _chk where k = 'qty') from inv_receipt_lines)),
  (5, '入庫函式改好了、一個版本、前端照樣叫得動', (select count(*) || ' 個版本' from pg_proc where pronamespace = 'public'::regnamespace and proname = 'admin_inv_receipt_post_tx'),
      (select count(*) = 1 and bool_and(pg_get_functiondef(oid) ~ '_inv_receipt_names\(v_id' and has_function_privilege('authenticated', oid, 'execute') and not has_function_privilege('anon', oid, 'execute') and prosecdef)
         from pg_proc where pronamespace = 'public'::regnamespace and proname = 'admin_inv_receipt_post_tx')),
  (6, '組名稱的函式前端叫不到', (select case when has_function_privilege('authenticated', oid, 'execute') then '叫得到' else '叫不到' end from pg_proc where pronamespace = 'public'::regnamespace and proname = '_inv_receipt_names'),
      (select not has_function_privilege('authenticated', oid, 'execute') and not has_function_privilege('anon', oid, 'execute') from pg_proc where pronamespace = 'public'::regnamespace and proname = '_inv_receipt_names'))
) v(序, 檢查, 實際, 通過);
