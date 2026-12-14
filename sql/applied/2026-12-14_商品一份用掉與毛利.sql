-- ============================================================
-- 2026-12-14 商品「一份用掉」：商品的成本跟著進貨單價自己算，後台商品管理看得到毛利
-- 使用者：「我已經有水餃跟厚片跟麵的價格，可以算出毛利嗎」「麵類會加蛋跟青江菜」
--
-- ① 新表 product_recipes：哪個商品一份用掉哪些品項、一個單位（包、片、盒、把）做幾份
--    水餃 ＝ 水餃 1 包做 5 份；椒麻乾麵 ＝ 麵 1 包做 1 份 ＋ 雞蛋 1 盒做 10 份 ＋ 青江菜 1 把做 4 份
--    表名照《進銷存系統設計》第八節早就定好的那一張（第 2 批 POS 結帳扣庫存也讀它），不另外開一張。
--    一行指到「一個品項」或「同一類任一種」（厚片 19 種口味賣同一個價，成本用近 12 個月的平均）——兩個恰好填一個。
-- ② admin_upsert_product_tx 多一個參數 p_uses（改簽名 ⇒ 先 DROP 再建、補 GRANT）。
--    p_uses 不送（null）＝不動原本的設定 ⇒ 線上舊版前端照樣能存商品；送陣列＝整組換掉；送空陣列＝清掉。
--    🔴 先檢查 p_uses 再動商品：這支失敗是回 ok:false 不是拋錯，改到一半才發現不對的話前半段不會退回去。
-- ③ admin_list_products_tx 每個商品多回 uses（簽名不變）。
-- ④ 新函式 admin_product_items_tx：可以選的品項與現在一個單位實際多少錢（買 25 送 1 已經攤進去）、近 12 個月進了多少。
--
-- 成本與毛利的加減乘除在前端（migi-admin/src/lib/margin.js，有測試）；這裡只負責存設定、給品項的單價。
-- 線上 12-14 查過：product_recipes 不存在；upsert 只有一個版本（13 個參數）；沒有任何函式會刪 inv_items；
--   雞蛋、青江菜兩個品項已經有了，但還沒有進貨單價 ⇒ 麵的成本要等它們有單價才算得出來。
-- ============================================================

create table if not exists public.product_recipes (
  id         uuid primary key default gen_random_uuid(),
  org_id     uuid not null references public.orgs(id),
  product_id uuid not null references public.products(id) on delete cascade,
  line_no    integer not null,
  item_id    uuid references public.inv_items(id),
  item_group text,
  yield      numeric not null check (yield > 0),
  created_at timestamptz not null default now(),
  constraint product_recipes_one_target check ((item_id is not null) <> (item_group is not null)),
  constraint uq_product_recipes_line unique (product_id, line_no)
);
alter table public.product_recipes enable row level security;   -- 0 policy：只有下面三支函式進得來
revoke all on table public.product_recipes from anon, authenticated;
create index if not exists ix_product_recipes_item on public.product_recipes (item_id) where item_id is not null;

comment on table  public.product_recipes            is '商品一份用掉哪些品項（成本與毛利用；日後 POS 結帳扣庫存也讀這張）。寫入只走 admin_upsert_product_tx';
comment on column public.product_recipes.item_id    is '用掉的品項（inv_items）。跟 item_group 恰好填一個';
comment on column public.product_recipes.item_group is '同一類任一種：品項名稱的尾字（例「厚片」）。哪些品項算同一類由後台前端的 groupItems 決定，這裡只存那個字';
comment on column public.product_recipes.yield      is '一個單位做幾份（水餃 1 包做 5 份 ⇒ 5）。一份用掉的量 ＝ 1 ÷ yield';

-- ── ② 存商品：多收 p_uses ─────────────────────────────────────
drop function if exists public.admin_upsert_product_tx(uuid, text, text, text, text, text, boolean, integer, integer, integer, boolean, boolean, text);

