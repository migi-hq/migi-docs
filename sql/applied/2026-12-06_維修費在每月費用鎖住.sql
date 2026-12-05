/* ============================================================
   從「登記維修」順便記的修繕費：每月費用看得出來源，而且只能回資產清冊改（2026-12-06 使用者：「可以照做」）
   在 Supabase Dashboard 的 SQL Editor 整份貼上執行一次。

   ── 為什麼 ──
   世界級做法（QuickBooks、Xero、NetSuite）：來源是系統記的，不寫進備註；
   從別的單據產生的那一筆，不在費用清單直接改金額或刪除，要回原單據改 —— 兩邊才不會對不上。
   在此之前：在每月費用把那筆修繕費改成別的金額，資產履歷上的維修金額還是舊的，而且不報錯。

   ── 做了什麼 ──
   ① admin_fin_range_tx：每一筆費用多回 repair（來自哪項財產的維修：asset_id／asset_code／asset_name），沒有就是 null
   ② admin_fin_save_entry_tx：那一筆不能改金額、細項、門市（日期與備註照樣可以改）
   ③ admin_fin_delete_entry_tx：那一筆不能刪，要到資產清冊刪那筆維修紀錄（修繕費會一起刪）
   「連著」的定義只有一句：有一筆還沒刪的維修履歷指著它，而且那項財產還沒被刪
   （財產被刪掉的話就不再鎖，免得那筆費用永遠改不動）。三支函式用同一個寫法。
   三支簽名都沒變 ⇒ create or replace，不會丟授權。
   ============================================================ */

-- ── ① 期間清單 ──
create or replace function public.admin_fin_range_tx(p_store uuid, p_from date, p_to date)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare
  v_org uuid := public.current_org_id();
begin
  if not public.can('finance.read') then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部可以查看營收與費用');
  end if;
  if p_from is null or p_to is null or p_from > p_to then
    return jsonb_build_object('ok', false, 'reason', 'bad_range', 'message', '期間的起日要在訖日之前');
  end if;
  if not exists (select 1 from stores where id = p_store and org_id = v_org and deleted_at is null) then
    return jsonb_build_object('ok', false, 'reason', 'bad_store', 'message', '找不到這間門市');
  end if;

  return jsonb_build_object(
    'ok', true,
    'from', p_from,
    'to', p_to,
    'expenses', (
      select coalesce(jsonb_agg(jsonb_build_object('id', e.id, 'date', e.entry_date, 'code', e.category_code,
                                                   'amount', e.amount, 'note', e.note, 'fixed', e.is_fixed,
                                                   'repair', case when r.asset_id is not null then
                                                     jsonb_build_object('asset_id', r.asset_id, 'asset_code', r.code, 'asset_name', r.name) end)
                                order by e.entry_date, e.created_at), '[]'::jsonb)
        from fin_entries e
        left join lateral (
          select v.asset_id, a.code, a.name
            from fin_asset_events v join fin_assets a on a.id = v.asset_id and a.deleted_at is null
           where v.entry_id = e.id and v.kind = 'repair' and v.deleted_at is null
           limit 1) r on true
       where e.store_id = p_store and e.org_id = v_org and e.kind = 'expense' and e.deleted_at is null
         and e.entry_date between p_from and p_to)
  );
end $$;

