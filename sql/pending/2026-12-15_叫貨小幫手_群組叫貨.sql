-- ============================================================
-- 2026-12-15 叫貨小幫手：把採購單的叫貨內容傳到跟廠商的 LINE 群組
--
-- 使用者：「我開一個官方帳號，名稱：叫貨小幫手」→ 機器人只在內部群組沒有衝突、按了才傳。
-- 「叫貨小幫手」是另一個 LINE 官方帳號（不是客人用的 MIGI 咪吉麻將），邀進跟廠商的群組之後，
-- 採購單卡片按「傳到叫貨群組」，系統替人把叫貨內容傳進去。則數算在叫貨小幫手自己的額度，不吃客人的成桌通知。
--
-- 這一份做的事：
--   ① line_bot_groups      叫貨小幫手在哪些群組裡（它被邀進群組時，Edge Function order-bot 記進來）
--   ② inv_supplier_groups  哪一家廠商、哪一間店 → 哪個群組（供應商頁選）
--   ③ inv_pos 多三欄        這張採購單傳過沒有、誰傳的、傳了幾次
--   ④ 叫貨內容只有一份       _inv_po_order_text（「複製給廠商」「LINE 叫貨」「傳到叫貨群組」三顆都用它）
--   ⑤ 五支函式
--        admin_order_bot_tx            後台讀：有哪些群組、這間店每家廠商綁哪個
--        admin_inv_supplier_group_tx   後台寫：綁定或解除（只有總部與老闆）
--        admin_inv_po_send_info_tx     後台讀：這張採購單的叫貨內容、會傳到哪個群組、傳過沒有
--        order_bot_group_tx            只給 Edge Function：加入／離開群組
--        order_bot_sent_tx             只給 Edge Function：傳成功之後記一筆
--
-- 🔴 傳訊息的是 Edge Function（要 LINE 的金鑰），資料庫不直接打 LINE。
--    Edge Function 用「按的人自己的登入」叫 admin_inv_po_send_info_tx ⇒ 能不能傳、傳什麼、傳到哪，全部由這裡決定，前端只送採購單的 id。
-- 不改任何既有函式（供應商的存檔、採購單的讀取都沒動）。
-- ============================================================

-- ① 叫貨小幫手在哪些群組
create table if not exists public.line_bot_groups (
  group_id   text primary key check (group_id ~ '^C[0-9a-f]{32}$'),
  org_id     uuid not null references public.orgs(id),
  name       text check (char_length(name) <= 120),
  joined_at  timestamptz not null default now(),
  left_at    timestamptz,                       -- 被請出群組或群組解散；有值 ⇒ 傳不進去了
  updated_at timestamptz not null default now()
);
comment on table public.line_bot_groups is '叫貨小幫手（LINE 官方帳號）加入過的群組。Edge Function order-bot 收到加入／離開事件時寫；前端不能直接讀寫';
alter table public.line_bot_groups enable row level security;

-- ② 廠商 × 門市 → 群組（客戶編號也是跟著店，同一個道理：同一家廠商，不同店可能是不同的群組）
create table if not exists public.inv_supplier_groups (
  supplier_id uuid not null references public.inv_suppliers(id),
  store_id    uuid not null references public.stores(id),
  org_id      uuid not null references public.orgs(id),
  group_id    text not null references public.line_bot_groups(group_id),
  updated_by_staff_id uuid references public.staff(id),
  updated_at  timestamptz not null default now(),
  primary key (supplier_id, store_id)
);
comment on table public.inv_supplier_groups is '這間店跟這家廠商的叫貨群組（叫貨小幫手在裡面的那一個）。只有總部與老闆能設';
alter table public.inv_supplier_groups enable row level security;