create or replace function public.admin_upsert_product_tx(
  p_id uuid, p_sku text, p_name text, p_category text, p_subcategory text, p_revenue_type text,
  p_tracks_stock boolean, p_unit_price integer, p_unit_cost integer, p_stock_qty integer,
  p_is_active boolean, p_is_available boolean, p_spec text default null, p_uses jsonb default null)
returns jsonb language plpgsql security definer set search_path to 'public' as $function$
declare
  v_org   uuid;
  v_staff uuid;
  v_sku   text := nullif(btrim(coalesce(p_sku, '')), '');
  v_name  text := nullif(btrim(coalesce(p_name, '')), '');
  v_spec  text := nullif(btrim(coalesce(p_spec, '')), '');   -- 空字串一律存 null
  v_stock integer;
  v_sys   boolean;
  v_old   text;
  v_row   products%rowtype;
  u       jsonb;
  v_key   text;
  v_keys  text[] := '{}';
begin
  if not public.can('product.write') then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '沒有權限編輯商品');
  end if;
  v_org   := public.current_org_id();
  v_staff := (select staff_id from public.current_staff());

  if v_sku is null  then return jsonb_build_object('ok', false, 'reason', 'sku_required',  'message', '請填貨號'); end if;
  if v_name is null then return jsonb_build_object('ok', false, 'reason', 'name_required', 'message', '請填品名'); end if;
  if p_category is null or p_category not in ('fnb', 'merch', 'service') then
    return jsonb_build_object('ok', false, 'reason', 'bad_category', 'message', '請選分類');
  end if;
  if p_revenue_type is null or p_revenue_type not in ('venue_fee', 'fnb', 'retail', 'other') then
    return jsonb_build_object('ok', false, 'reason', 'revenue_type_required', 'message', '請選營收類別');
  end if;
  if coalesce(p_unit_price, -1) < 0 then
    return jsonb_build_object('ok', false, 'reason', 'bad_price', 'message', '價格不可以是負的');
  end if;

  /* 一份用掉：先整組檢查完，才往下動商品（這支失敗是回 ok:false，不會把已經改的退回去） */
  if p_uses is not null then
    if jsonb_typeof(p_uses) <> 'array' or jsonb_array_length(p_uses) > 20 then
      return jsonb_build_object('ok', false, 'reason', 'bad_uses', 'message', '「一份用掉」的資料不對（最多 20 樣）');
    end if;
    for u in select value from jsonb_array_elements(p_uses) loop
      v_key := btrim(coalesce(u->>'item', ''));
      if coalesce(u->>'yield', '') !~ '^[0-9]{1,5}(\.[0-9]{1,6})?$' or (u->>'yield')::numeric <= 0 then
        return jsonb_build_object('ok', false, 'reason', 'bad_yield', 'message', '「一份用掉」每一樣都要填做幾份（大於 0）');
      end if;
      if v_key like 'g:%' then
        if btrim(substr(v_key, 3)) = '' or char_length(v_key) > 22 then
          return jsonb_build_object('ok', false, 'reason', 'bad_use_item', 'message', '「一份用掉」有一樣選的品項不對，請重選');
        end if;
      elsif v_key !~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
            or not exists (select 1 from inv_items i where i.id = v_key::uuid and i.org_id = v_org) then
        return jsonb_build_object('ok', false, 'reason', 'bad_use_item', 'message', '「一份用掉」有一樣選的品項不對，請重選');
      end if;
      if v_key = any (v_keys) then
        return jsonb_build_object('ok', false, 'reason', 'dup_use_item', 'message', '「一份用掉」同一樣東西選了兩次');
      end if;
      v_keys := v_keys || v_key;
    end loop;
  end if;

  /* 不盤點的商品庫存一律 0 —— 留著沒人維護的數字會誤導盤點。 */
  v_stock := case when coalesce(p_tracks_stock, true) then greatest(coalesce(p_stock_qty, 0), 0) else 0 end;

  if p_id is null then
    insert into products (org_id, sku, name, spec, category, subcategory, revenue_type,
                          tracks_stock, unit_price, unit_cost, stock_qty,
                          is_active, is_available, created_by, updated_by)
    values (v_org, v_sku, v_name, v_spec, p_category, nullif(p_subcategory, ''), p_revenue_type,
            coalesce(p_tracks_stock, true), p_unit_price, coalesce(p_unit_cost, 0), v_stock,
            coalesce(p_is_active, true), coalesce(p_is_available, true), v_staff, v_staff)
    returning * into v_row;
  else
    select is_system, sku into v_sys, v_old
      from products where id = p_id and org_id = v_org and deleted_at is null;
    if not found then
      return jsonb_build_object('ok', false, 'reason', 'not_found', 'message', '找不到這個商品');
    end if;

    /* 系統商品不可改貨號、不可停用：後端以固定貨號查它，改了開桌會找不到。品名與價格可以改。 */
    if v_sys and v_sku is distinct from v_old then
      return jsonb_build_object('ok', false, 'reason', 'system_sku_locked',
        'message', '系統商品的貨號不可更改（後端以此貨號查詢它）');
    end if;
    if v_sys and coalesce(p_is_active, true) = false then
      return jsonb_build_object('ok', false, 'reason', 'system_cannot_disable',
        'message', '系統商品不可停用，停用後開桌會找不到它');
    end if;

    update products
       set sku = v_sku, name = v_name, spec = v_spec, category = p_category,
           subcategory = nullif(p_subcategory, ''), revenue_type = p_revenue_type,
           tracks_stock = coalesce(p_tracks_stock, true),
           unit_price = p_unit_price, unit_cost = coalesce(p_unit_cost, 0),
           stock_qty = v_stock,
           is_active = coalesce(p_is_active, true),
           is_available = coalesce(p_is_available, true),
           updated_by = v_staff
     where id = p_id and org_id = v_org and deleted_at is null
    returning * into v_row;
  end if;

  if p_uses is not null then
    delete from product_recipes where product_id = v_row.id;
    insert into product_recipes (org_id, product_id, line_no, item_id, item_group, yield)
    select v_org, v_row.id, t.ord::int,
           case when btrim(t.u->>'item') not like 'g:%' then btrim(t.u->>'item')::uuid end,
           case when btrim(t.u->>'item') like 'g:%' then btrim(substr(btrim(t.u->>'item'), 3)) end,
           (t.u->>'yield')::numeric
      from jsonb_array_elements(p_uses) with ordinality t(u, ord);
  end if;

  return jsonb_build_object('ok', true, 'id', v_row.id, 'sku', v_row.sku);
