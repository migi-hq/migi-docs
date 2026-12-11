-- ============================================================
-- 2026-12-10 開始用進貨單之後，每月費用不能再手動記那四個「進貨」細項（使用者選「擋」）
--
-- 為什麼：同一張發票可能在進貨單入庫一次（自動記費用）、又在每月費用手動記一次 ⇒ 每月損益多扣一次、不報錯。
-- 分界：這間店第一張「已入庫」進貨單的收貨日（_fin_receipt_from）。那天起的日期，
--       每月費用不能手動新增 cogs_food／cogs_drink／cogs_snack／cogs_merch，要到「採購與進貨」開進貨單（費用行也能記青江菜、雞蛋）。
--       那天之前的舊帳（補帳、Excel 匯入）照舊能新增與修改；已經在的那幾筆照樣顯示、照樣算進損益。
--       改一筆既有的手動進貨：只改備註可以；改成那天之後的日期或改金額、細項、門市都擋。
-- ⚠ 營業耗材那類（紙杯）擋不到：那些細項本來就有很多正常的手動登記。
-- ⚠ 還沒有任何進貨單的店不受影響（_fin_receipt_from 是 null）。進貨單作廢不會把分界往後退（只看已入庫的）——
--   作廢光了才會回到 null；那是刻意的：店還沒真的開始用，就不用擋。
-- 兩支簽名都不變（create or replace，授權不會掉）。
-- ============================================================

-- 這間店從哪天開始用進貨單（第一張已入庫的收貨日），沒有就是 null
create or replace function public._fin_receipt_from(p_store uuid)
returns date language sql stable security definer set search_path to 'public' as $$
  select min(received_on) from public.inv_receipts where store_id = p_store and status = 'posted';
$$;
revoke execute on function public._fin_receipt_from(uuid) from public, anon, authenticated;

