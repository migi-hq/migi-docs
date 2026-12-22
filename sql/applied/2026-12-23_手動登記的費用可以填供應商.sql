-- 手動登記的費用可以填供應商（2026-12-23 使用者看過預覽：「推」）
--
-- 費用明細的登記卡多一格「供應商（選填）」。進貨單、退貨單來的照舊讀單子上的那一家，這一格只給手動登記的用。
--   ① fin_entries.supplier_id：這一筆是跟誰買、請誰做的
--   ② admin_fin_save_entry_tx 多收 p_supplier（名稱）：沒有的順便加進供應商；null ＝ 不動、空字串 ＝ 拿掉
--      🔴 簽名變了 ⇒ 先 DROP 再建、補 GRANT；新參數有預設值，舊版前端照樣能用
--   ③ admin_fin_range_tx 每一筆回 supplier；admin_fin_month_tx 回供應商名單（這家店手動登記過的排前面）
--   ④ _fin_recall 帶出名稱時連供應商一起；_fin_carry 每月固定帶到下個月時供應商跟著
--   ⑤ _fin_export_core 匯出給會計師的支出明細：退貨與手動登記的也有供應商
-- 整份在同一個交易裡，有一處跟預期的不一樣就整份不做。

alter table public.fin_entries add column if not exists supplier_id uuid references public.inv_suppliers(id);
comment on column public.fin_entries.supplier_id is '手動登記的費用是跟誰買、請誰做的（登記卡選填）。進貨單、退貨單來的不填這裡，看 receipt_id／return_id 那張單的供應商';

-- 照名稱找供應商，沒有就加一家（只有名稱，其他資料之後到「供應商」補）。內部用，前端叫不到
create or replace function public._fin_supplier_id(p_org uuid, p_staff uuid, p_name text)
returns uuid language plpgsql security definer set search_path to 'public' as $function$
declare
  v_name text := left(btrim(coalesce(p_name, '')), 60);
  v_id   uuid;
begin
  if v_name = '' then return null; end if;
  select id into v_id from inv_suppliers where org_id = p_org and lower(btrim(name)) = lower(v_name);
  if v_id is null then
    insert into inv_suppliers (org_id, name, created_by_staff_id, updated_by_staff_id) values (p_org, v_name, p_staff, p_staff) returning id into v_id;
  end if;
  return v_id;
end $function$;
revoke execute on function public._fin_supplier_id(uuid, uuid, text) from public, anon, authenticated;

do $$
declare
  f text;
  r record;
