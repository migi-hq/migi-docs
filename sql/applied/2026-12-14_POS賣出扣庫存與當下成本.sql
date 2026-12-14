-- 2026-12-14　POS 賣出扣庫存 ＋ 訂單品項記下當下成本
--
-- 使用者 12-14 拍板的規則（對話裡列過十條，重點）：
--   · 結帳成功那一刻扣；桌邊、加購、快速結帳都一樣
--   · 照商品的「庫存消耗」扣：水餃 1 包做 5 份 ⇒ 賣 1 份扣 0.2 包
--   · 不扣：非庫存品項、沒設庫存消耗的商品、測試帳號的訂單
--   · 帳面不夠照樣結帳，扣成負數（盤點會對回來）
--   · 訂單作廢 ⇒ 自動加回去（東西已經做了的另外登記損耗）
--   · 扣庫存出錯不擋結帳，記一筆錯誤（健康檢查看得到）
--   · 每一筆訂單品項記下賣出當下的一份成本（成本之後漲跌，不會改到以前的毛利）
--   · 只管這份跑完之後的新訂單，以前的不補
--
-- 為什麼用觸發器、不改結帳函式：
--   全系統只有 checkout_tx 會寫訂單品項，三條結帳路最後都走它（線上查過）；
--   掛在 order_items 上 ⇒ 結帳核心一行不動，以後多一條結帳路也自動有。
--   作廢同理掛在 orders 的狀態上（今天只有測試重置會作廢訂單，POS 還沒有作廢功能）。
--
-- 成本怎麼算（只有這一份 _product_unit_cost）：
--   有設庫存消耗 ⇒ 每一行「品項一個單位的成本 ÷ 做幾份」加起來；有一行算不出來 ⇒ 整個不記（同商品管理的規則）
--     品項一個單位的成本 ＝ 那間店的平均成本（有進過貨才有）；沒有就用記住的進貨單價（買幾送幾攤進去）
--   沒設庫存消耗 ⇒ 商品上手動填的成本；沒填就不記
--   「進貨單價攤送的」原本寫在 admin_product_items_tx 裡，抽成 _inv_item_cost，兩邊叫同一支
--
-- 新的東西預設前端都碰不到；只有讀異動紀錄那一支給登入的人（它自己會問是不是總部或這間店的店長）。

-- ───────── ① 訂單品項多一欄：賣出當下的一份成本 ─────────
alter table public.order_items add column if not exists unit_cost numeric(14,4);
comment on column public.order_items.unit_cost is '賣出當下一份的食材成本（結帳時觸發器蓋上去，之後不改）；null ＝ 當時算不出來。整行成本 ＝ qty × unit_cost';

-- 報表檢視表跟著多這一欄（欄位是寫死的清單，底層加了不會自己跟上）
create or replace view public.v_real_order_items as
 select id, order_id, product_id, qty, created_at, org_id, name, unit_price, line_total, revenue_type, spec, unit_cost
   from public.order_items x
  where exists (select 1 from public.v_real_orders ro where ro.id = x.order_id);

-- ───────── ② 成本的算法 ─────────
create or replace function public._inv_item_cost(p_item uuid)
 returns numeric
 language sql
 stable security definer
 set search_path to 'public'
as $function$
  /* 品項現在一個單位實際多少錢：記住的進貨單價（一律是實付），有買幾送幾就攤進去（40 元買 25 送 1 ⇒ 38.46） */
  select case when i.buy_price > 0
              then round(i.buy_price * case when i.free_every > 0 and i.free_qty > 0
                                            then i.free_every / (i.free_every + i.free_qty) else 1 end, 4) end
    from inv_items i where i.id = p_item;
$function$;

create or replace function public._product_unit_cost(p_product uuid, p_store uuid)
 returns numeric
 language plpgsql
 stable security definer
 set search_path to 'public'
as $function$
declare
  v_n   int;
  v_ok  int;
  v_sum numeric;
begin
  select count(*), count(c.cost), sum(c.cost / r.yield)
    into v_n, v_ok, v_sum
    from product_recipes r
    left join lateral (
      select case when r.item_id is not null
                  then coalesce((select nullif(s.avg_cost, 0) from inv_store_items s
                                  where s.store_id = p_store and s.item_id = r.item_id),
                                public._inv_item_cost(r.item_id)) end as cost
    ) c on true
   where r.product_id = p_product;

  if v_n = 0 then
    return (select nullif(pr.unit_cost, 0) from products pr where pr.id = p_product);
  end if;
  if v_ok < v_n then
    return null;      -- 少算一樣的成本比沒有成本更容易讓人看錯
  end if;
  return round(v_sum, 4);