-- ③ 採購單：傳過沒有
alter table public.inv_pos add column if not exists line_sent_at timestamptz;
alter table public.inv_pos add column if not exists line_sent_by_staff_id uuid references public.staff(id);
alter table public.inv_pos add column if not exists line_sent_n int not null default 0;
comment on column public.inv_pos.line_sent_at is '叫貨小幫手最後一次把這張單傳到群組的時間（沒傳過是 null）。自己用 LINE 傳的不會記';
comment on column public.inv_pos.line_sent_n is '傳了幾次（再傳一次會加 1）';

-- ④ 叫貨內容（只有這一份）
create or replace function public._inv_po_qty(n numeric)
returns text language sql immutable
set search_path to 'public'
as $$
  -- 整數不帶小數、有千分位；其他最多三位小數、尾巴的 0 拿掉（同前端的 fmtQty）
  select case when n is null then '0'
              when n = trunc(n) then to_char(n, 'FM999,999,999,990')
              else rtrim(rtrim(to_char(round(n, 3), 'FM999,999,999,990.000'), '0'), '.') end;
$$;

create or replace function public._inv_po_order_text(p_id uuid)
returns text language plpgsql stable security definer
set search_path to 'public'
as $$
declare
  o      inv_pos%rowtype;
  v      text;
  v_cust text;
  l      record;
  q      numeric;
  t      text;
begin
  select * into o from inv_pos where id = p_id;
  if not found then return null; end if;
  v := '【叫貨】' || coalesce((select name from stores where id = o.store_id), '') || ' '
       || extract(month from o.ordered_on)::int || '/' || extract(day from o.ordered_on)::int;
  -- 客戶編號：廠商給這間店的，對方靠它查
  v_cust := nullif(btrim(coalesce((select customer_nos ->> o.store_id::text from inv_suppliers where id = o.supplier_id), '')), '');
  if v_cust is not null then v := v || E'\n' || '客戶編號 ' || v_cust; end if;
  for l in
    select pl.item_id, pl.qty, pl.buy_qty, pl.free_qty, pl.note, i.name, i.unit, i.buy_unit, i.buy_ratio
      from inv_po_lines pl left join inv_items i on i.id = pl.item_id
     where pl.po_id = o.id order by pl.line_no
  loop
    if l.item_id is null then
      t := nullif(btrim(coalesce(l.note, '')), '');
    else
      q := l.qty - coalesce(l.free_qty, 0);   -- 寫給廠商的是買的數量，送的另外括號寫
      -- 當初用整箱打的、而且剛好整箱 ⇒ 寫幾箱；不然寫幾個
      if coalesce(l.buy_qty, 0) <> 0 and coalesce(l.buy_ratio, 0) > 0 and mod(q, l.buy_ratio) = 0 then
        t := l.name || ' ' || public._inv_po_qty(q / l.buy_ratio) || ' ' || coalesce(l.buy_unit, '');
      else
        t := l.name || ' ' || public._inv_po_qty(q) || ' ' || coalesce(l.unit, '');
      end if;
      t := rtrim(t);
      if coalesce(l.free_qty, 0) > 0 then
        t := t || '（送 ' || public._inv_po_qty(l.free_qty) || ' ' || coalesce(l.unit, '') || '）';
      end if;
    end if;
    if t is not null then v := v || E'\n' || t; end if;
  end loop;
  if o.expected_on is not null then
    v := v || E'\n' || '希望 ' || extract(month from o.expected_on)::int || '/' || extract(day from o.expected_on)::int || ' 到貨';
  end if;
  if nullif(btrim(coalesce(o.note, '')), '') is not null then v := v || E'\n' || btrim(o.note); end if;
  return v || E'\n' || '單號 ' || o.doc_no;
end $$;

-- ⑤-1 後台讀：有哪些群組、這間店每家廠商綁哪個
create or replace function public.admin_order_bot_tx(p_store uuid)
returns jsonb language plpgsql stable security definer
set search_path to 'public'
as $$
declare
  v_org uuid := public.current_org_id();
