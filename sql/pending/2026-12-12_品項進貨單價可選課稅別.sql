-- 2026-12-12 品項的進貨單價可以選含稅／未稅／免稅
--
-- 使用者：「進貨單價（含稅，每個）不能預設就是只有含稅，要可以選擇」
-- · inv_items.buy_tax        這個單價是用哪一種報的（incl 含稅／excl 未稅／exempt 免稅或沒有發票），預設 incl
-- · 🔴 inv_items.buy_price 仍然一律存「實際付的錢」（未稅的存進來時乘 1.05）⇒ 開進貨單、採購單估價、庫存成本都不用改；
--   畫面上選未稅的品項，顯示時再除回未稅價
-- · admin_inv_item_price_tx 多一個參數 p_tax（預設 incl）⇒ 先 DROP 再建、重新 grant；舊版前端照樣能用
-- · 入庫時品項的課稅別跟著那張進貨單走（單價本來就會更新成最近一次的，兩個要一起換）
-- · 順手：採購單清單多回 est_total（沒填金額的品項用平均成本估的數字，明細本來就有），清單的合計才不會少算
-- · 行為測試在子交易裡跑，跑完退掉

alter table public.inv_items add column if not exists buy_tax text not null default 'incl';
comment on column public.inv_items.buy_tax is '進貨單價是用哪一種報的：incl 含稅／excl 未稅／exempt 免稅或沒有發票；buy_price 一律存實際付的錢（未稅已加 5%）';

do $migi$
declare
  v text;
  a text;
begin
  if not exists (select 1 from pg_constraint where conname = 'inv_items_buy_tax_check') then
    alter table public.inv_items add constraint inv_items_buy_tax_check check (buy_tax in ('incl', 'excl', 'exempt'));
  end if;

  v := pg_get_functiondef('public.admin_inv_overview_tx(uuid)'::regprocedure);
  if v !~ 'buy_tax' then
    a := $a$'buy_price', i.buy_price,$a$;
    if (length(v) - length(replace(v, a, ''))) / length(a) <> 1 then raise exception 'overview 對不上，沒有改'; end if;
    execute replace(v, a, a || $b$ 'buy_tax', i.buy_tax,$b$);
  end if;

  v := pg_get_functiondef('public.admin_inv_receipt_post_tx(uuid, uuid, date, text, text, jsonb, uuid, text)'::regprocedure);
  if v !~ 'buy_tax' then
    a := $a$* 1.05, v_amt) / v_qty, 6)$a$;
    if (length(v) - length(replace(v, a, ''))) / length(a) <> 1 then raise exception 'receipt_post 對不上，沒有改'; end if;
    execute replace(v, a, a || $b$, buy_tax = p_tax$b$);
  end if;

  v := pg_get_functiondef((select oid from pg_proc where pronamespace = 'public'::regnamespace and proname = 'admin_inv_pos_tx'));
  if v !~ 'est_total' then
    a := $a$'total', o.total,$a$;
    if (length(v) - length(replace(v, a, ''))) / length(a) <> 1 then raise exception '採購單清單對不上，沒有改'; end if;
    execute replace(v, a, a || $b$ 'est_total', o.est_total,$b$);
  end if;
end $migi$;

drop function if exists public.admin_inv_item_price_tx(uuid, numeric);
create or replace function public.admin_inv_item_price_tx(p_item uuid, p_price numeric, p_tax text default 'incl')
returns jsonb language plpgsql security definer set search_path to 'public' as $f$
begin
  if not public.can('finance.write') then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部可以設定進貨單價');
  end if;
  if p_price is not null and p_price <= 0 then
    return jsonb_build_object('ok', false, 'reason', 'bad_price', 'message', '進貨單價要大於 0');
  end if;
  if p_tax is null or p_tax not in ('incl', 'excl', 'exempt') then
    return jsonb_build_object('ok', false, 'reason', 'bad_tax', 'message', '課稅別不對');
  end if;
  -- p_price 是照 p_tax 報的價；存的一律是實際付的錢
  update inv_items set buy_price = round(case when p_tax = 'excl' then p_price * 1.05 else p_price end, 6), buy_tax = p_tax,
         updated_by_staff_id = (select staff_id from public.current_staff()), updated_at = now()
   where id = p_item and org_id = public.current_org_id();
  if not found then
    return jsonb_build_object('ok', false, 'reason', 'not_found', 'message', '找不到這個品項');
  end if;
  return jsonb_build_object('ok', true);
