-- 每家供應商各自的單價（2026-12-16 使用者：「一個商品可能會有多個供應商，價格也會異動」「建品項把金額填上蠻怪的」「還有搭贈規則更奇怪」）
--
-- 🔴 單價不在品項上填，一律從進貨單來；每家供應商各看自己最近一次的單價。沒有新表：進貨單本來就記著跟誰買、多少錢。
--   inv_items.buy_price ＝ 跟「預設供應商」最近一次買的單價（成本、毛利、清單都讀它）
--
-- ① 🆕 _inv_item_reprice   照已入庫的進貨單，重算跟預設供應商最近一次的單價；一次都沒買過就不動（建檔時填過的先留著）
-- ② admin_inv_receipt_post_tx   入庫時只有跟預設供應商買的（或還沒有預設供應商）才更新單價。
--      原本不管跟誰買都會蓋掉：水餃平常跟友利買 190，臨時去黃昏市場買 175 ⇒ 品項變 175，POS 毛利跟著變
-- ③ admin_inv_item_supplier_tx  換預設供應商 ⇒ 單價換成那一家最近一次的；搭贈是跟原本那家談的，一起清掉
-- ④ admin_inv_receipt_void_tx   作廢進貨單 ⇒ 單價退回前一次的
-- ⑤ admin_inv_overview_tx       每個品項多回 sup_prices：{ 供應商: 最近一次單價 }
--
-- 簽名都沒有變，不用 DROP。驗證最後面：行為測試在交易裡造資料、測完退回，不留東西。

create or replace function public._inv_item_reprice(p_item uuid)
 returns void
 language sql
 security definer
 set search_path to 'public'
as $function$
  update inv_items i set buy_price = x.price
    from (select round(l.amount::numeric / (l.qty - coalesce(l.free_qty, 0)), 6) as price
            from inv_items t
            join inv_receipt_lines l on l.item_id = t.id
            join inv_receipts r on r.id = l.receipt_id and r.status = 'posted' and r.supplier_id = t.supplier_id
           where t.id = p_item and l.qty > coalesce(l.free_qty, 0) and l.amount > 0
           order by r.received_on desc, r.created_at desc limit 1) x
   where i.id = p_item;
$function$;
revoke execute on function public._inv_item_reprice(uuid) from public, anon, authenticated;

do $$
declare
  f text;
  n int;
  a text;
  -- 換掉一段：一定要剛好出現一次，不然整份停下來。從 Windows 貼上的換行帶 chr(13)，比對前兩邊都先去掉