begin
  if not public._inv_can(p_store) then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部與這間店的店長可以查看');
  end if;
  return jsonb_build_object('ok', true,
    'can_bind', public.can('finance.write'),
    'groups', (select coalesce(jsonb_agg(jsonb_build_object('id', g.group_id, 'name', coalesce(g.name, '（沒有名稱的群組）'), 'joined_at', g.joined_at)
                                         order by g.joined_at desc), '[]'::jsonb)
                 from line_bot_groups g where g.org_id = v_org and g.left_at is null),
    'binds', (select coalesce(jsonb_agg(jsonb_build_object('supplier_id', b.supplier_id, 'group_id', b.group_id,
                                                           'name', coalesce(g.name, '（沒有名稱的群組）'), 'active', g.left_at is null)), '[]'::jsonb)
                from inv_supplier_groups b join line_bot_groups g on g.group_id = b.group_id
               where b.org_id = v_org and b.store_id = p_store));
end $$;

-- ⑤-2 後台寫：綁定或解除（p_group 給 null 或空字串 ＝ 解除）
create or replace function public.admin_inv_supplier_group_tx(p_supplier uuid, p_store uuid, p_group text)
returns jsonb language plpgsql security definer
set search_path to 'public'
as $$
declare
  v_org   uuid := public.current_org_id();
  v_staff uuid := (select staff_id from public.current_staff());
  v_group text := nullif(btrim(coalesce(p_group, '')), '');
begin
  if not public.can('finance.write') then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部可以設定叫貨群組');
  end if;
  if not exists (select 1 from inv_suppliers s where s.id = p_supplier and s.org_id = v_org) then
    return jsonb_build_object('ok', false, 'reason', 'not_found', 'message', '找不到這個供應商');
  end if;
  if not exists (select 1 from stores st where st.id = p_store and st.org_id = v_org and st.deleted_at is null) then
    return jsonb_build_object('ok', false, 'reason', 'bad_store', 'message', '找不到這間門市');
  end if;
  if v_group is null then
    delete from inv_supplier_groups where supplier_id = p_supplier and store_id = p_store;
    return jsonb_build_object('ok', true, 'group_id', null);
  end if;
  if not exists (select 1 from line_bot_groups g where g.group_id = v_group and g.org_id = v_org and g.left_at is null) then
    return jsonb_build_object('ok', false, 'reason', 'bad_group', 'message', '叫貨小幫手不在這個群組裡，請先把它邀進去');
  end if;
  insert into inv_supplier_groups (supplier_id, store_id, org_id, group_id, updated_by_staff_id)
  values (p_supplier, p_store, v_org, v_group, v_staff)
  on conflict (supplier_id, store_id) do update
     set group_id = excluded.group_id, updated_by_staff_id = excluded.updated_by_staff_id, updated_at = now();
  return jsonb_build_object('ok', true, 'group_id', v_group);
end $$;

-- ⑤-3 後台讀：這張採購單的叫貨內容、會傳到哪個群組、傳過沒有
--     Edge Function 也用按的人的登入叫這一支，再決定要不要傳（所以多回 group_id 與 staff_id）
create or replace function public.admin_inv_po_send_info_tx(p_id uuid)
returns jsonb language plpgsql stable security definer
set search_path to 'public'
as $$
declare
  v_org uuid := public.current_org_id();
  o     inv_pos%rowtype;
  g     line_bot_groups%rowtype;
begin
  select * into o from inv_pos where id = p_id and org_id = v_org;
  if not found then
    return jsonb_build_object('ok', false, 'reason', 'not_found', 'message', '找不到這張採購單');
  end if;
  if not public._inv_can(o.store_id) then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部與這間店的店長可以查看採購單');
  end if;
  select lg.* into g from inv_supplier_groups b join line_bot_groups lg on lg.group_id = b.group_id
   where b.supplier_id = o.supplier_id and b.store_id = o.store_id and lg.left_at is null;
  return jsonb_build_object('ok', true,
    'text', public._inv_po_order_text(o.id),
    -- 等老闆核准、已取消的單不叫貨（跟「複製給廠商」同一個條件）
    'can_send', o.status not in ('pending', 'cancelled'),
    'group', case when g.group_id is null then null else jsonb_build_object('id', g.group_id, 'name', coalesce(g.name, '（沒有名稱的群組）')) end,
    'sent_at', o.line_sent_at, 'sent_n', o.line_sent_n,
    'sent_by', (select name from staff where id = o.line_sent_by_staff_id),
    'staff_id', (select staff_id from public.current_staff()));