-- ── ② 存檔：維修費不能改金額、細項、門市 ──
create or replace function public.admin_fin_save_entry_tx(p_id uuid, p_store uuid, p_date date, p_code text, p_amount bigint, p_note text,
                                                          p_fixed boolean default false, p_from uuid default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  v_org   uuid := public.current_org_id();
  v_staff uuid := (select staff_id from public.current_staff());
  v_today date := (now() at time zone 'Asia/Taipei')::date;
  v_kind  text;
  v_note  text := nullif(left(btrim(coalesce(p_note, '')), 200), '');
  v_fixed boolean;
  v_id    uuid;
  v_old   fin_entries%rowtype;
  v_asset text;
begin
  if not public.can('finance.write') then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部可以登記營收與費用');
  end if;
  if not exists (select 1 from stores where id = p_store and org_id = v_org and deleted_at is null) then
    return jsonb_build_object('ok', false, 'reason', 'bad_store', 'message', '找不到這間門市');
  end if;
  if p_date is null or p_date > v_today or p_date < date '2015-01-01' then
    return jsonb_build_object('ok', false, 'reason', 'bad_date', 'message', '日期不對：不能登記未來的日期');
  end if;
  -- 類別決定它是費用還是開店投資；只能選細項（大類只用來分組）；營收不走這一支
  -- 停用的細項：只有「改一筆本來就是這個細項的」可以
  select c.kind into v_kind from fin_categories c
   where c.code = p_code and c.kind in ('expense', 'capex') and not c.is_group
     and (c.is_active
          or (p_id is not null and exists (select 1 from fin_entries x
                                            where x.id = p_id and x.category_code = p_code and x.deleted_at is null)));
  if v_kind is null then
    return jsonb_build_object('ok', false, 'reason', 'bad_category', 'message', '請選一個細項（例如租金、電費）');
  end if;
  if p_amount is null or p_amount <= 0 then
    return jsonb_build_object('ok', false, 'reason', 'bad_amount', 'message', '金額要大於 0');
  end if;
  v_fixed := coalesce(p_fixed, false) and v_kind = 'expense';   -- 開店投資沒有每月固定

  if p_id is null then
    -- 從「還沒登記」那一列登記：p_from 要是同一間店、上個月的一筆費用，而且這個月還沒登記過
    if p_from is not null then
      if not exists (select 1 from fin_entries f
                      where f.id = p_from and f.org_id = v_org and f.store_id = p_store and f.kind = 'expense'
                        and f.deleted_at is null
                        and f.entry_date >= (date_trunc('month', p_date) - interval '1 month')::date
                        and f.entry_date < date_trunc('month', p_date)::date) then
        return jsonb_build_object('ok', false, 'reason', 'bad_from', 'message', '找不到上個月的那一筆，請重新整理');
      end if;
      if exists (select 1 from fin_entries c where c.from_entry_id = p_from and c.deleted_at is null) then
        return jsonb_build_object('ok', false, 'reason', 'already', 'message', '這一筆這個月已經登記過了，請重新整理');
      end if;
    end if;

    insert into fin_entries (org_id, store_id, entry_date, kind, category_code, amount, note,
                             is_fixed, from_entry_id, source, created_by_staff_id, updated_by_staff_id)
    values (v_org, p_store, p_date, v_kind, p_code, p_amount, v_note,
            v_fixed, p_from, 'manual', v_staff, v_staff)
    returning id into v_id;
    return jsonb_build_object('ok', true, 'id', v_id, 'created', true);
  end if;

  -- 從資產清冊「登記維修」順便記的修繕費：金額、細項、門市只能回資產清冊改（日期與備註可以）
  select * into v_old from fin_entries where id = p_id and org_id = v_org and deleted_at is null;
  select a.code || ' ' || a.name into v_asset
    from fin_asset_events v join fin_assets a on a.id = v.asset_id and a.deleted_at is null
   where v.entry_id = p_id and v.kind = 'repair' and v.deleted_at is null
   limit 1;
  if v_asset is not null and (v_old.amount <> p_amount or v_old.category_code <> p_code or v_old.store_id <> p_store) then
    return jsonb_build_object('ok', false, 'reason', 'from_repair',
      'message', '這筆修繕費是從財產「' || v_asset || '」的維修紀錄登記的，金額與細項請到資產清冊改');
  end if;

  -- 修改：來源（從哪一筆來、是不是自動帶入的）不跟著改
  update fin_entries
     set store_id = p_store, entry_date = p_date, kind = v_kind, category_code = p_code,
         amount = p_amount, note = v_note, is_fixed = case when v_asset is not null then false else v_fixed end,
         updated_by_staff_id = v_staff, updated_at = now()
   where id = p_id and org_id = v_org and deleted_at is null and kind in ('expense', 'capex')
  returning id into v_id;
  if v_id is null then
    return jsonb_build_object('ok', false, 'reason', 'not_found', 'message', '找不到這一筆，可能已經被刪除');
  end if;
  return jsonb_build_object('ok', true, 'id', v_id, 'created', false);
end $$;

-- ── ③ 刪除：維修費不能在這裡刪 ──
create or replace function public.admin_fin_delete_entry_tx(p_id uuid)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  v_org   uuid := public.current_org_id();
  v_staff uuid := (select staff_id from public.current_staff());
  v_id    uuid;
  v_asset text;
begin
  if not public.can('finance.write') then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部可以登記營收與費用');
  end if;
  select a.code || ' ' || a.name into v_asset
    from fin_entries e join fin_assets a on a.id = e.asset_id and a.deleted_at is null
   where e.id = p_id and e.org_id = v_org;
  if v_asset is not null then
    return jsonb_build_object('ok', false, 'reason', 'in_asset',
                              'message', '這筆付款屬於財產「' || v_asset || '」，請先到資產清冊把它移出再刪');
  end if;
  select a.code || ' ' || a.name into v_asset
    from fin_asset_events v join fin_assets a on a.id = v.asset_id and a.deleted_at is null
   where v.entry_id = p_id and v.kind = 'repair' and v.deleted_at is null and v.org_id = v_org
   limit 1;
  if v_asset is not null then
    return jsonb_build_object('ok', false, 'reason', 'from_repair',
      'message', '這筆修繕費是從財產「' || v_asset || '」的維修紀錄登記的，請到資產清冊刪那筆維修紀錄（修繕費會一起刪）');
  end if;
  update fin_entries
     set deleted_at = now(), updated_by_staff_id = v_staff, updated_at = now()
   where id = p_id and org_id = v_org and deleted_at is null and kind in ('expense', 'capex')
  returning id into v_id;
  if v_id is null then
    return jsonb_build_object('ok', false, 'reason', 'not_found', 'message', '找不到這一筆，可能已經被刪除');
  end if;
  return jsonb_build_object('ok', true);
end $$;

-- ============================================================
-- 驗證（單一 SELECT，不 raise —— 硬規則 1.8）。行為另外跑 sql/checks/2026-12-06_驗維修費鎖住.sql
-- 函式數期望：520（12-06 財產履歷之後）＋ 0 支新的 ＝ 520
-- ============================================================
select string_agg(格, E'\n' order by 序) as "驗證" from (
  select 1 as 序, case when pg_get_functiondef('public.admin_fin_range_tx'::regproc) ~ '''repair'','
                  then '✅ ① 期間清單多回 repair' else '🔴 ① 期間清單沒改到' end as 格
  union all
  select 2, case when pg_get_functiondef('public.admin_fin_save_entry_tx'::regproc) ~ 'from_repair'
                  and pg_get_functiondef('public.admin_fin_delete_entry_tx'::regproc) ~ 'from_repair'
            then '✅ ② 存檔與刪除都有維修費的擋牆' else '🔴 ② 擋牆沒加上' end
  union all
  select 3, (select case when count(*) = 3 and bool_and(has_function_privilege('authenticated', p.oid, 'EXECUTE'))
                          and not bool_or(exists (select 1 from aclexplode(coalesce(p.proacl, '{}')) x where x.grantee = 'anon'::regrole::oid))
                     then '✅ ③ 三支各一個版本，後台照樣叫得動、anon 沒有'
                     else '🔴 ③ 版本數 ' || count(*) || ' 或授權不對' end
               from pg_proc p where p.pronamespace = 'public'::regnamespace
                and p.proname in ('admin_fin_range_tx', 'admin_fin_save_entry_tx', 'admin_fin_delete_entry_tx'))
  union all
  select 4, '⚪ ④ public 函式 ' || (select count(*) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.prokind = 'f')
            || ' 支（期望 520，這份沒有新增）'
) x;
