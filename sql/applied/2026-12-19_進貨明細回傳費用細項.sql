-- 2026-12-19 進貨統計：進貨明細多回「費用細項」
--
-- 進貨統計最上面可以選「分月｜分供應商｜分細項｜分品項」（使用者 12-18：「我看 GA 分析可以比對很多維度、交叉比對，
-- 但我們進貨統計很陽春」→ 12-19 從三種排法選 B）。前端用 admin_inv_buys_tx 回的每一行進貨自己加總，
-- 但它原本沒帶費用細項 ⇒ 「分細項」與依品項的細項分組沒有資料。
--
-- 只多回兩個鍵：category_code（細項代碼）、category（細項名稱，跟每月費用登記同一張 fin_categories）。
-- 其他一行都沒動；簽名不變 ⇒ CREATE OR REPLACE，GRANT 不會掉。
-- 現有的呼叫點（進貨紀錄、叫貨統計、買過的東西）不讀這兩個鍵，不受影響。

CREATE OR REPLACE FUNCTION public.admin_inv_buys_tx(p_store uuid, p_from date DEFAULT NULL::date, p_to date DEFAULT NULL::date, p_item uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_org uuid := public.current_org_id();
begin
  if not public._inv_can(p_store) then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部與這間店的店長可以查看進貨');
  end if;
  return jsonb_build_object('ok', true, 'rows', (
    select coalesce(jsonb_agg(to_jsonb(x) - 'ord' order by x.date desc, x.ord desc), '[]'::jsonb)
      from (select r.received_on as date, r.doc_no, r.id as receipt_id, r.supplier_id, p.name as supplier, l.item_id,
                   coalesce(i.name, l.note) as name, i.unit, l.qty - coalesce(rt.qty, 0) as qty, l.free_qty, l.amount - coalesce(rt.amount, 0) as amount,
                   -- 2026-12-19 這一行記在哪個費用細項（進貨統計的「分細項」與細項分組用）
                   l.category_code, c.label as category,
                   r.created_at as ord
              from inv_receipt_lines l
              join inv_receipts r on r.id = l.receipt_id
              left join inv_items i on i.id = l.item_id
              left join inv_suppliers p on p.id = r.supplier_id
              left join fin_categories c on c.code = l.category_code
              left join lateral (select sum(x.qty) as qty, sum(x.amount) as amount from inv_return_lines x join inv_returns y on y.id = x.return_id and y.status = 'posted'
                                  where x.receipt_line_id = l.id) rt on true
             where r.org_id = v_org and r.store_id = p_store and r.status = 'posted'
               and (p_item is null or l.item_id = p_item)
               and (rt.qty is null or l.qty > rt.qty)
               and (p_from is null or r.received_on >= p_from) and (p_to is null or r.received_on <= p_to)
             order by r.received_on desc, r.created_at desc limit 2000) x));
end $function$;

-- ───── 驗證（單一 SELECT） ─────
-- ③ 已入庫的進貨明細，細項代碼都對得到名稱（對不到的在畫面上會掉進「未分類」）
-- ④⑤ 授權沒有變：後台叫得動、沒登入的叫不動
select
  (select count(*) from pg_proc where proname = 'admin_inv_buys_tx' and pronamespace = 'public'::regnamespace) = 1          as "① 只有一個版本",
  pg_get_functiondef('public.admin_inv_buys_tx'::regproc) like '%c.label as category%'                                         as "② 已改成新版",
  (select count(*) from inv_receipt_lines l join inv_receipts r on r.id = l.receipt_id and r.status = 'posted'
     left join fin_categories c on c.code = l.category_code where c.code is null) = 0                                          as "③ 每一行都對得到細項",
  has_function_privilege('authenticated', 'public.admin_inv_buys_tx(uuid,date,date,uuid)', 'execute')                        as "④ 後台還叫得動",
  not has_function_privilege('anon', 'public.admin_inv_buys_tx(uuid,date,date,uuid)', 'execute')                             as "⑤ 沒登入的叫不動";
