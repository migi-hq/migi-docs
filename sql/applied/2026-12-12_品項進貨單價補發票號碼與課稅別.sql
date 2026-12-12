-- 2026-12-12 品項記進貨單價（開進貨單自動算金額）＋ 入庫後補發票號碼 ＋ 課稅別（含稅／未稅／免稅）
--
-- 使用者：「進品項要填金額嗎，還是進商品庫存就要設定金額」「補發票」
-- · inv_items.buy_price   每一個庫存單位的進貨單價。開單時單價 × 數量自動帶出金額，可以改；
--                         入庫那一刻自動更新成這次的價錢（鼎新「依進貨單記錄廠商商品價格」同一個做法）。
--                         補登比較早的進貨單不會把新價錢蓋掉
-- · admin_inv_item_price_tx(品項, 單價)        總部改單價；null ＝ 清掉
-- · admin_inv_receipt_invoice_tx(進貨單, 號碼)  入庫後補或改發票號碼（空白＝拿掉）；它記的每月費用憑證跟著變成統一發票。
--                         月結的廠商常常一張發票對好幾張進貨單 ⇒ 同號碼不擋，只回傳另外還有幾張
-- · 課稅別（使用者：「應該要有地方可以切換未稅、含稅、免稅」；鼎新：廠商資料設預設、進貨單上可以改）
--     incl 含稅（金額就是付的錢，稅＝合計 − 合計÷1.05）／excl 未稅（打未稅價，入庫時加 5%）／exempt 免稅或沒有發票（不拆稅）
--     inv_suppliers.tax_mode ＝ 這家的預設；inv_receipts.tax_mode、tax ＝ 這張單的
--   🔴 庫存成本、每月費用、進貨單合計一律存「含稅」＝ 實際付的錢，跟以前登記的一樣；稅額另外記著，
--     會計師說可以扣抵時才有得拆。品項的進貨單價也一律是含稅
-- · admin_inv_receipt_post_tx 多一個參數 p_tax（預設 incl）⇒ 要先 DROP 再建、重新 grant；舊版前端照樣能用
-- · 今天建檔的七樣飲料：單價從備註搬到這一欄
-- · 既有函式用「找到剛好一處才換」的方式改，對不上就整份失敗；行為測試在子交易裡跑，跑完退掉

alter table public.inv_items add column if not exists buy_price numeric;
comment on column public.inv_items.buy_price is '進貨單價（含稅，每一個庫存單位）；入庫時自動更新成最近一次的價錢';
alter table public.inv_suppliers add column if not exists tax_mode text;
alter table public.inv_receipts  add column if not exists tax_mode text not null default 'incl';
alter table public.inv_receipts  add column if not exists tax bigint not null default 0;
comment on column public.inv_suppliers.tax_mode is '這家報價的課稅別預設：incl 含稅／excl 未稅／exempt 免稅或沒有發票';
comment on column public.inv_receipts.tax_mode is '這張單打的是含稅價／未稅價／免稅；total 與明細金額一律存含稅';
comment on column public.inv_receipts.tax is '這張單含的營業稅（5%）；免稅是 0';

-- 未稅的明細換成含稅：總稅額 ＝ 未稅合計 × 5% 四捨五入，每一行各自加 5%，差的零頭補在金額最大的那一行 ⇒ 加起來剛好等於應付
-- 有任何一行金額不對就原樣還回去，讓後面的檢查去擋
create or replace function public._inv_lines_with_tax(p_lines jsonb)
returns jsonb language sql immutable set search_path to 'public' as $f$
  with x as (select l, i, case when l->>'amount' ~ '^[0-9]+$' then (l->>'amount')::numeric end net from jsonb_array_elements(p_lines) with ordinality t(l, i)),
       y as (select *, round(net * 1.05) inc, sum(net) over () sn, sum(round(net * 1.05)) over () si, row_number() over (order by net desc nulls last, i) rk from x)
  select case when bool_or(net is null) then p_lines
              else jsonb_agg(l || jsonb_build_object('net', net, 'amount', inc + case when rk = 1 then sn + round(sn * 0.05) - si else 0 end) order by i) end
    from y;
$f$;
revoke execute on function public._inv_lines_with_tax(jsonb) from public, anon, authenticated;

do $migi$
declare
  v text;
  a text;
