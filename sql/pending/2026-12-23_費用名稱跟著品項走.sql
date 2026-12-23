-- 進貨單來的費用，名稱跟著品項走、不能在費用明細改（2026-12-23 使用者：「沒有跟品項同步，是不是要鎖起來」）
--   ① _inv_entry_name(費用)：用這一筆費用底下的進貨明細組出名稱（一張單同一個細項可能有好幾筆費用，所以照費用組，不照單子）
--   ② 品項改名或改單位 ⇒ 觸發器把用到它的進貨明細、費用名稱一起改。日期、金額不動，已結算的月份也照改（只是名字）
--   ③ admin_fin_save_entry_tx：進貨單來的，名稱有改就擋；只有「一行、而且沒有品項」的（原子筆、會員卡這類，別的地方改不到）照樣可以改，明細跟著改
--   ④ admin_fin_range_tx 的 receipt 多回 name_lock：畫面要不要鎖名稱
--   ⑤ 現在就同步一次：「鑰匙圈」→「MAYU 鑰匙圈」；兩筆「衛生紙（包數不明）、擦手紙 1 串」的括號搬到備註
-- 對不上就整份中止，什麼都不改；重跑也會中止。
create or replace function public._inv_entry_name(p_entry uuid)
returns text language sql stable security definer set search_path to 'public' as $function$
  select string_agg(
           case when i.id is null or l.note like '%不明%' then btrim(regexp_replace(l.note, '（[^（）]*(不明|運費)[^（）]*）', '', 'g'))
                else (case when r.is_history and l.note is not null then l.note else i.name end)
                     || ' ' || public._inv_po_qty(l.qty) || ' ' || i.unit end, '、' order by l.line_no)
    from inv_receipt_lines l
    join inv_receipts r on r.id = l.receipt_id
    left join inv_items i on i.id = l.item_id
   where l.fin_entry_id = p_entry;
$function$;
revoke execute on function public._inv_entry_name(uuid) from public, anon, authenticated;

create index if not exists ix_inv_receipt_lines_fin_entry on public.inv_receipt_lines (fin_entry_id) where fin_entry_id is not null;

create or replace function public._inv_item_rename_sync()
returns trigger language plpgsql security definer set search_path to 'public' as $function$
begin
  -- 補登的舊單子，明細上另外寫了品名：跟舊名稱一樣的才改（寫得更細的，例如「零食」底下的「餅乾」，留著）
  update inv_receipt_lines
     set note = left(new.name || substr(note, char_length(old.name) + 1), 100)
   where item_id = new.id and (note = old.name or note like replace(replace(old.name, '%', '\%'), '_', '\_') || '（%不明）');
  update fin_entries e
     set note = left(public._inv_entry_name(e.id), 200), updated_at = now()
   where e.deleted_at is null and e.receipt_id is not null
     and e.id in (select l.fin_entry_id from inv_receipt_lines l where l.item_id = new.id and l.fin_entry_id is not null)
     and e.note is distinct from left(public._inv_entry_name(e.id), 200);
  return null;
end $function$;
revoke execute on function public._inv_item_rename_sync() from public, anon, authenticated;
create trigger trg_inv_items_rename_sync after update of name, unit on public.inv_items
  for each row when (old.name is distinct from new.name or old.unit is distinct from new.unit)
  execute function public._inv_item_rename_sync();

do $$
declare
  v text; a text; v_n int; v_s0 bigint; v_s1 bigint; v_bad int;