exception
  when unique_violation then
    return jsonb_build_object('ok', false, 'reason', 'sku_taken',
      'message', '這個貨號已經有人用了');
end $function$;

grant execute on function public.admin_upsert_product_tx(uuid, text, text, text, text, text, boolean, integer, integer, integer, boolean, boolean, text, jsonb) to authenticated;

-- ── ③ 商品清單：多回 uses ─────────────────────────────────────
create or replace function public.admin_list_products_tx()
returns jsonb language plpgsql stable security definer set search_path to 'public' as $function$
declare v_org uuid;
begin
  if not public.can('product.write') then
    return jsonb_build_object('ok', false, 'reason', 'forbidden',
                              'message', '沒有權限查看商品');
  end if;
  v_org := public.current_org_id();

  return jsonb_build_object('ok', true, 'rows', coalesce((
    select jsonb_agg(jsonb_build_object(
      'id', p.id, 'sku', p.sku, 'name', p.name,
      'category', p.category, 'subcategory', p.subcategory,
      'revenue_type', p.revenue_type,
      'unit_price', p.unit_price, 'unit_cost', p.unit_cost,
      'tracks_stock', p.tracks_stock, 'stock_qty', p.stock_qty,
      'is_active', p.is_active, 'is_available', p.is_available,
      'is_system', p.is_system, 'discountable', p.discountable,
      'spec', p.spec,
      'uses', coalesce((select jsonb_agg(jsonb_build_object(
                                 'item', coalesce(r.item_id::text, 'g:' || r.item_group),
                                 'yield', r.yield) order by r.line_no)
                          from product_recipes r where r.product_id = p.id), '[]'::jsonb),
      'updated_at', p.updated_at
    ) order by p.category, p.sku)
    from products p
    where p.org_id = v_org and p.deleted_at is null
  ), '[]'::jsonb));
