-- 「供應商」名單改成「付款對象」：一份名單、多一個類型；訂閱也能選付款對象（2026-12-23 使用者照建議）
--
-- ① inv_suppliers.payee_kind：進貨／房東／水電／電信／軟體服務／加盟總部／其他。現在的 19 家全部是「進貨」。
--    🔴 欄位不叫 kind：好幾支函式把 inv_suppliers 跟別的有 kind 的表接在一起，撞名會整支報錯
--    跟這家進過貨、有品項或採購單的，類型只能是「進貨」（不然開單時會找不到它）
-- ② subscriptions.supplier_id：訂閱的付款對象。扣款自動記的那筆費用不另外存，直接讀訂閱上的（改一次，以前的也跟著對）
-- ③ 改 7 支函式：名單與存檔、費用明細、匯出、訂閱（都是在現在線上那一版上換掉幾行，權限與簽名不變）
-- ④ 新增 6 個付款對象，並補到以前的費用：
--      台灣電力公司（電費 29 筆）、台灣自來水公司（水費 2 筆）、Anthropic（Claude API 2 筆、Claude Max）、
--      OpenAI（ChatGPT Go）、Google（YouTube Music Premium、Workspace）、Gandi（網域）
--    店租、網路與手機、加盟月費還不知道付給誰，之後補
--
-- 🔴 有一項對不上 ⇒ 整份中止，什麼都不會改。重跑也會中止。

alter table public.inv_suppliers add column payee_kind text not null default 'goods'
  constraint inv_suppliers_payee_kind_check check (payee_kind in ('goods', 'landlord', 'utility', 'telecom', 'software', 'franchise', 'other'));
comment on column public.inv_suppliers.payee_kind is '付款對象的類型：goods 進貨（只有這一種會出現在採購單、進貨單）／landlord 房東／utility 水電／telecom 電信／software 軟體服務／franchise 加盟總部／other 其他';
alter table public.subscriptions add column supplier_id uuid references public.inv_suppliers(id);
comment on column public.subscriptions.supplier_id is '付款對象（inv_suppliers）；扣款記的費用顯示這裡選的，不另外存';

do $patch$
declare
  r record; v_def text; v_oid oid; v_n int;
