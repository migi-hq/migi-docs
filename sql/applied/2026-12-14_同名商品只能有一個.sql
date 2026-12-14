-- ============================================================
-- 2026-12-14 同名的商品只能有一個
-- 使用者在正式站打開水餃的「在 POS 販售」，差一點建出第二個水餃：「所以這就是剛剛提到問題，要怎麼防止？」
--
-- 商品現在可以從兩個地方建（商品管理、庫存總覽的「在 POS 販售」）。三道防線：
--   ① 前端：打開開關時，POS 已經有名字對得上的商品就先問要不要接上它（migi-admin lib/PosSell.jsx）
--   ② 這一份：存商品時後端擋同名（停用的也算、刪掉的不算），訊息講出是哪一個貨號
--   ③ 這一份：唯一索引 uq_products_name —— 直接用 SQL 建商品、或兩個人同時建，也擋得住
-- 存商品的簽名不變 ⇒ CREATE OR REPLACE，GRANT 不會掉。
-- 線上 12-14 查過：沒有任何兩個商品同名（含停用的）⇒ 索引建得起來。
-- ============================================================

create unique index if not exists uq_products_name on public.products (org_id, btrim(name)) where deleted_at is null;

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
  v_dup   record;
  v_con   text;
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

  /* 同名的商品只能有一個（停用的也算；刪掉的不算）。
     商品可以從兩個地方建（商品管理、庫存總覽的「在 POS 販售」），不擋的話 POS 上會出現兩個水餃，報表與成本都會分成兩半。 */
  select p.sku, p.is_active into v_dup
    from products p
   where p.org_id = v_org and p.deleted_at is null and btrim(p.name) = v_name and (p_id is null or p.id <> p_id)
   limit 1;
  if found then
    return jsonb_build_object('ok', false, 'reason', 'dup_name', 'message',
      '已經有「' || v_name || '」這個商品了（' || v_dup.sku || case when v_dup.is_active then '' else '，目前停用' end
      || '）。要改它請到商品管理點那一個；真的要另外賣一種，請取不一樣的品名');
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
    get stacked diagnostics v_con = constraint_name;
    if v_con = 'uq_products_name' then   -- 兩個人同時建同名的：前面那道檢查兩邊都過，由唯一索引擋下後到的
      return jsonb_build_object('ok', false, 'reason', 'dup_name', 'message', '已經有同名的商品了，請取不一樣的品名');
    end if;
    return jsonb_build_object('ok', false, 'reason', 'sku_taken',
      'message', '這個貨號已經有人用了');
end $function$;

-- ============================================================
-- 驗證（單一 SELECT；行為另外跑 sql/checks/2026-12-14_驗同名商品擋下.sql）
-- ============================================================
select
  (select case when count(*) = 1 and bool_and(indisunique and indisvalid) then '✅' else '🔴' end
     from pg_index x join pg_class c on c.oid = x.indexrelid where c.relname = 'uq_products_name') as "① 同名的唯一索引建好、有效",
  (select case when count(*) = 1 and max(pronargs) = 14 and bool_and(has_function_privilege('authenticated', oid, 'execute'))
                and not bool_or(has_function_privilege('anon', oid, 'execute')) then '✅' else '🔴 ' || count(*) || ' 版' end
     from pg_proc where pronamespace = 'public'::regnamespace and proname = 'admin_upsert_product_tx') as "② 存商品還是一個版本、後台叫得到、沒登入叫不到",
  (select case when d ~ 'v_dup\.sku' and d ~ 'from product_recipes where product_id' and d ~ 'system_sku_locked' then '✅' else '🔴' end
     from (select pg_get_functiondef(oid) d from pg_proc where pronamespace = 'public'::regnamespace and proname = 'admin_upsert_product_tx') x) as "③ 存商品多了同名那一道（一份用掉與系統商品的保護都還在）",
  (select count(*) || ' 個商品、' || count(distinct btrim(name)) || ' 個名字' from products where deleted_at is null) as "④ 現在的商品（兩個數字要一樣）";