begin
  if not exists (select 1 from pg_constraint where conname = 'inv_items_buy_price_check') then
    alter table public.inv_items add constraint inv_items_buy_price_check check (buy_price > 0);
    alter table public.inv_suppliers add constraint inv_suppliers_tax_mode_check check (tax_mode in ('incl', 'excl', 'exempt'));
    alter table public.inv_receipts add constraint inv_receipts_tax_check check (tax_mode in ('incl', 'excl', 'exempt') and tax >= 0 and tax <= total);
  end if;

  v := pg_get_functiondef('public.admin_inv_overview_tx(uuid)'::regprocedure);
  if v !~ 'buy_price' then
    a := $a$'cost_category', i.cost_category,$a$;
    if (length(v) - length(replace(v, a, ''))) / length(a) <> 1 then raise exception 'overview 對不上，沒有改'; end if;
    v := replace(v, a, a || $b$ 'buy_price', i.buy_price,$b$);
    a := $a$'email', p.email,$a$;
    if (length(v) - length(replace(v, a, ''))) / length(a) <> 1 then raise exception 'overview 供應商那段對不上，沒有改'; end if;
    execute replace(v, a, a || $b$ 'tax_mode', p.tax_mode,$b$);
  end if;

  v := pg_get_functiondef('public.admin_inv_supplier_save_tx(uuid, jsonb)'::regprocedure);
  if v !~ 'tax_mode' then
    a := 'order_via    = v_via,';
    if (length(v) - length(replace(v, a, ''))) / length(a) <> 1 then raise exception 'supplier_save 對不上，沒有改'; end if;
    execute replace(v, a, a || $b$
         tax_mode     = case when not d ? 'tax_mode' then tax_mode when d->>'tax_mode' in ('incl', 'excl', 'exempt') then d->>'tax_mode' end,$b$);
  end if;

  v := pg_get_functiondef('public.admin_inv_receipt_tx(uuid)'::regprocedure);
  if v !~ 'tax_mode' then
    a := $a$'invoice_no', r.invoice_no, 'note', r.note,$a$;
    if (length(v) - length(replace(v, a, ''))) / length(a) <> 1 then raise exception 'receipt_tx 對不上，沒有改'; end if;
    execute replace(v, a, a || $b$ 'tax_mode', r.tax_mode, 'tax', r.tax,$b$);
  end if;

  if to_regprocedure('public.admin_inv_receipt_post_tx(uuid, uuid, date, text, text, jsonb, uuid, text)') is null then
    v := pg_get_functiondef('public.admin_inv_receipt_post_tx(uuid, uuid, date, text, text, jsonb, uuid)'::regprocedure);
    a := $a$v_qty := case when v_buy is not null then v_buy * it.buy_ratio else (l->>'qty')::numeric end;$a$;
    if (length(v) - length(replace(v, a, ''))) / length(a) <> 1 then raise exception 'receipt_post 對不上，沒有改'; end if;
    v := replace(v, a, a || $b$
      -- 記住這次的進貨單價（含稅），下次開單自動帶；已經有比較晚的進貨就不蓋
      update inv_items set buy_price = round(coalesce((l->>'net')::numeric * 1.05, v_amt) / v_qty, 6)
       where id = it.id and not exists (select 1 from inv_receipt_lines pl join inv_receipts pr on pr.id = pl.receipt_id
                                         where pl.item_id = it.id and pr.status = 'posted' and pr.received_on > p_date);$b$);
    a := 'p_po uuid DEFAULT NULL::uuid)';
    if (length(v) - length(replace(v, a, ''))) / length(a) <> 1 then raise exception 'receipt_post 參數對不上，沒有改'; end if;
    v := replace(v, a, $b$p_po uuid DEFAULT NULL::uuid, p_tax text DEFAULT 'incl'::text)$b$);
    a := '  if not public._inv_can(p_store) then';
    if (length(v) - length(replace(v, a, ''))) / length(a) <> 1 then raise exception 'receipt_post 開頭對不上，沒有改'; end if;
    v := replace(v, a, $b$  -- 課稅別：未稅的先把每一行換成含稅，後面的檢查、門檻、庫存成本、每月費用都照實際付的錢
  if p_tax is null or p_tax not in ('incl', 'excl', 'exempt') then
    return jsonb_build_object('ok', false, 'reason', 'bad_tax', 'message', '課稅別不對');
  end if;
  if p_tax = 'excl' and jsonb_typeof(p_lines) = 'array' and jsonb_array_length(p_lines) > 0 then
    p_lines := public._inv_lines_with_tax(p_lines);
  end if;
$b$ || a);
    a := '  v_n := 0;';
    if (length(v) - length(replace(v, a, ''))) / length(a) <> 1 then raise exception 'receipt_post 中段對不上，沒有改'; end if;
    v := replace(v, a, $b$  update inv_receipts set tax_mode = p_tax,
         tax = case p_tax when 'incl' then v_total - round(v_total / 1.05)
                          when 'excl' then v_total - (select coalesce(sum((x->>'net')::numeric), 0) from jsonb_array_elements(p_lines) x) else 0 end
   where id = v_id;
$b$ || a);
    drop function public.admin_inv_receipt_post_tx(uuid, uuid, date, text, text, jsonb, uuid);
    execute v;
    revoke execute on function public.admin_inv_receipt_post_tx(uuid, uuid, date, text, text, jsonb, uuid, text) from public, anon;
    grant execute on function public.admin_inv_receipt_post_tx(uuid, uuid, date, text, text, jsonb, uuid, text) to authenticated, service_role;
  end if;