begin
  -- 每一支要換的地方：在現在線上的版本裡要剛好出現一次
  create temp table _ch (seq int, fn text, a text, b text) on commit drop;
  insert into _ch values
  (1, 'admin_fin_save_entry_tx', 'p_from uuid DEFAULT NULL::uuid)', 'p_from uuid DEFAULT NULL::uuid, p_supplier text DEFAULT NULL::text)'),
  (2, 'admin_fin_save_entry_tx', 'is_fixed, from_entry_id, source, created_by_staff_id, updated_by_staff_id)', 'is_fixed, from_entry_id, source, created_by_staff_id, updated_by_staff_id, supplier_id)'),
  (3, 'admin_fin_save_entry_tx', 'v_fixed, p_from, ''manual'', v_staff, v_staff)', 'v_fixed, p_from, ''manual'', v_staff, v_staff, public._fin_supplier_id(v_org, v_staff, p_supplier))'),
  (4, 'admin_fin_save_entry_tx', 'amount = p_amount, note = v_note,', 'amount = p_amount, note = v_note,
         -- 2026-12-23 供應商：沒送就不動；進貨單來的看單子，不記在這裡
         supplier_id = case when v_old.receipt_id is not null then null when p_supplier is null then supplier_id
                            else public._fin_supplier_id(v_org, v_staff, p_supplier) end,'),
  (5, 'admin_fin_range_tx', '''note'', e.note, ''fixed'', e.is_fixed, ''source'', e.source,', '''note'', e.note, ''fixed'', e.is_fixed, ''source'', e.source,
                                                   ''supplier'', (select s.name from inv_suppliers s where s.id = e.supplier_id),'),
  (6, 'admin_fin_month_tx', '''recall'', public._fin_recall(p_store, v_from),', '''recall'', public._fin_recall(p_store, v_from),
    -- 2026-12-23 登記卡的供應商名單：這家店手動登記過的排前面
    ''suppliers'', (
      select coalesce(jsonb_agg(jsonb_build_object(''name'', x.name) order by x.n desc, x.name), ''[]''::jsonb)
        from (select s.name, (select count(*) from fin_entries e where e.supplier_id = s.id and e.store_id = p_store and e.deleted_at is null) as n
                from inv_suppliers s where s.org_id = v_org and s.is_active) x),'),
  (7, '_fin_recall', '''amount'', x.amount)', '''amount'', x.amount, ''supplier'', x.supplier)'),
  (8, '_fin_recall', 'e.category_code, e.amount, e.entry_date', 'e.category_code, e.amount, e.entry_date,
             (select s.name from inv_suppliers s where s.id = coalesce(e.supplier_id, (select r.supplier_id from inv_receipts r where r.id = e.receipt_id))) as supplier'),
  (9, '_fin_carry', 'is_fixed, from_entry_id, source)', 'is_fixed, from_entry_id, source, supplier_id)'),
  (10, '_fin_carry', 'true, r.id, ''carried'')', 'true, r.id, ''carried'', r.supplier_id)'),
  (11, '_fin_export_core', '                  left join inv_suppliers sp on sp.id = r.supplier_id', '                  left join inv_suppliers sp on sp.id = coalesce(r.supplier_id, (select y.supplier_id from inv_returns y where y.id = e.return_id), e.supplier_id)');

  for r in select fn, array_agg(a order by seq) aa, array_agg(b order by seq) bb from _ch group by fn loop
    select pg_get_functiondef(p.oid) into strict f from pg_proc p
     where p.pronamespace = 'public'::regnamespace and p.prokind = 'f' and p.proname = r.fn;
    for i in 1 .. cardinality(r.aa) loop
      if (length(f) - length(replace(f, r.aa[i], ''))) / length(r.aa[i]) <> 1 then
        raise exception '% 跟預期的不一樣（%），先不要改，請告訴 Claude', r.fn, r.aa[i];
      end if;
      f := replace(f, r.aa[i], r.bb[i]);
    end loop;
    if r.fn = 'admin_fin_save_entry_tx' then
      drop function public.admin_fin_save_entry_tx(uuid, uuid, date, text, bigint, text, boolean, uuid);
    end if;
    execute f;
  end loop;
  revoke execute on function public.admin_fin_save_entry_tx(uuid, uuid, date, text, bigint, text, boolean, uuid, text) from public, anon;
  grant execute on function public.admin_fin_save_entry_tx(uuid, uuid, date, text, bigint, text, boolean, uuid, text) to authenticated, service_role;
end $$;

-- 用執行長的身分實際存幾次，試完全部還原（內層區塊丟例外 ⇒ 只還原試的那幾筆，上面的改動留著）
do $$
declare
  v_store uuid := '22222222-2222-2222-2222-222222222222';   -- MAYU 高雄自由店
  v_today date := (now() at time zone 'Asia/Taipei')::date;
  v_last  date := (date_trunc('month', v_today) - interval '1 month')::date;   -- 上個月 1 號
  v_nm    text := '測試用水電行' || to_char(clock_timestamp(), 'HH24MISSMS');
  j jsonb; v_id uuid; x jsonb; v_cnt int;
  t1 text := '🔴 沒跑到'; t2 text := '🔴 沒跑到'; t3 text := '🔴 沒跑到'; t4 text := '🔴 沒跑到'; t5 text := '🔴 沒跑到'; t6 text := '🔴 沒跑到';
begin
  begin
    perform set_config('request.jwt.claims', jsonb_build_object('sub', (select auth_uid from staff where role = 'owner' and auth_uid is not null and deleted_at is null limit 1), 'role', 'authenticated')::text, true);

    -- 新的一家：順便加進供應商，清單讀得到
    j := public.admin_fin_save_entry_tx(null, v_store, v_last, 'ops_repair', 800, '供應商測試', true, null, ' ' || v_nm || ' ');
    v_id := (j->>'id')::uuid;
    select e into x from jsonb_array_elements(public.admin_fin_range_tx(v_store, v_last, v_last)->'expenses') e where e->>'id' = v_id::text;
    t1 := case when (j->>'ok')::boolean and x->>'supplier' = v_nm then '✅' else '🔴 ' || coalesce(j->>'message', x::text, '讀不到') end;

    -- 舊版前端沒送供應商：原本的留著
    j := public.admin_fin_save_entry_tx(v_id, v_store, v_last, 'ops_repair', 900, '供應商測試', true);
    t2 := case when (j->>'ok')::boolean and (select s.name from fin_entries e join inv_suppliers s on s.id = e.supplier_id where e.id = v_id) = v_nm then '✅' else '🔴 ' || j::text end;

    -- 同一家大小寫、空白不同：不會多一家
    j := public.admin_fin_save_entry_tx(null, v_store, v_today, 'ops_repair', 100, '供應商測試二', false, null, v_nm);
    select count(*) into v_cnt from inv_suppliers where name = v_nm;
    t3 := case when v_cnt = 1 then '✅' else '🔴 變成 ' || v_cnt || ' 家' end;

    -- 打開這個月：每月固定帶過來，供應商跟著；名稱帶出、供應商名單也有
    j := public.admin_fin_month_tx(v_store, date_trunc('month', v_today)::date);
    t4 := case when (select s.name from fin_entries e join inv_suppliers s on s.id = e.supplier_id where e.from_entry_id = v_id and e.source = 'carried') = v_nm then '✅' else '🔴 沒跟著帶' end;
    t5 := case when exists (select 1 from jsonb_array_elements(j->'recall') e where e->>'note' = '供應商測試二' and e->>'supplier' = v_nm)
                and j->'suppliers'->0->>'name' = v_nm then '✅' else '🔴 ' || coalesce(j->'suppliers'->0->>'name', '沒有名單') end;

    -- 清空
    j := public.admin_fin_save_entry_tx(v_id, v_store, v_last, 'ops_repair', 900, '供應商測試', true, null, '');
    t6 := case when (select supplier_id from fin_entries where id = v_id) is null then '✅' else '🔴 還在' end;
    raise exception 'migi_rollback';
  exception when others then
    if sqlerrm <> 'migi_rollback' then t6 := '🔴 中途出錯：' || sqlerrm; end if;
  end;
  perform set_config('migi.t', concat_ws('|', t1, t2, t3, t4, t5, t6), true);
end $$;

-- 驗證（單一 SELECT）
select '① 新的一家會加進供應商，清單讀得到' as 檢查, split_part(current_setting('migi.t', true), '|', 1) as 結果
union all select '② 沒送供應商時，原本的留著', split_part(current_setting('migi.t', true), '|', 2)
union all select '③ 同一家不會變成兩家', split_part(current_setting('migi.t', true), '|', 3)
union all select '④ 每月固定帶到下個月，供應商跟著', split_part(current_setting('migi.t', true), '|', 4)
union all select '⑤ 名稱帶出供應商、用過的排前面', split_part(current_setting('migi.t', true), '|', 5)
union all select '⑥ 可以拿掉供應商', split_part(current_setting('migi.t', true), '|', 6)
union all
select '⑦ 測試的資料都還原了', case when not exists (select 1 from fin_entries where note like '供應商測試%') and not exists (select 1 from inv_suppliers where name like '測試用水電行%') then '✅' else '🔴 還有留著' end
union all
select '⑧ 存檔那一支：只有一個版本、登入的人叫得動、沒登入叫不動',
       case when count(*) = 1 and bool_and(has_function_privilege('authenticated', oid, 'execute')) and not bool_or(has_function_privilege('anon', oid, 'execute')) then '✅' else '🔴' end
  from pg_proc where pronamespace = 'public'::regnamespace and proname = 'admin_fin_save_entry_tx'
union all
select '⑨ 內部的四支前端叫不到', case when count(*) = 4 and not bool_or(has_function_privilege('authenticated', oid, 'execute') or has_function_privilege('anon', oid, 'execute')) then '✅' else '🔴' end
  from pg_proc where pronamespace = 'public'::regnamespace and proname in ('_fin_supplier_id', '_fin_recall', '_fin_carry', '_fin_export_core')
union all
select '⑩ 匯出讀得到', case when jsonb_array_length(public._fin_export_core((select org_id from stores where id = '22222222-2222-2222-2222-222222222222'), '22222222-2222-2222-2222-222222222222', date '2026-12-01', date '2026-12-31')->'entries') > 0 then '✅' else '🔴' end;
