/* ============================================================
   非庫存也有數量、單位、進價紀錄（2026-12-13 使用者：「但我是買了2把，他沒數量可以選」
     「我日後可以統計青江菜平均價格嗎」「我可以列出青江菜供應商有哪些商品嗎」）

   inv_items.is_stock   true ＝ 庫存（有數量、要盤點）；false ＝ 非庫存（青江菜、醬油、紙杯：只記每次買多少、多少錢）
   進貨單／採購單的 expense 行可以帶 qty＋unit（或 item_id）：
     有帶 ⇒ 用名稱認得這個東西，沒有就自動建一個非庫存品項，行上記 item_id 與數量
     沒帶 ⇒ 跟以前一樣只有文字
   🔴 非庫存一律不寫 inv_moves（不影響庫存數量、金額、盤點、損耗）
   新：admin_inv_buys_tx（進價紀錄、依供應商買過的東西都讀它）

   既有函式用「剛好一處才換」的方式改（pg_temp._patch）；有一處對不上就整份回滾
   ============================================================ */

alter table public.inv_items add column is_stock boolean not null default true;
comment on column public.inv_items.is_stock is 'true＝庫存（有數量、要盤點）；false＝非庫存，只記進價與數量，不算剩多少、不寫 inv_moves';
alter table public.inv_items drop constraint inv_items_kind_check;
alter table public.inv_items add constraint inv_items_kind_check check (kind = any (array['food','drink','snack','merch','supply']));
alter table public.inv_receipt_lines drop constraint inv_receipt_lines_item;
alter table public.inv_receipt_lines add constraint inv_receipt_lines_item check (kind = 'expense' or item_id is not null);
alter table public.inv_receipt_lines drop constraint inv_receipt_lines_qty;
alter table public.inv_receipt_lines add constraint inv_receipt_lines_qty check (item_id is null or (qty is not null and qty > 0));
alter table public.inv_po_lines drop constraint inv_po_lines_item;
alter table public.inv_po_lines add constraint inv_po_lines_item check (kind = 'expense' or item_id is not null);

/* 非庫存那一行檢查：對的回 null，不對回錯誤（進貨單與採購單共用一份） */
create or replace function public._inv_misc_check(p_org uuid, l jsonb, p_no int)
returns jsonb language plpgsql stable security definer set search_path to 'public' as $function$
declare
  v_name text := btrim(coalesce(l->>'note', ''));
  v_qty  numeric := nullif(l->>'qty', '')::numeric;
  v_id   uuid := nullif(l->>'item_id', '')::uuid;
  it     inv_items%rowtype;
begin
  if v_id is not null then
    select * into it from inv_items where id = v_id and org_id = p_org and not is_stock;
    if not found then
      return jsonb_build_object('ok', false, 'reason', 'bad_item', 'message', '第 ' || p_no || ' 行：找不到這個非庫存品項');
    end if;
  else
    select * into it from inv_items where org_id = p_org and lower(btrim(name)) = lower(v_name);
    if found and it.is_stock then
      return jsonb_build_object('ok', false, 'reason', 'use_stock', 'message', '「' || it.name || '」是庫存品項，請加在「庫存」那一段');
    end if;
  end if;
  if v_qty is null and v_id is null then return null; end if;   -- 只打文字的舊寫法
  if v_qty is null or v_qty <= 0 then
    return jsonb_build_object('ok', false, 'reason', 'bad_qty', 'message', '第 ' || p_no || ' 行：「' || v_name || '」的數量要大於 0');
  end if;
  if it.id is null and (char_length(btrim(coalesce(l->>'unit', ''))) not between 1 and 6) then
    return jsonb_build_object('ok', false, 'reason', 'bad_unit', 'message', '第 ' || p_no || ' 行：「' || v_name || '」的單位要填（例：把、瓶、包）');
  end if;
  if it.id is null and char_length(v_name) > 40 then
    return jsonb_build_object('ok', false, 'reason', 'bad_name', 'message', '第 ' || p_no || ' 行：名稱最多 40 個字');
  end if;
  return null;
end $function$;

/* 非庫存那一行是哪個品項：有數量才認；同名的沿用，沒有就建一個。沒有數量回 null */
create or replace function public._inv_misc_item(p_org uuid, p_staff uuid, l jsonb)
returns uuid language plpgsql security definer set search_path to 'public' as $function$
declare
  v_name text := btrim(coalesce(l->>'note', ''));
  v_id   uuid := nullif(l->>'item_id', '')::uuid;
