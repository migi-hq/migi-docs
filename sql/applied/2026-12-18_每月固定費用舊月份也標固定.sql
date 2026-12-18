-- 2026-12-18 每月費用登記：每月固定的舊月份也標「固定」
--
-- 使用者截圖「11月之前的呢」：篩「每月固定」只看得到 11、12 月 8 筆。
-- 網路月租費、公務手機月租費、店租、加盟月費以前都有，只是匯入時一筆一筆、沒勾每月固定。
-- 使用者選 A：資料不動（不去勾 is_fixed —— 勾了以後刪舊月份某一筆，_fin_carry 會以為漏了自動補回），
-- 改讀取的時候判斷：同一間店、同一個細項、同一個名稱（去掉開頭的年月與結尾的括號）
-- 而且當天或之後有一筆勾了每月固定 ⇒ 這一筆也算「每月固定」，回傳 series = true。
--
-- 名稱比對多去掉結尾括號，是因為店租 2024/05–10 與加盟月費 2025/02 的名稱是
-- 「2024年5月店租（2024/03/29 付款）」這種形狀。_fin_note_key 不動（_fin_carry 在用）。
--
-- 簽名不變 ⇒ CREATE OR REPLACE，GRANT 不會掉。

create or replace function public._fin_series_key(p_note text)
 returns text
 language sql
 immutable
 set search_path to 'public'
as $$
  select regexp_replace(public._fin_note_key(p_note), '\s*（[^（）]*）\s*$', '')
$$;

revoke execute on function public._fin_series_key(text) from public;
revoke execute on function public._fin_series_key(text) from anon, authenticated;

CREATE OR REPLACE FUNCTION public.admin_fin_range_tx(p_store uuid, p_from date, p_to date)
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
                                                   -- 2026-12-18 舊月份沒勾、但同一項之後有勾每月固定 ⇒ 也算每月固定（只顯示，不改資料）
                                                   'series', e.is_fixed or exists (
                                                     select 1 from fin_entries s
                                                      where s.store_id = e.store_id and s.org_id = e.org_id and s.kind = 'expense'
                                                        and s.deleted_at is null and s.is_fixed
                                                        and s.category_code = e.category_code
                                                        and s.entry_date >= e.entry_date
                                                        and public._fin_series_key(s.note) = public._fin_series_key(e.note)),
                                                   -- 2026-12-16 退貨、調撥自動記的：哪一張單
                                                   'doc', case when e.source = 'sub' then (select jsonb_build_object('kind', 'sub', 'doc_no', b.name, 'id', b.id) from sub_charges c join subscriptions b on b.id = c.sub_id where c.entry_id = e.id limit 1)
                                                               when e.return_id is not null then (select jsonb_build_object('kind', 'return', 'doc_no', y.doc_no, 'id', y.receipt_id) from inv_returns y where y.id = e.return_id)
                                                               when e.transfer_id is not null then (select jsonb_build_object('kind', 'transfer', 'doc_no', y.doc_no, 'id', y.id) from inv_transfers y where y.id = e.transfer_id) end,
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

-- ───── 驗證（單一 SELECT） ─────
-- ③ 期望 110 ＝ 加盟月費 24 ＋ 店租 30 ＋ 公務手機月租費 28 ＋ 網路月租費 28（12-18 唯讀查詢算的）
-- ④ 負對照：這 4 項之外不可以被標成每月固定
with e as (
  select x.*, public._fin_series_key(x.note) k from fin_entries x
   where x.kind = 'expense' and x.deleted_at is null),
m as (
  select x.* from e x
   where not x.is_fixed and exists (
     select 1 from e s where s.is_fixed and s.store_id = x.store_id and s.org_id = x.org_id
        and s.category_code = x.category_code and s.entry_date >= x.entry_date and s.k = x.k))
select
  (select count(*) from pg_proc where proname = 'admin_fin_range_tx' and pronamespace = 'public'::regnamespace) = 1           as "① 只有一個版本",
  pg_get_functiondef('public.admin_fin_range_tx'::regproc) like '%_fin_series_key%'                                             as "② 已改成新版",
  (select count(*) from m) = 110                                                                                                as "③ 舊月份標成固定 110 筆",
  not exists (select 1 from m where k not in ('加盟月費', '店租', '公務手機月租費', '網路月租費'))                                  as "④ 沒有誤抓別的",
  has_function_privilege('authenticated', 'public.admin_fin_range_tx(uuid,date,date)', 'execute')                             as "⑤ 後台還叫得動",
  not has_function_privilege('anon', 'public._fin_series_key(text)', 'execute')                                                 as "⑥ 比對函式前端叫不到";