end $f$;
revoke execute on function public.admin_inv_item_price_tx(uuid, numeric, text) from public, anon;
grant execute on function public.admin_inv_item_price_tx(uuid, numeric, text) to authenticated;

-- ── 行為測試：子交易裡造一個品項與進貨單，跑完退掉 ─────
do $t$
declare
  v_s01 uuid := '22222222-2222-2222-2222-222222222222';
  v_uid uuid := (select auth_uid from staff where role in ('owner', 'hq') and auth_uid is not null and deleted_at is null order by role desc limit 1);
  v_day date := (now() at time zone 'Asia/Taipei')::date;
  v_it  uuid;
  r     jsonb;
  v_msg text := '';
begin
  begin
    perform set_config('request.jwt.claims', json_build_object('sub', v_uid, 'role', 'authenticated')::text, true);
    v_it := (public.admin_inv_item_save_tx(null, '課稅別測試品', 'drink', '袋', null, null, 'cogs_drink', null, null, null, true)->>'id')::uuid;
    perform public.admin_inv_item_price_tx(v_it, 1000, 'excl');
    select s into r from jsonb_array_elements(public.admin_inv_overview_tx(v_s01)->'items') s where s->>'id' = v_it::text;
    v_msg := case when (r->>'buy_price')::numeric = 1050 and r->>'buy_tax' = 'excl' then '✅' else '🔴 ' || coalesce(r::text, '空的') end || ' 未稅 1,000 ⇒ 存 1,050，讀得到「未稅」';
    perform public.admin_inv_item_price_tx(v_it, 1000, 'exempt');
    v_msg := v_msg || '　' || case when (select buy_price = 1000 and buy_tax = 'exempt' from inv_items where id = v_it) then '✅' else '🔴' end || ' 免稅 1,000 ⇒ 存 1,000';
    perform public.admin_inv_item_price_tx(v_it, 1000);
    v_msg := v_msg || '　' || case when (select buy_price = 1000 and buy_tax = 'incl' from inv_items where id = v_it) then '✅' else '🔴' end || ' 舊版前端不傳 ⇒ 含稅';
    r := public.admin_inv_item_price_tx(v_it, 1000, 'abc');
    v_msg := v_msg || '　' || case when r->>'reason' = 'bad_tax' then '✅' else '🔴 ' || r::text end || ' 亂傳會擋';
    r := public.admin_inv_receipt_post_tx(v_s01, null, v_day, null, null, jsonb_build_array(jsonb_build_object('kind', 'item', 'item_id', v_it, 'qty', 2, 'amount', 2000)), null, 'excl');
    v_msg := v_msg || '　' || case when (r->>'ok')::boolean and (select buy_price = 1050 and buy_tax = 'excl' from inv_items where id = v_it) then '✅' else '🔴 ' || r::text end || ' 用未稅進貨單入庫 ⇒ 品項跟著變未稅';
    raise exception 'migi_rollback';
  exception when others then
    if sqlerrm <> 'migi_rollback' then v_msg := v_msg || '　🔴 ' || sqlerrm; end if;
  end;
  perform set_config('migi.t', v_msg, true);
end $t$;

-- ── 驗證（單一 SELECT）────────────────────────────────────────
select '① 既有品項都是含稅、單價沒變' as "檢查",
       (select case when count(*) filter (where buy_tax <> 'incl') = 0 then '✅ ' else '⚠ ' end || count(*) || ' 項，有單價的 ' || count(buy_price) || ' 項' from inv_items) as "結果"
union all
select '② 行為', coalesce(nullif(current_setting('migi.t', true), ''), '🔴 沒有訊息')
union all
select '③ 授權：登入的人可以、沒登入的不行，各一個版本', case when count(*) = 4 and bool_and(has_function_privilege('authenticated', p.oid, 'execute') and not has_function_privilege('anon', p.oid, 'execute')) then '✅' else '🔴 ' || count(*) end
  from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('admin_inv_overview_tx', 'admin_inv_receipt_post_tx', 'admin_inv_item_price_tx', 'admin_inv_pos_tx')
union all
select '④ 測試資料沒有留下', case when not exists (select 1 from inv_items where name = '課稅別測試品') then '✅' else '🔴' end
union all
select '⑤ 採購單清單回得出估的金額', case when (select prosrc from pg_proc where pronamespace = 'public'::regnamespace and proname = 'admin_inv_pos_tx') ~ 'est_total' then '✅' else '🔴' end
order by 1;
