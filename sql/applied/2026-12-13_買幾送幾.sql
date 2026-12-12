/* ============================================================
   買幾送幾（2026-12-13 使用者：「不能用錢，應該是 25 包送 1 包」「有些時候沒有買滿 25 包」）

   inv_items.free_every / free_qty     規則：每買滿 25 送 1（兩個一起有或一起沒有；以庫存單位計）
   進貨單、採購單的行多 free_qty        這一行送了幾個；行上的 qty 一律是「實際拿到的總數」（買的＋送的）
     前端送 qty（買的）＋ free（送的）⇒ 後端加起來
   單價 buy_price 照「買的數量」算（40），庫存成本照「拿到的數量」算（1,000 ÷ 26 ＝ 38.46）
   費用照實際付的金額，不受送的影響
   ============================================================ */
alter table public.inv_items add column free_every numeric check (free_every > 0), add column free_qty numeric check (free_qty > 0);
alter table public.inv_items add constraint inv_items_free_pair check ((free_every is null) = (free_qty is null));
alter table public.inv_receipt_lines add column free_qty numeric not null default 0 check (free_qty >= 0);
alter table public.inv_po_lines add column free_qty numeric not null default 0 check (free_qty >= 0);
comment on column public.inv_items.free_every is '買滿幾個送 free_qty 個（庫存單位）；null＝沒有送';
comment on column public.inv_receipt_lines.free_qty is '這一行裡有幾個是送的；qty 是含送的總數';
comment on column public.inv_po_lines.free_qty is '這一行裡有幾個是送的；qty 是含送的總數';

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
  f  regprocedure;