begin
  -- ② 入庫
  select replace(pg_get_functiondef(oid), chr(13), '') into strict f from pg_proc
   where pronamespace = 'public'::regnamespace and proname = 'admin_inv_receipt_post_tx';
  a := $a$where id = it.id and not exists (select 1 from inv_receipt_lines pl join inv_receipts pr on pr.id = pl.receipt_id
                                         where pl.item_id = it.id and pr.status = 'posted' and pr.received_on > p_date);$a$;
  a := replace(a, chr(13), '');
  n := (length(f) - length(replace(f, a, ''))) / length(a);
  if n <> 1 then raise exception '入庫：庫存品項那一段找到 % 處', n; end if;
  f := replace(f, a, $b$where id = it.id and (supplier_id is null or supplier_id = p_supplier)
         and not exists (select 1 from inv_receipt_lines pl join inv_receipts pr on pr.id = pl.receipt_id
                          where pl.item_id = it.id and pr.status = 'posted' and pr.received_on > p_date and pr.supplier_id is not distinct from p_supplier);$b$);
  a := $a$where id = v_item and not exists (select 1 from inv_receipt_lines pl join inv_receipts pr on pr.id = pl.receipt_id
                                            where pl.item_id = v_item and pr.status = 'posted' and pr.received_on > p_date);$a$;
  a := replace(a, chr(13), '');
  n := (length(f) - length(replace(f, a, ''))) / length(a);
  if n <> 1 then raise exception '入庫：非庫存品項那一段找到 % 處', n; end if;
  f := replace(f, a, $b$where id = v_item and (supplier_id is null or supplier_id = p_supplier)
           and not exists (select 1 from inv_receipt_lines pl join inv_receipts pr on pr.id = pl.receipt_id
                            where pl.item_id = v_item and pr.status = 'posted' and pr.received_on > p_date and pr.supplier_id is not distinct from p_supplier);$b$);
  a := '-- 記住這次的進貨單價（含稅），下次開單自動帶；已經有比較晚的進貨就不蓋';
  a := replace(a, chr(13), '');
  n := (length(f) - length(replace(f, a, ''))) / length(a);
  if n <> 1 then raise exception '入庫：單價註解找到 % 處', n; end if;
  f := replace(f, a, '-- 跟預設供應商買的（或還沒有預設供應商）才更新單價（含稅）；同一家已經有比較晚的進貨就不蓋');
  execute replace(f, chr(13), '');

  -- ④ 作廢
  select replace(pg_get_functiondef(oid), chr(13), '') into strict f from pg_proc
   where pronamespace = 'public'::regnamespace and proname = 'admin_inv_receipt_void_tx';
  a := $a$  if r.po_id is not null then
    perform public._inv_po_refresh(r.po_id);
  end if;
  return jsonb_build_object('ok', true);$a$;
  a := replace(a, chr(13), '');
  n := (length(f) - length(replace(f, a, ''))) / length(a);
  if n <> 1 then raise exception '作廢：最後那一段找到 % 處', n; end if;
  f := replace(f, a, $b$  -- 單價退回前一次跟預設供應商買的
  for l in select * from inv_receipt_lines where receipt_id = p_id and item_id is not null loop
    perform public._inv_item_reprice(l.item_id);
  end loop;
$b$ || a);
  execute replace(f, chr(13), '');

  -- ⑤ 庫存總覽（進貨品項、供應商、開單都讀它）
  select replace(pg_get_functiondef(oid), chr(13), '') into strict f from pg_proc
   where pronamespace = 'public'::regnamespace and proname = 'admin_inv_overview_tx';
  a := $a$'buy_price', i.buy_price, $a$;
  a := replace(a, chr(13), '');
  n := (length(f) - length(replace(f, a, ''))) / length(a);
  if n <> 1 then raise exception '總覽：單價那一格找到 % 處', n; end if;
  f := replace(f, a, a || $b$'sup_prices', sp.p, $b$);
  a := $a$       where i.org_id = v_org),
    'suppliers', ($a$;
  a := replace(a, chr(13), '');
  n := (length(f) - length(replace(f, a, ''))) / length(a);
  if n <> 1 then raise exception '總覽：品項那一段找到 % 處', n; end if;
  f := replace(f, a, $b$        -- 每家供應商最近一次的單價（買的那幾個，不含送的）
        left join lateral (select jsonb_object_agg(z.supplier_id, z.price) p
                             from (select distinct on (r.supplier_id) r.supplier_id, round(l.amount::numeric / (l.qty - coalesce(l.free_qty, 0)), 6) price
                                     from inv_receipt_lines l join inv_receipts r on r.id = l.receipt_id
                                    where l.item_id = i.id and r.status = 'posted' and r.supplier_id is not null
                                      and l.qty > coalesce(l.free_qty, 0) and l.amount > 0
                                    order by r.supplier_id, r.received_on desc, r.created_at desc) z) sp on true
$b$ || a);
  execute replace(f, chr(13), '');
end $$;

-- ③ 換預設供應商
create or replace function public.admin_inv_item_supplier_tx(p_item uuid, p_supplier uuid)
 returns jsonb
 language plpgsql
 security definer
 set search_path to 'public'
as $function$
begin
  if not public.can('finance.write') then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部可以設定預設供應商');
  end if;
  if p_supplier is not null and not exists (select 1 from inv_suppliers where id = p_supplier and org_id = public.current_org_id()) then
    return jsonb_build_object('ok', false, 'reason', 'bad_supplier', 'message', '找不到這個供應商');
  end if;
  -- 搭贈是跟原本那一家談的，換一家就不算了（原本沒有預設供應商的不動）
  update inv_items set
         free_every = case when supplier_id is null or supplier_id is not distinct from p_supplier then free_every end,
         free_qty   = case when supplier_id is null or supplier_id is not distinct from p_supplier then free_qty end,
         supplier_id = p_supplier, updated_at = now(), updated_by_staff_id = (select staff_id from public.current_staff())
   where id = p_item and org_id = public.current_org_id();
  if not found then
    return jsonb_build_object('ok', false, 'reason', 'not_found', 'message', '找不到這個品項');
  end if;
  perform public._inv_item_reprice(p_item);
  return jsonb_build_object('ok', true);
end $function$;

-- 行為測試（交易裡造樣本，最後一律退回）
do $$
declare
  msg text := '';
  v_org uuid := (select org_id from inv_items limit 1);
  v_st uuid := (select id from stores where code = 'S01' and deleted_at is null limit 1);
  t date := (now() at time zone 'Asia/Taipei')::date;
  k text := 'TEST-' || gen_random_uuid();
  m uuid; a uuid; b uuid; c uuid; g uuid; r jsonb; r2 jsonb; p numeric; q numeric; x jsonb;
begin
  begin
    insert into members (org_id, display_name, line_user_id, is_test) values (v_org, '單價測試總部', k, true) returning id into m;
    insert into staff (org_id, name, role, store_id, member_id) values (v_org, '單價測試總部', 'hq', null, m);
    perform set_config('request.jwt.claims', json_build_object('sub', gen_random_uuid(), 'role', 'authenticated', 'app_metadata', json_build_object('line_user_id', k))::text, true);
    insert into inv_suppliers (org_id, name) values (v_org, '單價測試甲') returning id into a;
    insert into inv_suppliers (org_id, name) values (v_org, '單價測試乙') returning id into b;
    insert into inv_suppliers (org_id, name) values (v_org, '單價測試丙') returning id into c;
    insert into inv_items (org_id, name, kind, unit, cost_category, count_cycle, is_stock) values (v_org, '單價測試品項', 'food', '包', 'cogs_food', 'weekly', true) returning id into g;

    -- ⓐ 第一次入庫 ⇒ 單價與預設供應商自動記
    r := public.admin_inv_receipt_post_tx(v_st, a, t - 10, null, null, jsonb_build_array(jsonb_build_object('kind', 'item', 'item_id', g, 'qty', 10, 'amount', 1900)));
    select buy_price into p from inv_items where id = g;
    msg := msg || case when (r->>'ok')::boolean and p = 190 and (select supplier_id from inv_items where id = g) = a then '✅' else '🔴 ' || coalesce(r::text, '') || coalesce(p::text, '') end || ' ⓐ 第一次入庫，單價 190、預設供應商自動記' || chr(10);
    -- ⓑ 臨時跟別家買 ⇒ 品項的單價不動，那一家自己記一個
    r := public.admin_inv_receipt_post_tx(v_st, b, t - 5, null, null, jsonb_build_array(jsonb_build_object('kind', 'item', 'item_id', g, 'qty', 4, 'amount', 700)));
    select buy_price into p from inv_items where id = g;
    x := (select i->'sup_prices' from jsonb_array_elements(public.admin_inv_overview_tx(v_st)->'items') i where (i->>'id')::uuid = g);
    msg := msg || case when (r->>'ok')::boolean and p = 190 and (x->>a::text)::numeric = 190 and (x->>b::text)::numeric = 175 then '✅' else '🔴 ' || coalesce(p::text, '') || coalesce(x::text, '沒有 sup_prices') end || ' ⓑ 臨時跟別家買 175，品項維持 190，兩家各記各的' || chr(10);
    -- ⓒ 預設供應商漲價 ⇒ 跟著更新（買 25 送 1 的單價照買的算）
    r2 := public.admin_inv_receipt_post_tx(v_st, a, t - 3, null, null, jsonb_build_array(jsonb_build_object('kind', 'item', 'item_id', g, 'qty', 25, 'free', 1, 'amount', 5000)));
    select buy_price into p from inv_items where id = g;
    -- 補登一張比較早的 ⇒ 不會蓋回去
    r := public.admin_inv_receipt_post_tx(v_st, a, t - 8, null, null, jsonb_build_array(jsonb_build_object('kind', 'item', 'item_id', g, 'qty', 10, 'amount', 1950)));
    select buy_price into q from inv_items where id = g;
    msg := msg || case when p = 200 and (r->>'ok')::boolean and q = 200 then '✅' else '🔴 ' || coalesce(p::text, '') || ' ' || coalesce(q::text, '') end || ' ⓒ 預設供應商漲到 200 就更新；補登比較早的不會蓋回去' || chr(10);
    -- ⓓ 作廢漲價那一張 ⇒ 退回前一次的 195
    r := public.admin_inv_receipt_void_tx((r2->>'id')::uuid, '測試');
    select buy_price into p from inv_items where id = g;
    msg := msg || case when (r->>'ok')::boolean and p = 195 then '✅' else '🔴 ' || coalesce(r::text, '') || coalesce(p::text, '') end || ' ⓓ 作廢之後退回前一次的 195' || chr(10);
    -- ⓔ 換預設供應商 ⇒ 單價變那一家的、搭贈清掉；換成沒買過的 ⇒ 單價先留著
    update inv_items set free_every = 25, free_qty = 1 where id = g;
    r := public.admin_inv_item_supplier_tx(g, b);
    select buy_price, free_every into p, q from inv_items where id = g;
    r2 := public.admin_inv_item_supplier_tx(g, c);
    msg := msg || case when (r->>'ok')::boolean and p = 175 and q is null and (r2->>'ok')::boolean and (select buy_price from inv_items where id = g) = 175
                       then '✅' else '🔴 ' || coalesce(r::text, '') || coalesce(p::text, '') || ' ' || coalesce(q::text, '') end || ' ⓔ 換預設供應商，單價跟著換成 175、搭贈清掉；換成沒買過的先留著';
    raise exception 'migi_rollback';
  exception when others then
    perform set_config('request.jwt.claims', '', true);
    perform set_config('migi.vp', msg || case when sqlerrm = 'migi_rollback' then '' else chr(10) || '🔴 測到一半出錯：' || sqlerrm end, true);
  end;
end $$;

-- 驗證
select
  coalesce(nullif(current_setting('migi.vp', true), ''), '🔴 沒有測試訊息')  as "① 行為測試",
  (select case when count(*) = 4 and bool_and(has_function_privilege('authenticated', oid, 'execute') and not has_function_privilege('anon', oid, 'execute')) then '✅' else '🔴' end || ' ' || count(*) || ' 支各一個版本、登入的人才能用'
     from pg_proc where pronamespace = 'public'::regnamespace
      and proname in ('admin_inv_receipt_post_tx', 'admin_inv_receipt_void_tx', 'admin_inv_overview_tx', 'admin_inv_item_supplier_tx'))  as "② 權限",
  (select case when count(*) = 1 and not bool_or(has_function_privilege('authenticated', oid, 'execute') or has_function_privilege('anon', oid, 'execute')) then '✅' else '🔴' end || ' 重算單價那支前端叫不到'
     from pg_proc where pronamespace = 'public'::regnamespace and proname = '_inv_item_reprice')  as "③ 內部函式",
  (select case when count(*) = 0 then '✅' else '🔴' end || ' 測試沒留東西' from public.inv_items where name like '單價測試%')  as "④ 沒留樣本",
  (select string_agg(name || ' ' || trim_scale(round(buy_price, 2)), '、' order by name) from public.inv_items where name in ('水餃', '炸醬乾麵', '雞塊'))  as "⑤ 現有單價沒動（水餃 190、炸醬乾麵 40、雞塊 299）";
