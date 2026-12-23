-- 應付與付款排程：右邊卡片的每張進貨單直接列出買了什麼（2026-12-23 使用者：「有辦法快速看到品項嗎」）
--   新增 _inv_receipt_items(進貨單)：一張進貨單的品項與數量，例「BF複方精油芳香（櫻花）1 個、網狀尿石去除劑 2 個」（只給後端用，前端叫不到）
--   admin_inv_payables_tx 的每張進貨單多回一格 items（簽名不變）。只多讀，不改任何資料。
create or replace function public._inv_receipt_items(p_receipt uuid)
returns text language sql stable security definer set search_path to 'public' as $function$
  select string_agg(coalesce(i.name, l.note) || coalesce(' ' || public._inv_po_qty(l.qty) || ' ' || i.unit, ''), '、' order by l.line_no)
    from inv_receipt_lines l
    left join inv_items i on i.id = l.item_id
   where l.receipt_id = p_receipt;
$function$;
revoke execute on function public._inv_receipt_items(uuid) from public, anon, authenticated;

do $$
declare
  v_def text := pg_get_functiondef('public.admin_inv_payables_tx(uuid)'::regprocedure);
  v_a text := '''total'', r.total';
  v_n int := (length(v_def) - length(replace(v_def, v_a, ''))) / length(v_a);
begin
  if v_def like '%_inv_receipt_items%' then raise exception '已經改過了'; end if;
  if v_n <> 2 then raise exception '要改的地方對到 % 處（應該是 2）', v_n; end if;
  execute replace(v_def, v_a, v_a || ', ''items'', public._inv_receipt_items(r.id)');
end $$;

-- 驗證（單一 SELECT）
select '① 應付那支改好了、一個版本、登入的人叫得動' as 檢查,
       case when count(*) = 1 and bool_and(pg_get_functiondef(p.oid) like '%_inv_receipt_items(r.id)%' and has_function_privilege('authenticated', p.oid, 'execute')) then '✅' else '🔴' end as 結果
  from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = 'admin_inv_payables_tx'
union all
select '② 組品項的那支前端叫不到', case when not has_function_privilege('authenticated', 'public._inv_receipt_items(uuid)', 'execute') and not has_function_privilege('anon', 'public._inv_receipt_items(uuid)', 'execute') then '✅' else '🔴' end
union all
select '③ ' || r.doc_no, coalesce(public._inv_receipt_items(r.id), '🔴 沒有內容')
  from inv_receipts r where r.doc_no in ('PR-S01-261216-0001', 'PR-S01-261223-0001', 'PR-S01-261223-0002')
union all
select '④ 每張進貨單都組得出品項', case when count(*) = 0 then '✅' else '🔴 ' || count(*) || ' 張空白' end from inv_receipts r where public._inv_receipt_items(r.id) is null;