end $function$;

-- 商品管理讀品項成本的那一支：改叫共用的算法（其餘一個字沒動，簽名不變 ⇒ 授權不會掉）
create or replace function public.admin_product_items_tx()
 returns jsonb
 language plpgsql
 stable security definer
 set search_path to 'public'
as $function$
declare
  v_org   uuid;
  v_today date := (now() at time zone 'Asia/Taipei')::date;
begin
  if not public.can('product.write') then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '沒有權限查看商品');
  end if;
  v_org := public.current_org_id();

  /* cost ＝ 現在一個單位實際多少錢（算法在 _inv_item_cost，結帳記成本也叫它）
     q12 ＝ 近 12 個月進了多少（含送的）、p12 ＝ 其中花錢買的、a12 ＝ 付了多少（含攤到這一行的運費與折扣）；作廢的進貨單不算 */
  return jsonb_build_object('ok', true, 'rows', coalesce((
    select jsonb_agg(jsonb_build_object(
      'key', i.id, 'name', i.name, 'unit', i.unit, 'supplier', s.name, 'active', i.is_active, 'is_stock', i.is_stock,
      'cost', public._inv_item_cost(i.id),
      'q12', coalesce(l.q12, 0), 'p12', coalesce(l.p12, 0), 'a12', coalesce(l.a12, 0)
    ) order by i.is_active desc, s.name nulls last, i.name)
    from inv_items i
    left join inv_suppliers s on s.id = i.supplier_id
    left join lateral (
      select sum(rl.qty) as q12, sum(rl.qty - rl.free_qty) as p12, sum(rl.amount + rl.other) as a12
        from inv_receipt_lines rl
        join inv_receipts r on r.id = rl.receipt_id
       where rl.item_id = i.id and r.status = 'posted'
         and r.received_on > v_today - 365 and r.received_on <= v_today
    ) l on true
    where i.org_id = v_org
  ), '[]'::jsonb));
end $function$;

-- ───────── ③ 出錯時記一筆（自己出錯也不往外丟：結帳不能因為這個失敗）─────────
create or replace function public._inv_log_error(p_kind text, p_msg text, p_order uuid)
 returns void
 language plpgsql
 security definer
 set search_path to 'public'
as $function$
begin
  insert into app_events (org_id, store_id, event, props)
  select o.org_id, o.store_id, 'inv_error',
         jsonb_build_object('kind', p_kind, 'message', '訂單 ' || coalesce(o.order_no, o.id::text) || '：' || left(coalesce(p_msg, ''), 400),
                            'order_id', o.id)
    from orders o where o.id = p_order;
exception when others then
  null;
end $function$;

-- ───────── ④ 結帳：記成本、扣庫存 ─────────
create or replace function public.trg_order_items_stock()
 returns trigger
 language plpgsql
 security definer
 set search_path to 'public'
as $function$
declare
  r      record;
  v_cost numeric;
begin
  /* 兩段各自包起來：哪一段出錯都只丟掉那一段，訂單照樣成立（收錢優先） */

  -- 當下成本：測試帳號的訂單也記（只是一個數字，不動庫存）
  begin
    update order_items oi
       set unit_cost = public._product_unit_cost(n.product_id, o.store_id)
      from new_items n
      join orders o on o.id = n.order_id
     where oi.id = n.id;
  exception when others then
    perform public._inv_log_error('記賣出成本', sqlerrm, (select n.order_id from new_items n limit 1));
  end;

  -- 扣庫存：同一張訂單同一個品項合成一筆；照品項排序再扣（兩張單同時結，鎖的順序才會一樣）
  begin
    for r in
      select o.org_id, o.store_id, o.id as order_id, o.paid_at,
             (select s.id from staff s where s.id = o.created_by) as staff_id,
             rc.item_id, round(sum(n.qty::numeric / rc.yield), 3) as qty
        from new_items n
        join orders o on o.id = n.order_id and o.status = 'paid'
        join product_recipes rc on rc.product_id = n.product_id and rc.item_id is not null
        join inv_items i on i.id = rc.item_id and i.is_stock
        left join members m on m.id = o.member_id
       where coalesce(m.is_test, false) = false
       group by o.org_id, o.store_id, o.id, o.paid_at, o.created_by, rc.item_id
      having round(sum(n.qty::numeric / rc.yield), 3) > 0
       order by rc.item_id, o.id
    loop
      v_cost := coalesce((select nullif(s.avg_cost, 0) from inv_store_items s
                           where s.store_id = r.store_id and s.item_id = r.item_id),
                         public._inv_item_cost(r.item_id));
      perform public._inv_move(r.org_id, r.store_id, r.item_id, 'sale', -r.qty,
                               case when v_cost is not null then r.qty * v_cost end,
                               'orders', r.order_id, null, r.staff_id, coalesce(r.paid_at, now()));
    end loop;
  exception when others then
    perform public._inv_log_error('賣出扣庫存', sqlerrm, (select n.order_id from new_items n limit 1));
  end;

  return null;
