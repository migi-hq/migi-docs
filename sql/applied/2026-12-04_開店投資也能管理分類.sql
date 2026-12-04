/* ============================================================
   開店投資也能管理分類（新增、改名、改會計科目、停用、刪除）
   2026-12-04 · 使用者：「開店投資也要管理分類」
   接在 sql/applied/2026-12-04_費用分類管理.sql 與 2026-12-04_開店投資三大類.sql 之後。

   規則跟費用一樣，差別只有兩個：
     · 開店投資沒有「固定或變動」（那是損益兩平用的，開店投資不進損益）⇒ cost_behavior 一律存 null、不檢查 p_behavior
     · 會計科目只能選開店投資那幾個（fin_accounts.kind = 'capex'），費用的科目選不到，反過來也一樣
   種類由大類決定：新增時看 p_parent 是哪一種大類；修改、停用、刪除看那個細項本身是哪一種。
   大類（費用 6 個、開店投資 3 個）都不能動；營收不在這裡管。

   🔴 admin_fin_categories_tx 改簽名（多一個 p_kind）⇒ 先 DROP 舊的、重建、補 grant（硬規則 2）。
     另外三支簽名不變，CREATE OR REPLACE 授權會留著。
   ============================================================ */

drop function if exists public.admin_fin_categories_tx();

-- ── 1. 讀：p_kind = 'expense' 或 'capex' ─────────────────
create or replace function public.admin_fin_categories_tx(p_kind text)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $function$
begin
  if not public.can('finance.write') then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部可以管理分類');
  end if;
  if p_kind is null or p_kind not in ('expense', 'capex') then
    return jsonb_build_object('ok', false, 'reason', 'bad_kind', 'message', '只能管理費用或開店投資的分類');
  end if;
  return jsonb_build_object(
    'ok', true,
    'kind', p_kind,
    'accounts', (select coalesce(jsonb_agg(a.name order by a.sort), '[]'::jsonb)
                   from fin_accounts a where a.kind = p_kind),
    'groups', (select coalesce(jsonb_agg(jsonb_build_object('code', g.code, 'label', g.label) order by g.sort), '[]'::jsonb)
                 from fin_categories g where g.kind = p_kind and g.is_group),
    'items', (select coalesce(jsonb_agg(jsonb_build_object(
                       'code', c.code, 'parent', c.parent_code, 'label', c.label,
                       'account', c.account, 'behavior', c.cost_behavior, 'active', c.is_active,
                       'n', (select count(*) from fin_entries e where e.category_code = c.code and e.deleted_at is null),
                       'used', exists (select 1 from fin_entries e where e.category_code = c.code))
                     order by c.sort), '[]'::jsonb)
                from fin_categories c where c.kind = p_kind and not c.is_group)
  );
end $function$;

revoke execute on function public.admin_fin_categories_tx(text) from public, anon;
grant execute on function public.admin_fin_categories_tx(text) to authenticated;

-- ── 2. 新增或修改：種類跟著大類 ───────────────────────────
create or replace function public.admin_fin_category_save_tx(
  p_code text, p_parent text, p_label text, p_account text, p_behavior text)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_staff  uuid := (select staff_id from public.current_staff());
  v_label  text := btrim(coalesce(p_label, ''));
  v_parent text;
  v_kind   text;
  v_beh    text;
  v_code   text;
  v_sort   int;
begin
  if not public.can('finance.write') then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部可以管理分類');
  end if;

  -- 先認出種類：新增看大類、修改看細項本身
  if p_code is null then
    select g.code, g.kind into v_parent, v_kind from fin_categories g
     where g.code = p_parent and g.kind in ('expense', 'capex') and g.is_group;
    if v_parent is null then
      return jsonb_build_object('ok', false, 'reason', 'bad_parent', 'message', '找不到這個大類，請重新整理');
    end if;
  else
    select c.parent_code, c.kind into v_parent, v_kind from fin_categories c
     where c.code = p_code and c.kind in ('expense', 'capex') and not c.is_group;
    if v_parent is null then
      return jsonb_build_object('ok', false, 'reason', 'not_found', 'message', '找不到這個細項，請重新整理');
    end if;
  end if;

  if v_label = '' then
    return jsonb_build_object('ok', false, 'reason', 'empty_label', 'message', '名稱不能空白');
  end if;
  if char_length(v_label) > 20 then
    return jsonb_build_object('ok', false, 'reason', 'long_label', 'message', '名稱最多 20 個字');
  end if;
  if not exists (select 1 from fin_accounts a where a.name = p_account and a.kind = v_kind) then
    return jsonb_build_object('ok', false, 'reason', 'bad_account', 'message', '請從清單選一個會計科目');
  end if;
  if v_kind = 'expense' then
    if p_behavior is null or p_behavior not in ('fixed', 'variable') then
      return jsonb_build_object('ok', false, 'reason', 'bad_behavior', 'message', '請選固定或變動');
    end if;
    v_beh := p_behavior;
  else
    v_beh := null;   -- 開店投資不分固定或變動
  end if;

  if exists (select 1 from fin_categories c
              where c.kind = v_kind and not c.is_group
                and lower(btrim(c.label)) = lower(v_label)
                and c.code is distinct from p_code) then
    return jsonb_build_object('ok', false, 'reason', 'dup_label', 'message', '已經有叫「' || v_label || '」的細項');
  end if;

  if p_code is null then
    loop
      v_code := case when v_kind = 'capex' then 'cap' else replace(v_parent, 'grp_', '') end
                || '_' || substr(md5(gen_random_uuid()::text), 1, 6);
      exit when not exists (select 1 from fin_categories where code = v_code);
    end loop;
    select coalesce(max(c.sort), (select g.sort from fin_categories g where g.code = v_parent)) + 10 into v_sort
      from fin_categories c where c.parent_code = v_parent;
    insert into fin_categories (code, kind, label, sort, is_active, parent_code, is_group, account, cost_behavior,
                                created_by_staff_id, updated_by_staff_id, updated_at)
    values (v_code, v_kind, v_label, v_sort, true, v_parent, false, p_account, v_beh,
            v_staff, v_staff, now());
    return jsonb_build_object('ok', true, 'code', v_code, 'created', true);
  end if;

  update fin_categories
     set label = v_label, account = p_account, cost_behavior = v_beh,
         updated_by_staff_id = v_staff, updated_at = now()
   where code = p_code;
  return jsonb_build_object('ok', true, 'code', p_code, 'created', false);