end $$;

-- ⑤-4 只給 Edge Function：加入／離開群組
create or replace function public.order_bot_group_tx(p_group text, p_name text, p_event text)
returns jsonb language plpgsql security definer
set search_path to 'public'
as $$
declare
  v_org  uuid := (select id from orgs order by created_at limit 1);
  v_name text := nullif(left(btrim(coalesce(p_name, '')), 120), '');
begin
  if coalesce(p_group, '') !~ '^C[0-9a-f]{32}$' then
    return jsonb_build_object('ok', false, 'reason', 'bad_group');
  end if;
  if p_event = 'join' then
    insert into line_bot_groups (group_id, org_id, name) values (p_group, v_org, v_name)
    on conflict (group_id) do update
       set name = coalesce(excluded.name, line_bot_groups.name), joined_at = now(), left_at = null, updated_at = now();
  elsif p_event = 'leave' then
    update line_bot_groups set left_at = now(), updated_at = now() where group_id = p_group and left_at is null;
  else
    return jsonb_build_object('ok', false, 'reason', 'bad_event');
  end if;
  return jsonb_build_object('ok', true);
end $$;

-- ⑤-5 只給 Edge Function：傳成功之後記一筆
create or replace function public.order_bot_sent_tx(p_po uuid, p_staff uuid)
returns jsonb language plpgsql security definer
set search_path to 'public'
as $$
declare
  v_at timestamptz;
begin
  update inv_pos set line_sent_at = now(), line_sent_n = line_sent_n + 1,
                     line_sent_by_staff_id = (select id from staff where id = p_staff)
   where id = p_po returning line_sent_at into v_at;
  if v_at is null then return jsonb_build_object('ok', false, 'reason', 'not_found'); end if;
  return jsonb_build_object('ok', true, 'sent_at', v_at);
end $$;

-- 授權：兩張表前端碰不到；admin_ 三支給登入的人（函式自己問身分）；order_bot_ 兩支只給服務身分；底線開頭的不給前端
revoke all on table public.line_bot_groups, public.inv_supplier_groups from public, anon, authenticated;
revoke execute on function public._inv_po_qty(numeric), public._inv_po_order_text(uuid) from public, anon, authenticated;
revoke execute on function public.admin_order_bot_tx(uuid), public.admin_inv_supplier_group_tx(uuid, uuid, text), public.admin_inv_po_send_info_tx(uuid) from public, anon;
grant  execute on function public.admin_order_bot_tx(uuid), public.admin_inv_supplier_group_tx(uuid, uuid, text), public.admin_inv_po_send_info_tx(uuid) to authenticated;
revoke execute on function public.order_bot_group_tx(text, text, text), public.order_bot_sent_tx(uuid, uuid) from public, anon, authenticated;
grant  execute on function public.order_bot_group_tx(text, text, text), public.order_bot_sent_tx(uuid, uuid) to service_role;

-- ============================================================
-- 驗證（只讀；結果在最後那一格）
-- ============================================================
do $$
declare
  v_msg text := '';
  v_n   int;
  v_po  uuid := (select id from inv_pos order by created_at desc limit 1);
  fns   text[] := array['_inv_po_qty', '_inv_po_order_text', 'admin_order_bot_tx', 'admin_inv_supplier_group_tx',
                        'admin_inv_po_send_info_tx', 'order_bot_group_tx', 'order_bot_sent_tx'];