begin
  if nullif(l->>'qty', '') is null then return null; end if;
  if v_id is null then
    select id into v_id from inv_items where org_id = p_org and lower(btrim(name)) = lower(v_name) and not is_stock;
  end if;
  if v_id is null then
    insert into inv_items (org_id, name, kind, unit, cost_category, is_stock, created_by_staff_id, updated_by_staff_id)
    values (p_org, v_name, case l->>'category_code' when 'cogs_food' then 'food' when 'cogs_drink' then 'drink' when 'cogs_snack' then 'snack'
                                                    when 'cogs_merch' then 'merch' else 'supply' end,
            btrim(l->>'unit'), l->>'category_code', false, p_staff, p_staff)
    returning id into v_id;
  end if;
  return v_id;
end $function$;
revoke execute on function public._inv_misc_check(uuid, jsonb, int) from public, anon, authenticated;
revoke execute on function public._inv_misc_item(uuid, uuid, jsonb) from public, anon, authenticated;

/* 買過的每一行（已入庫的）：進價紀錄（p_item）與「依供應商」的買過的東西（期間）共用 */
create or replace function public.admin_inv_buys_tx(p_store uuid, p_from date default null, p_to date default null, p_item uuid default null)
returns jsonb language plpgsql stable security definer set search_path to 'public' as $function$
declare v_org uuid := public.current_org_id();
begin
  if not public._inv_can(p_store) then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部與這間店的店長可以查看進貨');
  end if;
  return jsonb_build_object('ok', true, 'rows', (
    select coalesce(jsonb_agg(to_jsonb(x) - 'ord' order by x.date desc, x.ord desc), '[]'::jsonb)
      from (select r.received_on as date, r.doc_no, r.id as receipt_id, r.supplier_id, p.name as supplier, l.item_id,
                   coalesce(i.name, l.note) as name, i.unit, l.qty, l.amount, r.created_at as ord
              from inv_receipt_lines l
              join inv_receipts r on r.id = l.receipt_id
              left join inv_items i on i.id = l.item_id
              left join inv_suppliers p on p.id = r.supplier_id
             where r.org_id = v_org and r.store_id = p_store and r.status = 'posted'
               and (p_item is null or l.item_id = p_item)
               and (p_from is null or r.received_on >= p_from) and (p_to is null or r.received_on <= p_to)
             order by r.received_on desc, r.created_at desc limit 2000) x));
end $function$;
revoke execute on function public.admin_inv_buys_tx(uuid, date, date, uuid) from public, anon;
grant  execute on function public.admin_inv_buys_tx(uuid, date, date, uuid) to authenticated;

/* ── 改既有函式 ── */
create function pg_temp._patch(p_fn regprocedure, p_old text, p_new text) returns void language plpgsql as $p$
declare
  d text := replace(pg_get_functiondef(p_fn), chr(13), '');
  o text := replace(p_old, chr(13), '');
  n int;
begin
  n := (length(d) - length(replace(d, o, ''))) / length(o);
  if n <> 1 then raise exception '對不上（% 處）：% ← %', n, p_fn, left(o, 80); end if;
  execute replace(d, o, replace(p_new, chr(13), ''));
end $p$;

do $$
declare
  rp regprocedure := 'public.admin_inv_receipt_post_tx(uuid,uuid,date,text,text,jsonb,uuid,text)'::regprocedure;
  po regprocedure := 'public.admin_inv_po_save_tx(uuid,uuid,date,date,text,jsonb)'::regprocedure;
  d  text;