end $migi$;

create or replace function public.admin_inv_item_price_tx(p_item uuid, p_price numeric)
returns jsonb language plpgsql security definer set search_path to 'public' as $f$
begin
  if not public.can('finance.write') then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部可以設定進貨單價');
  end if;
  if p_price is not null and p_price <= 0 then
    return jsonb_build_object('ok', false, 'reason', 'bad_price', 'message', '進貨單價要大於 0');
  end if;
  update inv_items set buy_price = round(p_price, 6), updated_by_staff_id = (select staff_id from public.current_staff()), updated_at = now()
   where id = p_item and org_id = public.current_org_id();
  if not found then
    return jsonb_build_object('ok', false, 'reason', 'not_found', 'message', '找不到這個品項');
  end if;
  return jsonb_build_object('ok', true);
end $f$;

create or replace function public.admin_inv_receipt_invoice_tx(p_id uuid, p_invoice_no text)
returns jsonb language plpgsql security definer set search_path to 'public' as $f$
declare
  v_org   uuid := public.current_org_id();
  v_staff uuid := (select staff_id from public.current_staff());
  v_no    text := nullif(upper(btrim(coalesce(p_invoice_no, ''))), '');
  r       inv_receipts%rowtype;
begin
  select * into r from inv_receipts where id = p_id and org_id = v_org for update;
  if not found then
    return jsonb_build_object('ok', false, 'reason', 'not_found', 'message', '找不到這張進貨單');
  end if;
  if not public._inv_can(r.store_id) then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部與這間店的店長可以補發票號碼');
  end if;
  if r.status <> 'posted' then
    return jsonb_build_object('ok', false, 'reason', 'void', 'message', '這張已經作廢了，不能補發票號碼');
  end if;
  if char_length(v_no) > 30 then
    return jsonb_build_object('ok', false, 'reason', 'too_long', 'message', '發票號碼最多 30 個字');
  end if;
  update inv_receipts set invoice_no = v_no where id = p_id;
  -- 每月費用那幾筆的憑證：有號碼＝統一發票；拿掉＝回到這家供應商通常給的
  update fin_entries
     set voucher = case when v_no is not null then 'invoice'
                        else (select s.voucher from inv_suppliers s where s.id = r.supplier_id and s.voucher in ('receipt', 'none')) end,
         updated_by_staff_id = v_staff, updated_at = now()
   where receipt_id = p_id and deleted_at is null;
  return jsonb_build_object('ok', true, 'invoice_no', v_no,
    'same', case when v_no is null then 0 else (select count(*) from inv_receipts x where x.org_id = v_org and x.id <> p_id and x.status = 'posted'
                                                   and x.invoice_no = v_no and x.supplier_id is not distinct from r.supplier_id) end);
end $f$;

revoke execute on function public.admin_inv_item_price_tx(uuid, numeric) from public, anon;
revoke execute on function public.admin_inv_receipt_invoice_tx(uuid, text) from public, anon;
grant execute on function public.admin_inv_item_price_tx(uuid, numeric) to authenticated;
grant execute on function public.admin_inv_receipt_invoice_tx(uuid, text) to authenticated;

-- 七樣飲料的單價（使用者 2026-12-12 給的），備註裡那一句拿掉
update public.inv_items i set buy_price = v.price, note = case when i.note like '2026/12 單價 %' then null else i.note end
  from (values ('二氧化碳7.5公斤桶裝', 225), ('可口可樂汽水糖漿袋20L', 2030), ('可口可樂ZERO汽水糖漿袋10L', 1015), ('雪碧汽水糖漿袋10L', 1015),
               ('美粒果清果汁柳橙糖漿袋10L', 1075), ('美粒果清果汁蘋果糖漿袋10L', 1075), ('飛想茶檸檬紅茶糖漿袋10L', 1015)) v(name, price)
 where i.org_id = '11111111-1111-1111-1111-111111111111'::uuid and i.name = v.name and i.buy_price is null;