end $function$;

drop trigger if exists trg_order_items_stock on public.order_items;
create trigger trg_order_items_stock
  after insert on public.order_items
  referencing new table as new_items
  for each statement execute function public.trg_order_items_stock();

-- ───────── ⑤ 訂單作廢：把扣掉的加回去 ─────────
create or replace function public.trg_orders_void_stock()
 returns trigger
 language plpgsql
 security definer
 set search_path to 'public'
as $function$
declare
  r record;
begin
  /* 這張訂單「賣出」減「已經加回去的」還剩多少就加回多少 ⇒ 重複作廢不會加兩次；
     成本用當初扣的那個數字（平均成本不重算） */
  begin
    for r in
      select m.org_id, m.store_id, m.item_id, -sum(m.qty) as qty, greatest(sum(-m.qty * m.unit_cost), 0) as amt
        from inv_moves m
       where m.ref_table = 'orders' and m.ref_id = new.id and m.type in ('sale', 'sale_void')
       group by m.org_id, m.store_id, m.item_id
      having sum(m.qty) < 0
       order by m.item_id
    loop
      perform public._inv_move(r.org_id, r.store_id, r.item_id, 'sale_void', r.qty, r.amt,
                               'orders', new.id, null,
                               (select cs.staff_id from public.current_staff() cs limit 1), now());
    end loop;
  exception when others then
    perform public._inv_log_error('作廢加回庫存', sqlerrm, new.id);
  end;
  return null;
end $function$;

drop trigger if exists trg_orders_void_stock on public.orders;
create trigger trg_orders_void_stock
  after update of status on public.orders
  for each row when (old.status = 'paid' and new.status = 'void')
  execute function public.trg_orders_void_stock();

-- ───────── ⑥ 後台讀一個品項的異動紀錄（進貨、賣出、盤點、損耗…）─────────
create or replace function public.admin_inv_moves_tx(p_store uuid, p_item uuid, p_limit integer default 60)
 returns jsonb
 language plpgsql
 stable security definer
 set search_path to 'public'
as $function$
declare
  v_org uuid := public.current_org_id();
begin
  if not public._inv_can(p_store) then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部與這間店的店長可以查看庫存');
  end if;
  return jsonb_build_object('ok', true,
    'qty', public._inv_qty(p_store, p_item),
    'sold30', (select coalesce(-sum(m.qty), 0) from inv_moves m
                where m.org_id = v_org and m.store_id = p_store and m.item_id = p_item
                  and m.type in ('sale', 'sale_void') and m.moved_at > now() - interval '30 days'),
    'rows', (
      select coalesce(jsonb_agg(to_jsonb(x) - 'ord' order by x.ord desc), '[]'::jsonb)
        from (select m.id as ord, m.moved_at as at, m.type, m.qty, m.unit_cost, m.balance_after as balance, m.reason,
                     coalesce(rc.doc_no, o.order_no) as doc_no, st.name as by_name
                from inv_moves m
                left join inv_receipts rc on m.ref_table = 'inv_receipts' and rc.id = m.ref_id
                left join orders o        on m.ref_table = 'orders'       and o.id  = m.ref_id
                left join staff st on st.id = m.staff_id
               where m.org_id = v_org and m.store_id = p_store and m.item_id = p_item
               order by m.id desc
               limit least(greatest(coalesce(p_limit, 60), 1), 500)) x));
end $function$;

-- ───────── ⑦ 健康檢查：這一類錯誤在畫面上寫「庫存」（只多一個分支；換不到就不動，下面第 ⑦ 格會講）─────────
do $do$
declare
  d text;