begin
  -- ① 兩張表：有、開了資料列保護、沒有任何讀寫規則（＝前端完全碰不到）
  select count(*) into v_n from pg_class c
   where c.relnamespace = 'public'::regnamespace and c.relname in ('line_bot_groups', 'inv_supplier_groups') and c.relrowsecurity
     and not exists (select 1 from pg_policies p where p.schemaname = 'public' and p.tablename = c.relname)
     and not has_table_privilege('anon', c.oid, 'select') and not has_table_privilege('authenticated', c.oid, 'select');
  v_msg := v_msg || case when v_n = 2 then '✅' else '🔴 ' || v_n || '/2' end || ' ① 兩張表都在，前端讀不到' || E'\n';

  -- ② 採購單三欄
  select count(*) into v_n from information_schema.columns
   where table_schema = 'public' and table_name = 'inv_pos' and column_name in ('line_sent_at', 'line_sent_by_staff_id', 'line_sent_n');
  v_msg := v_msg || case when v_n = 3 then '✅' else '🔴 ' || v_n || '/3' end || ' ② 採購單多了「傳過沒有」三欄' || E'\n';

  -- ③ 七支函式各一個版本
  select count(*) into v_n from (select proname from pg_proc where pronamespace = 'public'::regnamespace and proname = any(fns)
                                  group by proname having count(*) = 1) x;
  v_msg := v_msg || case when v_n = 7 then '✅' else '🔴 ' || v_n || '/7' end || ' ③ 七支函式各一個版本' || E'\n';

  -- ④ 授權：沒登入的一支都叫不動；登入的只叫得動 admin_ 三支；服務身分叫得動 order_bot_ 兩支
  select count(*) into v_n from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = any(fns)
     and has_function_privilege('anon', p.oid, 'execute');
  v_msg := v_msg || case when v_n = 0
      and (select count(*) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = any(fns)
              and has_function_privilege('authenticated', p.oid, 'execute')) = 3
      and (select bool_and(has_function_privilege('authenticated', p.oid, 'execute')) from pg_proc p
            where p.pronamespace = 'public'::regnamespace and p.proname like 'admin\_%' escape '\' and p.proname = any(fns))
      and (select bool_and(has_function_privilege('service_role', p.oid, 'execute')) from pg_proc p
            where p.pronamespace = 'public'::regnamespace and p.proname like 'order\_bot\_%' escape '\')
    then '✅' else '🔴 沒登入叫得動 ' || v_n || ' 支' end || ' ④ 沒登入的都叫不動；登入的只叫得動後台那三支；傳訊息用的兩支只給服務身分' || E'\n';

  -- ⑤ 數量的寫法
  v_msg := v_msg || case when public._inv_po_qty(2) = '2' and public._inv_po_qty(1000) = '1,000' and public._inv_po_qty(0.5) = '0.5'
                          and public._inv_po_qty(1.250) = '1.25' and public._inv_po_qty(12.3456) = '12.346'
                         then '✅' else '🔴 ' || public._inv_po_qty(2) || '｜' || public._inv_po_qty(1000) || '｜' || public._inv_po_qty(0.5) || '｜' || public._inv_po_qty(1.250) end
           || ' ⑤ 數量寫法：2、1,000、0.5、1.25、12.346' || E'\n';

  -- ⑥ 拿最新一張採購單組一次叫貨內容（讓你看一眼長什麼樣）
  v_msg := v_msg || case when v_po is null then '⚪ ⑥ 線上還沒有採購單，組不出範例'
                         else '⑥ 最新一張採購單的叫貨內容：' || E'\n' || coalesce(public._inv_po_order_text(v_po), '🔴 組不出來') end;

  perform set_config('migi.order_bot', v_msg, true);
end $$;

select coalesce(nullif(current_setting('migi.order_bot', true), ''), '🔴 沒有驗證訊息') as "驗證";