end $function$;

-- ── 3. 停用／重新啟用 ───────────────────────────────────
create or replace function public.admin_fin_category_active_tx(p_code text, p_active boolean)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_staff uuid := (select staff_id from public.current_staff());
begin
  if not public.can('finance.write') then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部可以管理分類');
  end if;
  if p_active is null then
    return jsonb_build_object('ok', false, 'reason', 'bad_value', 'message', '沒有指定要停用還是啟用');
  end if;
  update fin_categories
     set is_active = p_active, updated_by_staff_id = v_staff, updated_at = now()
   where code = p_code and kind in ('expense', 'capex') and not is_group;
  if not found then
    return jsonb_build_object('ok', false, 'reason', 'not_found', 'message', '找不到這個細項，請重新整理');
  end if;
  return jsonb_build_object('ok', true, 'code', p_code, 'active', p_active);
end $function$;

-- ── 4. 刪除（只有沒登記過的）────────────────────────────
create or replace function public.admin_fin_category_delete_tx(p_code text)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $function$
begin
  if not public.can('finance.write') then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部可以管理分類');
  end if;
  if not exists (select 1 from fin_categories where code = p_code and kind in ('expense', 'capex') and not is_group) then
    return jsonb_build_object('ok', false, 'reason', 'not_found', 'message', '找不到這個細項，請重新整理');
  end if;
  -- 連已刪除的那幾筆也算：那些還指著這個細項（外鍵），刪掉的話舊帳就沒有類別
  if exists (select 1 from fin_entries e where e.category_code = p_code) then
    return jsonb_build_object('ok', false, 'reason', 'used', 'message', '登記過的細項不能刪，可以停用');
  end if;
  delete from fin_categories where code = p_code;
  return jsonb_build_object('ok', true, 'code', p_code);
end $function$;

-- ── 驗證（單一 SELECT，不 raise）────────────────────────
-- 期望：讀清單那支只有新的一個版本（帶 p_kind）、登記的人叫得到、沒登入叫不到；
--      另外三支都看得到「費用或開店投資」的判斷、授權還在
select
  case when (select count(*) from pg_proc where pronamespace = 'public'::regnamespace and proname = 'admin_fin_categories_tx') = 1
        and has_function_privilege('authenticated', 'public.admin_fin_categories_tx(text)'::regprocedure, 'EXECUTE')
        and not has_function_privilege('anon', 'public.admin_fin_categories_tx(text)'::regprocedure, 'EXECUTE')
       then '✅ ① 讀清單那支：只有帶種類的新版本，授權對' else '🔴 ① 讀清單那支的版本或授權不對' end
  || E'\n' ||
  case when (select count(*) from pg_proc p
              where p.pronamespace = 'public'::regnamespace
                and p.proname in ('admin_fin_category_save_tx', 'admin_fin_category_active_tx', 'admin_fin_category_delete_tx')
                and pg_get_functiondef(p.oid) ~ 'kind in \(''expense'', ''capex''\)'
                and has_function_privilege('authenticated', p.oid, 'EXECUTE')
                and not has_function_privilege('anon', p.oid, 'EXECUTE')) = 3
       then '✅ ② 新增、停用、刪除三支都能管開店投資，授權還在' else '🔴 ② 新增、停用、刪除那三支不對' end
  || E'\n' ||
  case when (select count(*) from pg_proc where pronamespace = 'public'::regnamespace
              and proname in ('admin_fin_category_save_tx', 'admin_fin_category_active_tx', 'admin_fin_category_delete_tx')) = 3
       then '✅ ③ 每支只有一個版本' else '🔴 ③ 出現多載版本' end
  as "驗證";