begin
  foreach f in array array[rp, po] loop
    perform pg_temp._patch(f, $q$行：「' || it.name || '」的數量要大於 0');
      end if;$q$, $q$行：「' || it.name || '」的數量要大於 0');
      end if;
      if coalesce(nullif(l->>'free', '')::numeric, 0) < 0 then
        return jsonb_build_object('ok', false, 'reason', 'bad_free', 'message', '第 ' || v_n || ' 行：送的數量不能是負的');
      end if;$q$);
  end loop;
  -- 進貨單：單價已經照買的數量更新完了，這裡才把送的加進總數（庫存、收到多少都用總數）
  perform pg_temp._patch(rp, $q$      insert into inv_receipt_lines (org_id, receipt_id, line_no, kind, item_id, qty, buy_qty, amount, category_code, note, po_line_id)
      values (v_org, v_id, v_n, 'item', it.id, v_qty, v_buy, v_amt, it.cost_category, v_lnote, nullif(l->>'po_line_id', '')::uuid);$q$,
  $q$      v_qty := v_qty + coalesce(nullif(l->>'free', '')::numeric, 0);
      insert into inv_receipt_lines (org_id, receipt_id, line_no, kind, item_id, qty, buy_qty, amount, category_code, note, po_line_id, free_qty)
      values (v_org, v_id, v_n, 'item', it.id, v_qty, v_buy, v_amt, it.cost_category, v_lnote, nullif(l->>'po_line_id', '')::uuid, coalesce(nullif(l->>'free', '')::numeric, 0));$q$);
  perform pg_temp._patch(po, $q$      insert into inv_po_lines (org_id, po_id, line_no, kind, item_id, qty, buy_qty, amount, category_code, note)
      values (v_org, v_id, v_n, 'item', it.id, v_qty, v_buy, $q$,
  $q$      insert into inv_po_lines (org_id, po_id, line_no, kind, item_id, free_qty, qty, buy_qty, amount, category_code, note)
      values (v_org, v_id, v_n, 'item', it.id, coalesce(nullif(l->>'free', '')::numeric, 0), v_qty + coalesce(nullif(l->>'free', '')::numeric, 0), v_buy, $q$);
  -- 讀的四支多回 free_qty；總覽多回規則
  perform pg_temp._patch('public.admin_inv_receipt_tx(uuid)'::regprocedure, $q$'qty', l.qty, 'buy_qty', l.buy_qty,$q$, $q$'qty', l.qty, 'free_qty', l.free_qty, 'buy_qty', l.buy_qty,$q$);
  perform pg_temp._patch('public.admin_inv_po_tx(uuid)'::regprocedure, $q$'qty', l.qty, 'buy_qty', l.buy_qty,$q$, $q$'qty', l.qty, 'free_qty', l.free_qty, 'buy_qty', l.buy_qty,$q$);
  perform pg_temp._patch('public.admin_inv_recall_tx(uuid,uuid)'::regprocedure, $q$l.kind, l.item_id, l.category_code, l.qty, l.buy_qty,$q$, $q$l.kind, l.item_id, l.category_code, l.qty, l.free_qty, l.buy_qty,$q$);
  perform pg_temp._patch('public.admin_inv_recall_tx(uuid,uuid)'::regprocedure, $q$'qty', x.qty, 'buy_qty', x.buy_qty,$q$, $q$'qty', x.qty, 'free_qty', x.free_qty, 'buy_qty', x.buy_qty,$q$);
  perform pg_temp._patch('public.admin_inv_overview_tx(uuid)'::regprocedure, $q$'buy_price', i.buy_price,$q$, $q$'buy_price', i.buy_price, 'free_every', i.free_every, 'free_qty', i.free_qty,$q$);
end $$;

/* 設定買幾送幾（空的＝沒有送） */
create function public.admin_inv_item_free_tx(p_item uuid, p_every numeric, p_free numeric)
returns jsonb language plpgsql security definer set search_path to 'public' as $function$
begin
  if not public.can('finance.write') then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部可以設定買幾送幾');
  end if;
  if (p_every is null) <> (p_free is null) or p_every <= 0 or p_free <= 0 then
    return jsonb_build_object('ok', false, 'reason', 'bad_free', 'message', '「買滿」跟「送」要一起填，或都不填');
  end if;
  update inv_items set free_every = p_every, free_qty = p_free, updated_at = now(),
         updated_by_staff_id = (select staff_id from public.current_staff())
   where id = p_item and org_id = public.current_org_id();
  if not found then
    return jsonb_build_object('ok', false, 'reason', 'not_found', 'message', '找不到這個品項');
  end if;
  return jsonb_build_object('ok', true);
end $function$;
revoke execute on function public.admin_inv_item_free_tx(uuid, numeric, numeric) from public, anon;
grant  execute on function public.admin_inv_item_free_tx(uuid, numeric, numeric) to authenticated;

-- 兩種乾麵：一包 40、買 25 送 1（原本記成「1 組 26 包 1,000 元」，拿掉）
update public.inv_items set buy_unit = null, buy_ratio = null, buy_price = 40, free_every = 25, free_qty = 1, note = null
 where name in ('炸醬乾麵', '椒麻乾麵');

/* 用老闆的身分實際叫貨、收貨、作廢，量完退回 */
do $$
declare
  v_owner uuid := (select auth_uid from staff where role = 'owner' and auth_uid is not null and deleted_at is null limit 1);
  v_store uuid := '22222222-2222-2222-2222-222222222222';
  v_today date := (now() at time zone 'Asia/Taipei')::date;
  v_i uuid := (select id from inv_items where name = '炸醬乾麵');
  v_sup uuid := (select id from inv_suppliers where is_active limit 1);
  v_po uuid; v_pl uuid; j jsonb; k jsonb;
  a text := '⚪ 沒跑到'; b text := '⚪ 沒跑到'; c text := '⚪ 沒跑到';
begin
  begin
    perform set_config('request.jwt.claims', jsonb_build_object('sub', v_owner, 'role', 'authenticated')::text, true);
    -- ⓐ 買 25 送 1：拿到 26、費用 1,000、單價 40、平均成本 38.46
    j := public.admin_inv_receipt_post_tx(v_store, null, v_today, null, null, jsonb_build_array(jsonb_build_object('kind','item','item_id',v_i,'qty',25,'free',1,'amount',1000)), null, 'exempt');
    k := public.admin_inv_receipt_tx((j->>'id')::uuid);
    a := coalesce(j->>'message', '庫存 ' || trim_scale(public._inv_qty(v_store, v_i)) || '、費用 ' || (select sum(amount) from fin_entries where receipt_id = (j->>'id')::uuid)
      || '、單價 ' || (select trim_scale(buy_price) from inv_items where id = v_i) || '、成本 ' || (select round(avg_cost, 2) from inv_store_items where item_id = v_i and store_id = v_store)
      || '、明細送 ' || trim_scale((k->'lines'->0->>'free_qty')::numeric));
    -- ⓑ 沒買滿：10 包沒有送
    j := public.admin_inv_receipt_post_tx(v_store, null, v_today, null, null, jsonb_build_array(jsonb_build_object('kind','item','item_id',v_i,'qty',10,'amount',400)), null, 'exempt');
    b := coalesce(j->>'message', '庫存 ' || trim_scale(public._inv_qty(v_store, v_i)) || '、單價 ' || (select trim_scale(buy_price) from inv_items where id = v_i));
    -- ⓒ 採購單叫 25 送 1 → 全收 → 到齊 → 作廢全部扣回
    j := public.admin_inv_po_save_tx(v_store, v_sup, v_today, null, null, jsonb_build_array(jsonb_build_object('kind','item','item_id',v_i,'qty',25,'free',1,'amount',1000)));
    v_po := (j->>'id')::uuid; select id into v_pl from inv_po_lines where po_id = v_po;
    j := public.admin_inv_receipt_post_tx(v_store, v_sup, v_today, null, null, jsonb_build_array(jsonb_build_object('kind','item','item_id',v_i,'qty',25,'free',1,'amount',1000,'po_line_id',v_pl)), v_po, 'exempt');
    c := coalesce(j->>'message', (select status from inv_pos where id = v_po));
    k := public.admin_inv_receipt_void_tx((j->>'id')::uuid, '測試');
    c := c || '、作廢後 ' || (select status from inv_pos where id = v_po) || ' 庫存 ' || trim_scale(public._inv_qty(v_store, v_i))
      || '、帶出上次 ' || coalesce((select x->>'free_qty' from jsonb_array_elements(public.admin_inv_recall_tx(v_store, v_sup)->'lines') x where x->>'item_id' = v_i::text), '無');
    raise exception 'migi_rollback';
  exception when others then
    if sqlerrm <> 'migi_rollback' then c := '🔴 ' || sqlerrm; end if;
  end;
  perform set_config('request.jwt.claims', '', true);
  perform set_config('migi.a', coalesce(a, '空'), true); perform set_config('migi.b', coalesce(b, '空'), true); perform set_config('migi.c', coalesce(c, '空'), true);
end $$;

select * from (values
  (1, '兩種乾麵：一包 40、買 25 送 1', (select string_agg(name || ' ' || trim_scale(buy_price) || ' 買 ' || trim_scale(free_every) || ' 送 ' || trim_scale(free_qty), '、' order by name) from public.inv_items where free_every is not null),
      (select count(*) from public.inv_items where buy_price = 40 and free_every = 25 and free_qty = 1 and buy_unit is null) = 2),
  (2, '買 25 送 1：庫存 26、費用 1,000', current_setting('migi.a', true), current_setting('migi.a', true) = '庫存 26、費用 1000、單價 40、成本 38.46、明細送 1'),
  (3, '只買 10 包：沒有送', current_setting('migi.b', true), current_setting('migi.b', true) = '庫存 36、單價 40'),
  (4, '採購單收貨到齊、作廢扣回', current_setting('migi.c', true), current_setting('migi.c', true) = 'received、作廢後 sent 庫存 36、帶出上次 無'),
  (5, '測試沒留東西', (select count(*) || ' 筆乾麵流水' from public.inv_moves m join public.inv_items i on i.id = m.item_id where i.name like '%乾麵'),
      not exists (select 1 from public.inv_moves m join public.inv_items i on i.id = m.item_id where i.name like '%乾麵')),
  (6, '登入的人叫得動、沒登入叫不動', (select proacl::text from pg_proc where proname = 'admin_inv_item_free_tx'),
      has_function_privilege('authenticated', 'public.admin_inv_item_free_tx(uuid,numeric,numeric)', 'execute') and not has_function_privilege('anon', 'public.admin_inv_item_free_tx(uuid,numeric,numeric)', 'execute'))
) v(序, 檢查, 實際, 通過);