end $function$;

-- ── ④ 可以選的品項與單價 ──────────────────────────────────────
create or replace function public.admin_product_items_tx()
returns jsonb language plpgsql stable security definer set search_path to 'public' as $function$
declare
  v_org   uuid;
  v_today date := (now() at time zone 'Asia/Taipei')::date;
begin
  if not public.can('product.write') then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '沒有權限查看商品');
  end if;
  v_org := public.current_org_id();

  /* cost ＝ 現在一個單位實際多少錢：記住的進貨單價（一律是實付），有買幾送幾就攤進去（40 元買 25 送 1 ⇒ 38.46）
     q12 ＝ 近 12 個月進了多少（含送的）、p12 ＝ 其中花錢買的、a12 ＝ 付了多少（含攤到這一行的運費與折扣）；作廢的進貨單不算 */
  return jsonb_build_object('ok', true, 'rows', coalesce((
    select jsonb_agg(jsonb_build_object(
      'key', i.id, 'name', i.name, 'unit', i.unit, 'supplier', s.name, 'active', i.is_active, 'is_stock', i.is_stock,
      'cost', case when i.buy_price > 0
                   then round(i.buy_price * case when i.free_every > 0 and i.free_qty > 0
                                                 then i.free_every / (i.free_every + i.free_qty) else 1 end, 4) end,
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

grant execute on function public.admin_product_items_tx() to authenticated;

-- ============================================================
-- 驗證（單一 SELECT；行為另外跑 sql/checks/2026-12-14_驗商品一份用掉.sql）
-- ============================================================
select
  (select case when c.relrowsecurity and (select count(*) from pg_policies where schemaname = 'public' and tablename = 'product_recipes') = 0
                and not has_table_privilege('anon', c.oid, 'select') and not has_table_privilege('authenticated', c.oid, 'select')
               then '✅' else '🔴' end
     from pg_class c where c.oid = 'public.product_recipes'::regclass) as "① 新表鎖著（前端讀不到，只有函式進得來）",
  (select case when count(*) = 2 then '✅' else '🔴 ' || count(*) || ' 條' end
     from pg_constraint where conrelid = 'public.product_recipes'::regclass
      and conname in ('product_recipes_one_target', 'uq_product_recipes_line')) as "② 一行只能指一個品項或一類、同商品行號不重複",
  (select case when count(*) = 1 and max(pronargs) = 14 and bool_and(has_function_privilege('authenticated', oid, 'execute'))
                and not bool_or(has_function_privilege('anon', oid, 'execute')) then '✅' else '🔴 ' || count(*) || ' 版' end
     from pg_proc where pronamespace = 'public'::regnamespace and proname = 'admin_upsert_product_tx') as "③ 存商品只有一個版本（14 個參數）、後台叫得到、沒登入叫不到",
  (select case when count(*) = 1 and bool_and(prosecdef) and bool_and(has_function_privilege('authenticated', oid, 'execute'))
                and not bool_or(has_function_privilege('anon', oid, 'execute')) then '✅' else '🔴 ' || count(*) || ' 版' end
     from pg_proc where pronamespace = 'public'::regnamespace and proname = 'admin_product_items_tx') as "④ 品項單價那一支在、後台叫得到、沒登入叫不到",
  (select case when d ~ 'from product_recipes r' and d ~ '''discountable''' and d ~ '''spec''' then '✅' else '🔴' end
     from (select pg_get_functiondef('public.admin_list_products_tx'::regproc) d) x) as "⑤ 商品清單多回一份用掉（原本的欄位都還在）",
  (select string_agg(i.name || '：' || coalesce('一' || i.unit || ' ' || rtrim(rtrim(round(i.buy_price, 2)::text, '0'), '.') || ' 元', '還沒有進貨單價'), '、' order by i.name)
     from inv_items i where i.name in ('雞蛋', '青江菜', '水餃', '椒麻乾麵', '炸醬乾麵', '刀削牛肉麵')) as "⑥ 會用到的品項現在的進貨單價";