-- ── 行為測試：子交易裡造一家供應商、一個品項、兩張進貨單，跑完退掉 ─────
do $t$
declare
  v_s01 uuid := '22222222-2222-2222-2222-222222222222';
  v_uid uuid := (select auth_uid from staff where role in ('owner', 'hq') and auth_uid is not null and deleted_at is null order by role desc limit 1);
  v_day date := (now() at time zone 'Asia/Taipei')::date;
  v_sup uuid; v_it uuid; v_r1 uuid; v_r2 uuid; v_r3 uuid;
  r     jsonb;
  v_n   numeric;
  v_msg text := '';
begin
  begin
    perform set_config('request.jwt.claims', json_build_object('sub', v_uid, 'role', 'authenticated')::text, true);
    v_sup := (public.admin_inv_supplier_save_tx(null, jsonb_build_object('name', '進貨單價測試行', 'voucher', 'receipt'))->>'id')::uuid;
    v_it  := (public.admin_inv_item_save_tx(null, '進貨單價測試品', 'drink', '袋', null, null, 'cogs_drink', null, null, null, true)->>'id')::uuid;
    perform public.admin_inv_item_price_tx(v_it, 100);
    select (s->>'buy_price')::numeric into v_n from jsonb_array_elements(public.admin_inv_overview_tx(v_s01)->'items') s where s->>'id' = v_it::text;
    v_msg := case when v_n = 100 then '✅' else '🔴 ' || coalesce(v_n::text, '空的') end || ' 單價設得進、讀得到';

    r := public.admin_inv_receipt_post_tx(v_s01, v_sup, v_day, null, null, jsonb_build_array(jsonb_build_object('kind', 'item', 'item_id', v_it, 'qty', 2, 'amount', 240)), null);
    if not (r->>'ok')::boolean then raise exception '進貨單開不起來：%', r; end if;
    v_r1 := (r->>'id')::uuid;
    v_msg := v_msg || '　' || case when (select buy_price from inv_items where id = v_it) = 120 then '✅' else '🔴' end || ' 入庫後更新成這次的 120';
    r := public.admin_inv_receipt_post_tx(v_s01, v_sup, v_day - 3, null, null, jsonb_build_array(jsonb_build_object('kind', 'item', 'item_id', v_it, 'qty', 1, 'amount', 50)), null);
    v_r2 := (r->>'id')::uuid;
    v_msg := v_msg || '　' || case when v_r2 is not null and (select buy_price from inv_items where id = v_it) = 120 then '✅' else '🔴' end || ' 補登較早的不蓋掉';

    r := public.admin_inv_receipt_invoice_tx(v_r1, ' ab12345678 ');
    v_msg := v_msg || '　' || case when r->>'invoice_no' = 'AB12345678' and (r->>'same')::int = 0
                                and (select bool_and(voucher = 'invoice') from fin_entries where receipt_id = v_r1) then '✅' else '🔴 ' || r::text end || ' 補號碼、憑證變統一發票';
    r := public.admin_inv_receipt_invoice_tx(v_r2, 'AB12345678');
    v_msg := v_msg || '　' || case when (r->>'same')::int = 1 then '✅' else '🔴 ' || r::text end || ' 同一張發票對兩張進貨單，不擋、會回報';
    perform public.admin_inv_receipt_invoice_tx(v_r1, '');
    v_msg := v_msg || '　' || case when (select bool_and(voucher = 'receipt') from fin_entries where receipt_id = v_r1) then '✅' else '🔴' end || ' 拿掉號碼，憑證回到這家通常給的收據';
    v_msg := v_msg || '　' || case when (select tax_mode = 'incl' and tax = 11 and total = 240 from inv_receipts where id = v_r1) then '✅' else '🔴' end || ' 含稅 240 ⇒ 內含稅 11';

    -- 未稅：333＋333＋334 ＝ 1,000 ⇒ 稅 50、應付 1,050；每行加總、每月費用都要剛好 1,050
    r := public.admin_inv_receipt_post_tx(v_s01, v_sup, v_day, null, null, jsonb_build_array(
           jsonb_build_object('kind', 'item', 'item_id', v_it, 'qty', 1, 'amount', 334), jsonb_build_object('kind', 'expense', 'category_code', 'cogs_food', 'note', '測試甲', 'amount', 333),
           jsonb_build_object('kind', 'expense', 'category_code', 'cogs_food', 'note', '測試乙', 'amount', 333)), null, 'excl');
    v_r3 := (r->>'id')::uuid;
    v_msg := v_msg || '　' || case when (select total = 1050 and tax = 50 and tax_mode = 'excl' from inv_receipts where id = v_r3)
                                and (select sum(amount) from inv_receipt_lines where receipt_id = v_r3) = 1050 and (select sum(amount) from fin_entries where receipt_id = v_r3) = 1050
                                and (select buy_price from inv_items where id = v_it) = 350.7 then '✅' else '🔴 ' || r::text end || ' 未稅 1,000 ⇒ 稅 50、合計 1,050，明細與每月費用加起來一樣，單價記含稅';
    r := public.admin_inv_receipt_post_tx(v_s01, v_sup, v_day, null, null, jsonb_build_array(jsonb_build_object('kind', 'item', 'item_id', v_it, 'qty', 1, 'amount', 100)), null, 'exempt');
    v_msg := v_msg || '　' || case when (select total = 100 and tax = 0 from inv_receipts where id = (r->>'id')::uuid) then '✅' else '🔴 ' || r::text end || ' 免稅不拆稅';
    r := public.admin_inv_receipt_post_tx(v_s01, v_sup, v_day, null, null, jsonb_build_array(jsonb_build_object('kind', 'item', 'item_id', v_it, 'qty', 1, 'amount', 10.5)), null, 'excl');
    v_msg := v_msg || '　' || case when r->>'reason' = 'bad_amount' then '✅' else '🔴 ' || r::text end || ' 金額不對照樣擋';
    perform public.admin_inv_supplier_save_tx(v_sup, jsonb_build_object('name', '進貨單價測試行', 'tax_mode', 'excl'));
    v_msg := v_msg || '　' || case when (select s->>'tax_mode' from jsonb_array_elements(public.admin_inv_overview_tx(v_s01)->'suppliers') s where s->>'id' = v_sup::text) = 'excl' then '✅' else '🔴' end || ' 供應商預設存得進、讀得到';

    perform public.admin_inv_receipt_void_tx(v_r1, '測試');
    r := public.admin_inv_receipt_invoice_tx(v_r1, 'X1');
    v_msg := v_msg || '　' || case when r->>'reason' = 'void' then '✅' else '🔴 ' || r::text end || ' 作廢的不能補';
    raise exception 'migi_rollback';
  exception when others then
    if sqlerrm <> 'migi_rollback' then v_msg := v_msg || '　🔴 ' || sqlerrm; end if;
  end;
  perform set_config('migi.t', v_msg, true);