begin
  select sum(amount) into v_s0 from fin_entries where deleted_at is null and kind = 'expense';

  -- ③ 登記與修改
  v := replace(pg_get_functiondef('public.admin_fin_save_entry_tx(uuid,uuid,date,text,bigint,text,boolean,uuid,text,text)'::regprocedure), E'\r', '');
  a := E'金額、細項與日期請到「採購與進貨」作廢重開'');\n    end if;\n';
  if (length(v) - length(replace(v, a, ''))) <> length(a) then raise exception '登記費用那支對不上，整份不做'; end if;
  execute replace(v, a, a || $x$    -- 2026-12-23 名稱跟著品項走：只有一行、沒有品項的才能在這裡改，明細跟著改
    if v_note is distinct from v_old.note then
      if (select count(*) <> 1 or bool_or(l.item_id is not null) from inv_receipt_lines l where l.fin_entry_id = p_id) then
        return jsonb_build_object('ok', false, 'reason', 'name_locked', 'message', '這筆是進貨單來的，名稱跟著品項走，請到「建立品項」改名稱');
      end if;
      if v_note is null then
        return jsonb_build_object('ok', false, 'reason', 'no_name', 'message', '進貨單來的費用，名稱不能空白');
      end if;
      update inv_receipt_lines set note = left(v_note, 100) where fin_entry_id = p_id;
    end if;
$x$);

  -- ④ 清單
  v := replace(pg_get_functiondef('public.admin_fin_range_tx(uuid,date,date)'::regprocedure), E'\r', '');
  a := $x$'doc_no', rc.doc_no, 'supplier', sp.name)$x$;
  if (length(v) - length(replace(v, a, ''))) <> length(a) then raise exception '費用清單那支對不上，整份不做'; end if;
  execute replace(v, a, $x$'doc_no', rc.doc_no, 'supplier', sp.name,
                                                       'name_lock', (select count(*) <> 1 or bool_or(l.item_id is not null) from inv_receipt_lines l where l.fin_entry_id = e.id))$x$);

  -- ⑤ 現在就同步一次
  update inv_receipt_lines l set note = i.name from inv_items i
   where i.id = l.item_id and i.name = 'MAYU 鑰匙圈' and l.note = '鑰匙圈';
  get diagnostics v_n = row_count;
  if v_n <> 1 then raise exception '鑰匙圈明細對到 % 行（應該是 1）', v_n; end if;
  update fin_entries set memo = '衛生紙包數不明' where deleted_at is null and receipt_id is not null and memo is null and note like '衛生紙（包數不明）、擦手紙%';
  get diagnostics v_n = row_count;
  if v_n <> 2 then raise exception '衛生紙那兩筆對到 % 筆（應該是 2）', v_n; end if;
  update fin_entries e set note = left(public._inv_entry_name(e.id), 200), updated_at = now()
   where e.deleted_at is null and e.receipt_id is not null and e.note is distinct from left(public._inv_entry_name(e.id), 200);
  get diagnostics v_n = row_count;
  if v_n > 5 then raise exception '要改名稱的有 % 筆，比預期（3 筆）多太多，整份不做', v_n; end if;

  select count(*) into v_bad from fin_entries where deleted_at is null and receipt_id is not null and btrim(coalesce(note, '')) = '';
  select sum(amount) into v_s1 from fin_entries where deleted_at is null and kind = 'expense';
  if v_bad > 0 or v_s0 <> v_s1 then raise exception '有名稱變空白或金額變了，整份不做'; end if;

  -- 試一次改名會不會同步（改完立刻改回來）
  update inv_items set name = '鑰匙圈測試' where name = 'MAYU 鑰匙圈';
  if not exists (select 1 from fin_entries where deleted_at is null and note = '鑰匙圈測試 1,000 個') then raise exception '改名沒有同步到費用，整份不做'; end if;
  update inv_items set name = 'MAYU 鑰匙圈' where name = '鑰匙圈測試';
end $$;

-- 驗證（單一 SELECT）
select '① 每一筆進貨單來的費用，名稱都跟品項一樣' as 檢查,
       case when count(*) filter (where note is distinct from left(public._inv_entry_name(id), 200)) = 0 then '✅ ' else '🔴 ' end || count(*) || ' 筆' as 結果
  from fin_entries where deleted_at is null and receipt_id is not null
union all
select '② 鑰匙圈同步好了', case when count(*) = 1 then '✅' else '🔴' end from fin_entries where deleted_at is null and note = 'MAYU 鑰匙圈 1,000 個' and amount = 14880
union all
select '③ 改名的觸發器在、試改過會同步而且改回來了', case when exists (select 1 from pg_trigger where tgname = 'trg_inv_items_rename_sync' and tgenabled = 'O') and not exists (select 1 from inv_items where name = '鑰匙圈測試') then '✅' else '🔴' end
union all
select '④ 登記費用、清單兩支改好了，登入的人叫得動', case when count(*) = 2 and bool_and((pg_get_functiondef(p.oid) like '%name_locked%' or pg_get_functiondef(p.oid) like '%name_lock%') and has_function_privilege('authenticated', p.oid, 'execute')) then '✅' else '🔴' end
  from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('admin_fin_save_entry_tx', 'admin_fin_range_tx')
union all
select '⑤ 新的兩支前端叫不到', case when count(*) = 2 and bool_and(not has_function_privilege('authenticated', p.oid, 'execute') and not has_function_privilege('anon', p.oid, 'execute')) then '✅' else '🔴' end
  from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('_inv_entry_name', '_inv_item_rename_sync');