create or replace function public.admin_fin_save_entry_tx(p_id uuid, p_store uuid, p_date date, p_code text, p_amount bigint, p_note text, p_fixed boolean DEFAULT false, p_from uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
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
  v_rno   text;
  v_rfrom date;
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

  if p_id is not null then
    select * into v_old from fin_entries where id = p_id and org_id = v_org and deleted_at is null;
  end if;

  -- 2026-12-10 開始用進貨單之後，那四個「進貨」細項只能從進貨單記（避免同一張發票記兩次）。
  --   進貨單自動記的那幾筆不在這裡擋（下面另有自己的鎖）；既有的手動進貨只改備註可以
  if p_code in ('cogs_food', 'cogs_drink', 'cogs_snack', 'cogs_merch') and v_old.receipt_id is null then
    v_rfrom := public._fin_receipt_from(p_store);
    if v_rfrom is not null and p_date >= v_rfrom
       and (p_id is null or v_old.category_code <> p_code or v_old.entry_date <> p_date
            or v_old.store_id <> p_store or v_old.amount <> p_amount) then
      return jsonb_build_object('ok', false, 'reason', 'use_receipt',
        'message', '這間店 ' || to_char(v_rfrom, 'YYYY/MM/DD') || ' 起用進貨單記進貨，請到「採購與進貨」開進貨單（青江菜、雞蛋這類也能在進貨單記成費用行）');
    end if;
  end if;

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
  select a.code || ' ' || a.name into v_asset
    from fin_asset_events v join fin_assets a on a.id = v.asset_id and a.deleted_at is null
   where v.entry_id = p_id and v.kind = 'repair' and v.deleted_at is null
   limit 1;
  if v_asset is not null and (v_old.amount <> p_amount or v_old.category_code <> p_code or v_old.store_id <> p_store) then
    return jsonb_build_object('ok', false, 'reason', 'from_repair',
      'message', '這筆修繕費是從財產「' || v_asset || '」的維修紀錄登記的，金額與細項請到資產清冊改');
  end if;

  -- 2026-12-09 進貨單入庫時自動記的：金額、細項、門市、日期只能回進貨單改（作廢重開）；備註可以改
  if v_old.receipt_id is not null then
    select doc_no into v_rno from inv_receipts where id = v_old.receipt_id;
    if v_old.amount <> p_amount or v_old.category_code <> p_code or v_old.store_id <> p_store or v_old.entry_date <> p_date then
      return jsonb_build_object('ok', false, 'reason', 'from_receipt',
        'message', '這筆是進貨單 ' || coalesce(v_rno, '') || ' 入庫時記的，金額、細項與日期請到「採購與進貨」作廢重開');
    end if;
  end if;

  -- 修改：來源（從哪一筆來、是不是自動帶入的）不跟著改
  update fin_entries
     set store_id = p_store, entry_date = p_date, kind = v_kind, category_code = p_code,
         amount = p_amount, note = v_note,
         is_fixed = case when v_asset is not null or v_old.receipt_id is not null then false else v_fixed end,
         updated_by_staff_id = v_staff, updated_at = now()
   where id = p_id and org_id = v_org and deleted_at is null and kind in ('expense', 'capex')
  returning id into v_id;
  if v_id is null then
    return jsonb_build_object('ok', false, 'reason', 'not_found', 'message', '找不到這一筆，可能已經被刪除');
  end if;
  return jsonb_build_object('ok', true, 'id', v_id, 'created', false);
end $function$;

-- 每月費用清單多回 receipt_from（這間店從哪天開始用進貨單，沒有就是 null）：畫面選到進貨細項時先講，不用等送出才被擋
create or replace function public.admin_fin_range_tx(p_store uuid, p_from date, p_to date)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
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
    'receipt_from', public._fin_receipt_from(p_store),
    'expenses', (
      select coalesce(jsonb_agg(jsonb_build_object('id', e.id, 'date', e.entry_date, 'code', e.category_code,
                                                   'amount', e.amount, 'note', e.note, 'fixed', e.is_fixed, 'source', e.source,
                                                   'repair', case when r.asset_id is not null then
                                                     jsonb_build_object('asset_id', r.asset_id, 'asset_code', r.code, 'asset_name', r.name) end,
                                                   -- 2026-12-09 進貨單入庫時記的
                                                   'receipt', case when e.receipt_id is not null then
                                                     jsonb_build_object('id', rc.id, 'doc_no', rc.doc_no, 'supplier', sp.name) end)
                                order by e.entry_date, e.created_at), '[]'::jsonb)
        from fin_entries e
        left join lateral (
          select v.asset_id, a.code, a.name
            from fin_asset_events v join fin_assets a on a.id = v.asset_id and a.deleted_at is null
           where v.entry_id = e.id and v.kind = 'repair' and v.deleted_at is null
           limit 1) r on true
        left join inv_receipts rc on rc.id = e.receipt_id
        left join inv_suppliers sp on sp.id = rc.supplier_id
       where e.store_id = p_store and e.org_id = v_org and e.kind = 'expense' and e.deleted_at is null
         and e.entry_date between p_from and p_to)
  );
end $function$;

-- ── 驗證（單一 SELECT；不 raise，硬規則 1.8）────────────────
select
  (select case when count(*) = 1 and not bool_or(has_function_privilege('authenticated', oid, 'execute')) then '✅' else '🔴' end
     from pg_proc where pronamespace = 'public'::regnamespace and proname = '_fin_receipt_from') as "① 分界函式在、前端叫不到",
  (select case when count(*) = 1 and pg_get_functiondef(min(oid)) ~ 'use_receipt'
                and bool_and(has_function_privilege('authenticated', oid, 'execute')) then '✅' else '🔴' end
     from pg_proc where pronamespace = 'public'::regnamespace and proname = 'admin_fin_save_entry_tx') as "② 登記那支有擋牆、只有一個版本、後台叫得到",
  (select case when count(*) = 1 and pg_get_functiondef(min(oid)) ~ 'receipt_from'
                and bool_and(has_function_privilege('authenticated', oid, 'execute')) then '✅' else '🔴' end
     from pg_proc where pronamespace = 'public'::regnamespace and proname = 'admin_fin_range_tx') as "③ 清單那支回傳分界、後台叫得到",
  -- 期望 0：現在還沒有任何一張進貨單（12-10 查過），所以沒有任何一間店被擋
  (select case when count(*) = 0 then '✅ 0 間（還沒有人用進貨單，現在誰都不擋）'
               else '⚪ ' || count(*) || ' 間店已開始用進貨單' end
     from stores s where public._fin_receipt_from(s.id) is not null) as "④ 已經開始擋的店";