end $t$;

-- ── 驗證（單一 SELECT）────────────────────────────────────────
select '① 七樣飲料都有單價、備註清掉' as "檢查",
       (select case when count(*) = 7 then '✅ ' else '🔴 ' end || count(*) || ' / 7' from inv_items
         where kind = 'drink' and buy_price in (225, 2030, 1015, 1075) and note is null) as "結果"
union all
select '② 讀單價、入庫記單價都接上', case when (select count(*) from pg_proc where pronamespace = 'public'::regnamespace and proname in ('admin_inv_overview_tx', 'admin_inv_receipt_post_tx') and prosrc ~ 'buy_price') = 2 then '✅' else '🔴' end
union all
select '③ 行為', coalesce(nullif(current_setting('migi.t', true), ''), '🔴 沒有訊息')
union all
select '④ 授權：登入的人可以、沒登入的不行', case when count(*) = 4 and bool_and(has_function_privilege('authenticated', p.oid, 'execute') and not has_function_privilege('anon', p.oid, 'execute')) then '✅ 各一個版本' else '🔴 ' || count(*) end
  from pg_proc p where p.pronamespace = 'public'::regnamespace
   and p.proname in ('admin_inv_overview_tx', 'admin_inv_receipt_post_tx', 'admin_inv_item_price_tx', 'admin_inv_receipt_invoice_tx')
union all
select '⑤ 測試資料沒有留下', case when not exists (select 1 from inv_suppliers where name = '進貨單價測試行') and not exists (select 1 from inv_items where name = '進貨單價測試品')
                                    and not exists (select 1 from inv_receipts) then '✅ 進貨單 0 張' else '⚠ 進貨單 ' || (select count(*) from inv_receipts) || ' 張（你已經開了就正常）' end
order by 1;