begin
  if (select count(*) from pg_proc p where p.proname = '_health_checks' and p.pronamespace = 'public'::regnamespace) <> 1 then
    return;
  end if;
  select pg_get_functiondef(p.oid) into d from pg_proc p
   where p.proname = '_health_checks' and p.pronamespace = 'public'::regnamespace;
  if position('''inv\_%''' in d) > 0 or position('else event end' in d) = 0 then
    return;      -- 已經加過，或那一行長得跟預期不同
  end if;
  execute replace(d, 'else event end', 'when event like ''inv\_%'' escape ''\'' then ''庫存'' else event end');
end $do$;

-- ───────── 授權：內部用的一律不給前端，讀異動紀錄的給登入的人 ─────────
revoke all on function public._inv_item_cost(uuid)               from public, anon, authenticated;
revoke all on function public._product_unit_cost(uuid, uuid)     from public, anon, authenticated;
revoke all on function public._inv_log_error(text, text, uuid)   from public, anon, authenticated;
revoke all on function public.trg_order_items_stock()            from public, anon, authenticated;
revoke all on function public.trg_orders_void_stock()            from public, anon, authenticated;
revoke all on function public.admin_inv_moves_tx(uuid, uuid, integer) from public, anon;
grant execute on function public.admin_inv_moves_tx(uuid, uuid, integer) to authenticated;
revoke all on public.v_real_order_items from anon, authenticated;

-- ───────── 驗證（單一 SELECT；提交之後 Claude 會另外查一次線上）─────────
with fn as (
  select p.oid, p.proname from pg_proc p
   where p.pronamespace = 'public'::regnamespace
     and p.proname in ('_inv_item_cost', '_product_unit_cost', '_inv_log_error', 'trg_order_items_stock', 'trg_orders_void_stock', 'admin_inv_moves_tx', 'admin_product_items_tx')
)
select
  case when exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'order_items' and column_name = 'unit_cost')
        and exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'v_real_order_items' and column_name = 'unit_cost')
       then '✅ 訂單品項與報表檢視表都有' else '🔴 少了' end                                                    as "① 當下成本那一欄",
  -- 7 支 ＝ 上面名單的 7 個名字各一個版本
  case when (select count(*) from fn) = 7 and (select count(distinct proname) from fn) = 7
       then '✅ 7 支各一個版本' else '🔴 ' || (select count(*) from fn) || ' 支／' || (select count(distinct proname) from fn) || ' 個名字' end as "② 函式",
  case when (select count(*) from pg_trigger t where not t.tgisinternal
              and ((t.tgrelid = 'public.order_items'::regclass and t.tgname = 'trg_order_items_stock')
                or (t.tgrelid = 'public.orders'::regclass and t.tgname = 'trg_orders_void_stock'))) = 2
       then '✅ 結帳與作廢兩個都掛上' else '🔴 沒掛齊' end                                                       as "③ 觸發器",
  case when (select bool_and(not has_function_privilege('anon', oid, 'execute')) from fn)
        and (select bool_and(has_function_privilege('authenticated', oid, 'execute')) from fn where proname in ('admin_inv_moves_tx', 'admin_product_items_tx'))
        and (select bool_and(not has_function_privilege('authenticated', oid, 'execute')) from fn where proname not in ('admin_inv_moves_tx', 'admin_product_items_tx'))
        and not has_table_privilege('anon', 'public.v_real_order_items', 'select')
        and not has_table_privilege('authenticated', 'public.v_real_order_items', 'select')
       then '✅ 沒登入的都叫不動；登入的只叫得動兩支讀取；檢視表前端讀不到' else '🔴 授權不對' end                as "④ 授權",
  case when (select pg_get_functiondef(oid) from fn where proname = 'admin_product_items_tx') like '%public._inv_item_cost(i.id)%'
       then '✅ 商品管理與結帳用同一支算品項成本' else '🔴 還是各算各的' end                                     as "⑤ 成本算法只有一份",
  coalesce((select '水餃一份 $' || round(public._product_unit_cost(p.id, s.id), 2)
              from products p, stores s
             where p.name = '水餃' and p.deleted_at is null and s.code = 'S01' limit 1), '⚪ 找不到水餃這個商品')
    || '（這格只是讓你對一下數字）'                                                                             as "⑥ 試算",
  case when position('when event like ''inv\_%'' escape' in
              (select pg_get_functiondef(p.oid) from pg_proc p where p.proname = '_health_checks' and p.pronamespace = 'public'::regnamespace limit 1)) > 0
       then '✅ 這一類錯誤會寫「庫存」' else '⚪ 沒換到（不影響扣庫存，只是健康檢查上會顯示英文代號）' end           as "⑦ 健康檢查的顯示";