begin
  -- 進貨單
  perform pg_temp._patch(rp, $q$  v_got     bigint;
begin$q$, $q$  v_got     bigint;
  v_chk     jsonb;
  v_item    uuid;      -- 非庫存那一行的品項（有打數量才有）
begin$q$);
  perform pg_temp._patch(rp, $q$::uuid and org_id = v_org and is_active;$q$, $q$::uuid and org_id = v_org and is_active and is_stock;$q$);
  perform pg_temp._patch(rp, $q$' 行：費用要寫買了什麼（例：紙杯 1,000 個）');
      end if;$q$, $q$' 行：費用要寫買了什麼（例：紙杯 1,000 個）');
      end if;
      v_chk := public._inv_misc_check(v_org, l, v_n);
      if v_chk is not null then return v_chk; end if;$q$);
  perform pg_temp._patch(rp, $q$         or (v_kind = 'item' and v_pl.item_id <> it.id) then$q$, $q$         or (v_kind = 'item' and v_pl.item_id <> it.id)
         or (v_kind = 'expense' and v_pl.item_id is not null and v_pl.item_id is distinct from nullif(l->>'item_id', '')::uuid) then$q$);
  perform pg_temp._patch(rp, $q$    v_lnote := nullif(left(btrim(coalesce(l->>'note', '')), 100), '');$q$, $q$    v_lnote := nullif(left(btrim(coalesce(l->>'note', '')), 100), '');
    v_item := null;$q$);
  perform pg_temp._patch(rp, $q$      insert into inv_receipt_lines (org_id, receipt_id, line_no, kind, qty, amount, category_code, note, po_line_id)
      values (v_org, v_id, v_n, 'expense', null, v_amt, l->>'category_code', v_lnote, nullif(l->>'po_line_id', '')::uuid);$q$,
  $q$      v_item := public._inv_misc_item(v_org, v_staff, l);
      v_qty := case when v_item is not null then (l->>'qty')::numeric end;
      if v_item is not null then
        update inv_items set buy_price = round(coalesce((l->>'net')::numeric * 1.05, v_amt) / v_qty, 6), buy_tax = p_tax
         where id = v_item and not exists (select 1 from inv_receipt_lines pl join inv_receipts pr on pr.id = pl.receipt_id
                                            where pl.item_id = v_item and pr.status = 'posted' and pr.received_on > p_date);
      end if;
      insert into inv_receipt_lines (org_id, receipt_id, line_no, kind, item_id, qty, amount, category_code, note, po_line_id)
      values (v_org, v_id, v_n, 'expense', v_item, v_qty, v_amt, l->>'category_code', v_lnote, nullif(l->>'po_line_id', '')::uuid);$q$);
  perform pg_temp._patch(rp, $q$case when v_kind = 'item' then v_qty else 1 end$q$, $q$case when v_kind = 'item' or v_item is not null then v_qty else 1 end$q$);
  perform pg_temp._patch(rp, $q$string_agg(coalesce(i.name, l.note), '、' order by l.line_no) names$q$,
    $q$string_agg(coalesce(i.name || case when l.kind = 'expense' then ' ' || trim_scale(l.qty) || ' ' || i.unit else '' end, l.note), '、' order by l.line_no) names$q$);

  -- 採購單
  perform pg_temp._patch(po, $q$  v_amtn   numeric;
$q$, $q$  v_amtn   numeric;
  v_chk    jsonb;
  v_item   uuid;
$q$);
  perform pg_temp._patch(po, $q$::uuid and org_id = v_org and is_active;$q$, $q$::uuid and org_id = v_org and is_active and is_stock;$q$);
  perform pg_temp._patch(po, $q$' 行：寫一下要叫什麼（例：雞蛋 2 盒）');
      end if;$q$, $q$' 行：寫一下要叫什麼（例：雞蛋）');
      end if;
      v_chk := public._inv_misc_check(v_org, l, v_n);
      if v_chk is not null then return v_chk; end if;$q$);
  perform pg_temp._patch(po, $q$      insert into inv_po_lines (org_id, po_id, line_no, kind, qty, amount, category_code, note)
      values (v_org, v_id, v_n, 'expense', 1, $q$, $q$      v_item := public._inv_misc_item(v_org, v_staff, l);
      insert into inv_po_lines (org_id, po_id, line_no, kind, item_id, qty, amount, category_code, note)
      values (v_org, v_id, v_n, 'expense', v_item, case when v_item is not null then (l->>'qty')::numeric else 1 end, $q$);

  -- 作廢：採購單「已收到」扣回照數量；盤點、損耗只認庫存；總覽多回兩格
  perform pg_temp._patch('public.admin_inv_receipt_void_tx(uuid,text)'::regprocedure, $q$sum(case when kind = 'item' then qty else 1 end) q$q$, $q$sum(case when item_id is not null then qty else 1 end) q$q$);
  perform pg_temp._patch('public.admin_inv_count_start_tx(uuid,text)'::regprocedure, $q$where org_id = v_org and is_active and (v_scope$q$, $q$where org_id = v_org and is_active and is_stock and (v_scope$q$);
  perform pg_temp._patch('public.admin_inv_count_start_tx(uuid,text)'::regprocedure, $q$where i.org_id = v_org and i.is_active and (v_scope$q$, $q$where i.org_id = v_org and i.is_active and i.is_stock and (v_scope$q$);
  perform pg_temp._patch('public.admin_inv_waste_tx(uuid,uuid,numeric,text,text)'::regprocedure, $q$where id = p_item and org_id = v_org;$q$, $q$where id = p_item and org_id = v_org and is_stock;$q$);
  perform pg_temp._patch('public.admin_inv_overview_tx(uuid)'::regprocedure, $q$'active', i.is_active, 'sort', i.sort,$q$, $q$'active', i.is_active, 'is_stock', i.is_stock, 'buy_avg', rc.buy_avg, 'sort', i.sort,$q$);
  perform pg_temp._patch('public.admin_inv_overview_tx(uuid)'::regprocedure, $q$(select max(r.received_on) last_on from$q$, $q$(select max(r.received_on) last_on, sum(l.amount) / nullif(sum(l.qty), 0) buy_avg from$q$);

  -- 品項存檔：多一個 p_stock（不給＝不變；新增時預設庫存）。簽名變了 ⇒ 先刪舊的、重新授權
  d := replace(pg_get_functiondef('public.admin_inv_item_save_tx(uuid,text,text,text,text,numeric,text,text,text,text,boolean)'::regprocedure), chr(13), '');
  if d !~ 'p_active boolean\)' or d !~ '''snack'', ''merch''\) then' or d !~ 'note, is_active,\n' or d !~ 'coalesce\(p_active, true\), v_staff' or d !~ 'is_active = coalesce\(p_active, is_active\),'
     or d !~ 'if p_id is null then\n    insert' then raise exception '品項存檔那支對不上'; end if;
  drop function public.admin_inv_item_save_tx(uuid,text,text,text,text,numeric,text,text,text,text,boolean);
  d := replace(d, 'p_active boolean)', 'p_active boolean, p_stock boolean DEFAULT NULL::boolean)');
  d := replace(d, '''snack'', ''merch'') then', '''snack'', ''merch'', ''supply'') then');
  d := replace(d, '（食材、飲料原料、零食、周邊）', '（食材、飲料原料、零食、周邊、用品）');
  d := replace(d, 'note, is_active,' || chr(10), 'note, is_active, is_stock,' || chr(10));
  d := replace(d, 'coalesce(p_active, true), v_staff', 'coalesce(p_active, true), coalesce(p_stock, true), v_staff');
  d := replace(d, 'is_active = coalesce(p_active, is_active),', 'is_active = coalesce(p_active, is_active), is_stock = coalesce(p_stock, is_stock),');
  d := replace(d, 'if p_id is null then' || chr(10) || '    insert', $q$if p_id is not null and p_stock = false and exists (select 1 from inv_items where id = p_id and is_stock)
     and (exists (select 1 from inv_moves where item_id = p_id)
          or exists (select 1 from inv_count_lines cl join inv_counts c on c.id = cl.count_id where cl.item_id = p_id and c.status = 'draft')) then
    return jsonb_build_object('ok', false, 'reason', 'has_moves', 'message', '「' || v_name || '」已經有庫存紀錄（或正在盤點），不能改成非庫存。不想再盤它，請停用');
  end if;
  if p_id is null then
    insert$q$);
  execute d;
end $$;
revoke execute on function public.admin_inv_item_save_tx(uuid,text,text,text,text,numeric,text,text,text,text,boolean,boolean) from public, anon;
grant  execute on function public.admin_inv_item_save_tx(uuid,text,text,text,text,numeric,text,text,text,text,boolean,boolean) to authenticated;

/* ── 用老闆的身分整套跑一次，量完退回（一筆都不留） ── */
do $$
declare
  v_owner uuid := (select auth_uid from staff where role = 'owner' and auth_uid is not null and deleted_at is null limit 1);
  v_store uuid := '22222222-2222-2222-2222-222222222222'::uuid;
  v_today date := (now() at time zone 'Asia/Taipei')::date;
  v_stock inv_items%rowtype;
  v_sup uuid; v_mis uuid; v_mv bigint; v_rc uuid; v_po uuid; v_pl uuid;
  j jsonb; k jsonb;
  a text := '⚪ 沒跑到'; b text := '⚪ 沒跑到'; c text := '⚪ 沒跑到'; e text := '⚪ 沒跑到'; f text := '⚪ 沒跑到'; g text := '⚪ 沒跑到';
begin
  begin
    perform set_config('request.jwt.claims', jsonb_build_object('sub', v_owner, 'role', 'authenticated')::text, true);
    select i.* into v_stock from inv_items i where i.is_stock and i.is_active and exists (select 1 from inv_moves m where m.item_id = i.id) limit 1;
    select id into v_sup from inv_suppliers where is_active limit 1;
    v_mv := (select count(*) from inv_moves);
    -- ⓐ 第一次打新東西：自動建成非庫存；只打文字的照舊
    j := public.admin_inv_receipt_post_tx(v_store, v_sup, v_today, null, null, jsonb_build_array(
      jsonb_build_object('kind','expense','category_code','cogs_food','note','測試青菜','qty',2,'unit','把','amount',25),
      jsonb_build_object('kind','expense','category_code','cogs_food','note','測試只有文字','amount',10)), null, 'exempt');
    v_rc := (j->>'id')::uuid;
    select id into v_mis from inv_items where name = '測試青菜' and not is_stock;
    a := coalesce(j->>'message', '建品項 ' || (v_mis is not null) || '、單價 ' || (select trim_scale(buy_price) from inv_items where id = v_mis)
         || '、每月費用「' || (select string_agg(note, '／') from fin_entries where receipt_id = v_rc) || '」');
    -- ⓑ 再買一次（用名稱認得），平均 = 70 ÷ 5
    j := public.admin_inv_receipt_post_tx(v_store, null, v_today, null, null, jsonb_build_array(
      jsonb_build_object('kind','expense','category_code','cogs_food','note','測試青菜','qty',3,'amount',45)), null, 'exempt');
    k := public.admin_inv_buys_tx(v_store, null, null, v_mis);
    b := coalesce(j->>'message', '紀錄 ' || jsonb_array_length(k->'rows') || ' 次、平均 '
         || (select trim_scale(round((x->>'buy_avg')::numeric, 2)) from jsonb_array_elements(public.admin_inv_overview_tx(v_store)->'items') x where x->>'id' = v_mis::text)
         || '、庫存異動多 ' || ((select count(*) from inv_moves) - v_mv));
    -- ⓒ 該擋的
    c := (public.admin_inv_receipt_post_tx(v_store, null, v_today, null, null, jsonb_build_array(jsonb_build_object('kind','expense','category_code','cogs_food','note',v_stock.name,'qty',1,'unit','袋','amount',10)), null, 'exempt')->>'reason')
      || ' ' || (public.admin_inv_receipt_post_tx(v_store, null, v_today, null, null, jsonb_build_array(jsonb_build_object('kind','expense','category_code','cogs_food','note','測試沒單位','qty',1,'amount',10)), null, 'exempt')->>'reason')
      || ' ' || (public.admin_inv_receipt_post_tx(v_store, null, v_today, null, null, jsonb_build_array(jsonb_build_object('kind','item','item_id',v_mis,'qty',1,'amount',10)), null, 'exempt')->>'reason')
      || ' ' || (public.admin_inv_waste_tx(v_store, v_mis, 1, 'expired')->>'reason')
      || ' ' || (public.admin_inv_item_save_tx(v_stock.id, v_stock.name, v_stock.kind, v_stock.unit, v_stock.buy_unit, v_stock.buy_ratio, v_stock.cost_category, v_stock.count_cycle, v_stock.location, v_stock.note, true, false)->>'reason');
    -- ⓓ 採購單叫非庫存 → 收貨 → 作廢
    j := public.admin_inv_po_save_tx(v_store, v_sup, v_today, null, null, jsonb_build_array(jsonb_build_object('kind','expense','category_code','cogs_food','note','測試青菜','qty',4,'amount',60)));
    v_po := (j->>'id')::uuid;
    select id into v_pl from inv_po_lines where po_id = v_po;
    j := public.admin_inv_receipt_post_tx(v_store, v_sup, v_today, null, null, jsonb_build_array(
      jsonb_build_object('kind','expense','category_code','cogs_food','note','測試青菜','item_id',v_mis,'qty',3,'amount',45,'po_line_id',v_pl)), v_po, 'exempt');
    e := coalesce(j->>'message', '收 3 把 ' || (select status from inv_pos where id = v_po));
    k := public.admin_inv_receipt_void_tx((j->>'id')::uuid, '測試');
    e := e || '、作廢後 ' || (select p.status || ' 收到 ' || trim_scale(l.received_qty) from inv_pos p join inv_po_lines l on l.po_id = p.id where p.id = v_po);
    -- ⓔ 盤點不會出現非庫存；庫存品項照樣入庫
    j := public.admin_inv_count_start_tx(v_store, 'full');
    f := '盤點單裡 ' || (select count(*) from inv_count_lines where count_id = (j->>'id')::uuid and item_id = v_mis) || ' 項非庫存、'
         || ((select count(*) from inv_count_lines where count_id = (j->>'id')::uuid) > 0) || ' 有庫存品項';
    j := public.admin_inv_receipt_post_tx(v_store, v_sup, v_today, null, null, jsonb_build_array(jsonb_build_object('kind','item','item_id',v_stock.id,'qty',1,'amount',100)), null, 'incl');
    g := coalesce(j->>'message', '庫存入庫異動多 ' || ((select count(*) from inv_moves) - v_mv));
    raise exception 'migi_rollback';
  exception when others then
    if sqlerrm <> 'migi_rollback' then g := '🔴 ' || sqlerrm; end if;
  end;
  perform set_config('request.jwt.claims', '', true);
  perform set_config('migi.a', a, true); perform set_config('migi.b', b, true); perform set_config('migi.c', coalesce(c, '有一個沒擋'), true);
  perform set_config('migi.e', coalesce(e, '空'), true); perform set_config('migi.f', coalesce(f, '空'), true); perform set_config('migi.g', coalesce(g, '空'), true);
end $$;

select * from (values
  (1, '新東西自動建成非庫存、費用名稱帶數量', current_setting('migi.a', true), current_setting('migi.a', true) like '建品項 true、單價 12.5、%測試青菜 2 把、測試只有文字%'),
  (2, '再買一次：平均 14、不動庫存', current_setting('migi.b', true), current_setting('migi.b', true) = '紀錄 2 次、平均 14、庫存異動多 0'),
  (3, '該擋的五種', current_setting('migi.c', true), current_setting('migi.c', true) = 'use_stock bad_unit bad_item bad_item has_moves'),
  (4, '採購單叫非庫存、收一部分、作廢扣回', current_setting('migi.e', true), current_setting('migi.e', true) = '收 3 把 partial、作廢後 sent 收到 0'),
  (5, '盤點不含非庫存', current_setting('migi.f', true), current_setting('migi.f', true) = '盤點單裡 0 項非庫存、true 有庫存品項'),
  (6, '庫存品項照樣入庫', current_setting('migi.g', true), current_setting('migi.g', true) ~ '^庫存入庫異動多 1$'),
  (7, '既有品項都還是庫存、測試沒留東西', (select count(*) filter (where is_stock) || ' 項庫存、' || count(*) filter (where not is_stock) || ' 項非庫存' from inv_items),
      not exists (select 1 from inv_items where not is_stock or name like '測試%')),
  (8, '權限：前端兩支叫得動、沒登入叫不動、內部兩支關著',
      (select string_agg(proname || ' ' || has_function_privilege('authenticated', oid, 'execute') || '/' || has_function_privilege('anon', oid, 'execute'), '、' order by proname)
         from pg_proc where pronamespace = 'public'::regnamespace and proname in ('admin_inv_buys_tx', 'admin_inv_item_save_tx', '_inv_misc_check', '_inv_misc_item')),
      (select bool_and(has_function_privilege('authenticated', oid, 'execute') = (proname like 'admin%') and not has_function_privilege('anon', oid, 'execute')) and count(*) = 4
         from pg_proc where pronamespace = 'public'::regnamespace and proname in ('admin_inv_buys_tx', 'admin_inv_item_save_tx', '_inv_misc_check', '_inv_misc_item')))
) v(序, 檢查, 實際, 通過);