begin
  for r in
    select * from (values
      -- 名單：多回類型
      (1, 'admin_inv_overview_tx', $q$'note', p.note, 'active', p.is_active,$q$, $q$'note', p.note, 'active', p.is_active, 'kind', p.payee_kind,$q$),
      -- 存檔：收類型
      (2, 'admin_inv_supplier_save_tx', $q$只有總部可以設定供應商$q$, $q$只有總部可以設定付款對象$q$),
      (3, 'admin_inv_supplier_save_tx', $q$」的供應商'$q$, $q$」的付款對象'$q$),
      (4, 'admin_inv_supplier_save_tx', $q$找不到這個供應商$q$, $q$找不到這個付款對象$q$),
      (5, 'admin_inv_supplier_save_tx', $q$  if v_tax is not null and not public._tw_tax_id_ok(v_tax) then$q$,
$q$  -- 2026-12-23 類型
  if d ? 'kind' and coalesce(d->>'kind', '') not in ('goods', 'landlord', 'utility', 'telecom', 'software', 'franchise', 'other') then
    return jsonb_build_object('ok', false, 'reason', 'bad_kind', 'message', '請選類型');
  end if;
  if p_id is not null and coalesce(d->>'kind', 'goods') <> 'goods'
     and (exists (select 1 from inv_receipts x where x.supplier_id = p_id) or exists (select 1 from inv_items x where x.supplier_id = p_id)
          or exists (select 1 from inv_pos x where x.supplier_id = p_id)) then
    return jsonb_build_object('ok', false, 'reason', 'has_goods', 'message', '跟這一家進過貨，類型要留在「進貨」');
  end if;
  if v_tax is not null and not public._tw_tax_id_ok(v_tax) then$q$),
      (6, 'admin_inv_supplier_save_tx', $q$         is_active    = coalesce($q$, $q$         payee_kind   = case when d ? 'kind' then d->>'kind' else payee_kind end,
         is_active    = coalesce($q$),
      -- 費用明細：訂閱扣款的那幾筆顯示訂閱上的付款對象
      (7, 'admin_fin_range_tx', $q$jsonb_build_object('kind', 'sub', 'doc_no', b.name, 'id', b.id)$q$,
          $q$jsonb_build_object('kind', 'sub', 'doc_no', b.name, 'id', b.id, 'supplier', (select s.name from inv_suppliers s where s.id = b.supplier_id))$q$),
      (8, 'admin_fin_save_entry_tx', $q$'供應商名單上沒有「' || btrim(p_supplier) || '」，請先到「供應商」新增'$q$,
          $q$'付款對象名單上沒有「' || btrim(p_supplier) || '」，請先到「付款對象」新增'$q$),
      -- 匯出給會計師
      (9, '_fin_export_core', $q$where y.id = e.return_id), e.supplier_id)$q$,
          $q$where y.id = e.return_id), e.supplier_id, (select sb.supplier_id from sub_charges sc join subscriptions sb on sb.id = sc.sub_id where sc.entry_id = e.id limit 1))$q$),
      -- 訂閱：讀與存
      (10, 'admin_subs_tx', $q$'store_id', b.store_id,$q$, $q$'store_id', b.store_id, 'supplier_id', b.supplier_id,$q$),
      (11, 'admin_subs_tx', $q$    'categories', (select$q$,
           $q$    'payees', (select coalesce(jsonb_agg(jsonb_build_object('id', p.id, 'name', p.name, 'kind', p.payee_kind, 'active', p.is_active)
                                             order by p.payee_kind <> 'software', p.payee_kind = 'goods', p.name), '[]'::jsonb) from inv_suppliers p where p.org_id = v_org),
    'categories', (select$q$),
      (12, 'admin_sub_save_tx', $q$  v_code text := p_data->>'category_code';$q$, $q$  v_code text := p_data->>'category_code';
  v_sup uuid := nullif(p_data->>'supplier_id', '')::uuid;   -- 付款對象（2026-12-23）$q$),
      (13, 'admin_sub_save_tx', $q$  if v_card is not null and not exists$q$, $q$  if v_sup is not null and not exists (select 1 from inv_suppliers where id = v_sup and org_id = v_org) then
    return jsonb_build_object('ok', false, 'reason', 'bad_payee', 'message', '找不到這個付款對象'); end if;
  if v_card is not null and not exists$q$),
      (14, 'admin_sub_save_tx', $q$  return jsonb_build_object('ok', true, 'id', v_id);$q$, $q$  if p_data ? 'supplier_id' then update subscriptions set supplier_id = v_sup where id = v_id; end if;
  return jsonb_build_object('ok', true, 'id', v_id);$q$)
    ) t(ord, fn, old, new) order by ord
  loop
    select p.oid into strict v_oid from pg_proc p where p.pronamespace = 'public'::regnamespace and p.prokind = 'f' and p.proname = r.fn;
    v_def := pg_get_functiondef(v_oid);
    v_n := (length(v_def) - length(replace(v_def, r.old, ''))) / length(r.old);
    if v_n <> 1 then raise exception '第 % 處（%）對到 % 個，整份不做', r.ord, r.fn, v_n; end if;
    execute replace(v_def, r.old, r.new);
  end loop;
end $patch$;

do $$
declare
  v_store uuid := '22222222-2222-2222-2222-222222222222';   -- MAYU 高雄自由店
  v_org   uuid := (select org_id from stores where id = v_store);
  v_owner uuid := (select id from staff where role = 'owner' and auth_uid is not null and deleted_at is null limit 1);
  r record; v_id uuid; v_n int; v_was bigint;
begin
  select sum(amount) into v_was from fin_entries where org_id = v_org and kind = 'expense' and deleted_at is null;

  for r in select * from (values ('台灣電力公司', 'utility'), ('台灣自來水公司', 'utility'), ('Anthropic', 'software'),
                                 ('OpenAI', 'software'), ('Google', 'software'), ('Gandi', 'software')) t(nm, k)
  loop
    if exists (select 1 from inv_suppliers where org_id = v_org and lower(btrim(name)) = lower(r.nm)) then raise exception '名單上已經有「%」', r.nm; end if;
    insert into inv_suppliers (org_id, name, payee_kind, pay_methods, created_by_staff_id, updated_by_staff_id)
    values (v_org, r.nm, r.k, case when r.k = 'software' then array['card'] end, v_owner, v_owner);
  end loop;

  -- 以前的費用
  for r in select * from (values ('台灣電力公司', 'ops_power', '電費', 29), ('台灣自來水公司', 'ops_water_gas', '水費', 2), ('Anthropic', 'ops_software', 'Claude API', 2)) t(nm, code, kw, n)
  loop
    select id into strict v_id from inv_suppliers where org_id = v_org and name = r.nm;
    update fin_entries set supplier_id = v_id, updated_at = now(), updated_by_staff_id = v_owner
     where org_id = v_org and kind = 'expense' and deleted_at is null and category_code = r.code and note like '%' || r.kw || '%'
       and source in ('import', 'manual', 'carried') and supplier_id is null and receipt_id is null;
    get diagnostics v_n = row_count;
    if v_n <> r.n then raise exception '「%」補到 % 筆（應該是 %），整份不做', r.nm, v_n, r.n; end if;
  end loop;

  -- 訂閱
  for r in select * from (values ('Claude Max', 'Anthropic'), ('ChatGPT Go', 'OpenAI'), ('YouTube Music Premium', 'Google'),
                                 ('Google Workspace Business Standard', 'Google'), ('Gandi 網域', 'Gandi')) t(sub, nm)
  loop
    update subscriptions set supplier_id = (select id from inv_suppliers where org_id = v_org and name = r.nm) where org_id = v_org and name = r.sub;
    get diagnostics v_n = row_count;
    if v_n <> 1 then raise exception '訂閱「%」對到 % 項（應該是 1）', r.sub, v_n; end if;
  end loop;

  if v_was is distinct from (select sum(amount) from fin_entries where org_id = v_org and kind = 'expense' and deleted_at is null) then
    raise exception '費用合計變了，整份不做';
  end if;
end $$;

-- 驗證（單一 SELECT）
with s as (select * from inv_suppliers),
     f as (select proname, pg_get_functiondef(oid) as d, oid from pg_proc where pronamespace = 'public'::regnamespace and prokind = 'f'
             and proname in ('admin_inv_overview_tx', 'admin_inv_supplier_save_tx', 'admin_fin_range_tx', 'admin_fin_save_entry_tx', '_fin_export_core', 'admin_subs_tx', 'admin_sub_save_tx'))
select '① 名單' as 檢查, case when count(*) = 25 and count(*) filter (where payee_kind = 'goods') = 19 then '✅ ' else '🔴 ' end
       || count(*) || ' 家：' || (select string_agg(k || ' ' || n, '、' order by n desc) from (select payee_kind k, count(*) n from s group by 1) x) as 結果 from s
union all
select '② 7 支函式都換好、各一個版本', case when count(*) = 7 and count(distinct proname) = 7
         and bool_and(case proname when 'admin_inv_overview_tx' then d ~ 'p\.payee_kind' when 'admin_inv_supplier_save_tx' then d ~ 'has_goods' and d ~ 'else payee_kind end'
                        when 'admin_fin_range_tx' then d ~ 'b\.supplier_id' when 'admin_fin_save_entry_tx' then d ~ '付款對象名單上沒有'
                        when '_fin_export_core' then d ~ 'sb\.supplier_id' when 'admin_subs_tx' then d ~ '''payees''' else d ~ 'bad_payee' end) then '✅' else '🔴 有沒換到的' end from f
union all
select '③ 權限沒有變', case when bool_and(has_function_privilege('authenticated', oid, 'execute')) filter (where proname <> '_fin_export_core')
         and not bool_or(has_function_privilege('anon', oid, 'execute')) and not bool_or(has_function_privilege('authenticated', oid, 'execute')) filter (where proname = '_fin_export_core')
         then '✅ 後台叫得動、沒登入的叫不動' else '🔴 權限不對' end from f
union all
select '④ 以前的費用', case when count(*) = 33 then '✅ ' else '🔴 ' end || count(*) || ' 筆：' || coalesce((select string_agg(nm || ' ' || n, '、' order by n desc)
         from (select p.name nm, count(*) n from fin_entries x join s p on p.id = x.supplier_id where x.deleted_at is null and p.payee_kind <> 'goods' group by 1) y), '')
  from fin_entries e join s on s.id = e.supplier_id where e.deleted_at is null and s.payee_kind <> 'goods'
union all
select '⑤ 訂閱', case when count(*) = count(supplier_id) then '✅ ' else '🔴 ' end || string_agg(b.name || '→' || coalesce(s.name, '沒有'), '、' order by b.name)
  from subscriptions b left join s on s.id = b.supplier_id;
