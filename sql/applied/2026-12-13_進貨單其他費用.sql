/* ============================================================
   進貨單多一格「其他」：袋子、運費填正的，折扣填負的（2026-12-13 使用者：「其他那格也做」）

   inv_receipts.other         整張單的其他（實際付的錢，含稅）；total 已經包含它
   inv_receipt_lines.other    照每一行金額的比例攤到那一行的份（加起來＝整張的 other）
   🔴 amount 仍然是那一行標的價錢 ⇒ 記住的進貨單價、進價紀錄不受影響
      庫存成本、每月費用、作廢退回一律用 amount ＋ other
   入庫那支多一個參數 p_other（照這張單的課稅別打，未稅的自己加 5%），簽名變了 ⇒ 建新的、刪舊的、重新授權
   ============================================================ */
alter table public.inv_receipts add column other bigint not null default 0;
alter table public.inv_receipt_lines add column other bigint not null default 0;
comment on column public.inv_receipts.other is '袋子、運費（正）或折扣（負），含稅；total 已包含';
comment on column public.inv_receipt_lines.other is '整張單的 other 照金額比例攤到這一行的份；庫存成本＝amount＋other';

create function pg_temp._rep(d text, o text, n text) returns text language plpgsql as $p$
declare c int;
begin
  o := replace(o, chr(13), ''); n := replace(n, chr(13), '');   -- 從 Windows 貼過來換行會多一個 CR
  c := (length(d) - length(replace(d, o, ''))) / length(o);
  if c <> 1 then raise exception '對不上（% 處）：%', c, left(o, 90); end if;
  return replace(d, o, n);
end $p$;
do $$
declare
  f regprocedure := 'public.admin_inv_receipt_post_tx(uuid,uuid,date,text,text,jsonb,uuid,text)'::regprocedure;
  d text := replace(pg_get_functiondef(f), chr(13), '');
begin
  d := pg_temp._rep(d, $q$p_tax text DEFAULT 'incl'::text)$q$, $q$p_tax text DEFAULT 'incl'::text, p_other bigint DEFAULT 0)$q$);
  d := pg_temp._rep(d, $q$  v_item    uuid;      -- 非庫存那一行的品項（有打數量才有）$q$, $q$  v_item    uuid;      -- 非庫存那一行的品項（有打數量才有）
  v_other   bigint := 0;   -- 袋子、運費、折扣（含稅）
  v_goods   bigint;        -- 各行加起來，還沒加其他
  v_cum     bigint := 0;
  v_share   bigint;$q$);
  d := pg_temp._rep(d, $q$  -- 🆕 2026-12-11 店長的兩道擋牆（老闆、總部不受限）$q$, $q$  -- 其他：未稅單的跟著加 5%，四捨五入在整張單的合計上（跟畫面算法一樣）
  v_goods := v_total;
  if coalesce(p_other, 0) <> 0 then
    v_other := case when p_tax = 'excl'
                    then round(((select sum((x->>'net')::numeric) from jsonb_array_elements(p_lines) x) + p_other) * 1.05) - v_goods
                    else p_other end;
    if v_goods + v_other <= 0 then
      return jsonb_build_object('ok', false, 'reason', 'bad_other', 'message', '折扣比買的東西還多，請再看一下「其他」那一格');
    end if;
    v_total := v_goods + v_other;
  end if;

  -- 🆕 2026-12-11 店長的兩道擋牆（老闆、總部不受限）$q$);
  d := pg_temp._rep(d, $q$  update inv_receipts set tax_mode = p_tax,$q$, $q$  update inv_receipts set other = v_other, tax_mode = p_tax,$q$);
  d := pg_temp._rep(d, $q$then v_total - (select coalesce(sum((x->>'net')::numeric), 0) from jsonb_array_elements(p_lines) x) else 0 end$q$,
                       $q$then v_total - (select coalesce(sum((x->>'net')::numeric), 0) from jsonb_array_elements(p_lines) x) - coalesce(p_other, 0) else 0 end$q$);
  d := pg_temp._rep(d, $q$    v_amt := (l->>'amount')::numeric;
$q$, $q$    v_amt := (l->>'amount')::numeric;
    -- 照比例攤：用累計金額四捨五入再相減，加起來一定等於整張的其他
    v_share := round(v_other * (v_cum + v_amt)::numeric / v_goods) - round(v_other * v_cum::numeric / v_goods);
    v_cum := v_cum + v_amt;
$q$);
  d := pg_temp._rep(d, $q$note, po_line_id, free_qty)
      values (v_org, v_id, v_n, 'item',$q$, $q$note, po_line_id, other, free_qty)
      values (v_org, v_id, v_n, 'item',$q$);
  d := pg_temp._rep(d, $q$v_lnote, nullif(l->>'po_line_id', '')::uuid, coalesce(nullif(l->>'free', '')::numeric, 0));$q$, $q$v_lnote, nullif(l->>'po_line_id', '')::uuid, v_share, coalesce(nullif(l->>'free', '')::numeric, 0));$q$);
  d := pg_temp._rep(d, $q$'receive', v_qty, v_amt, 'inv_receipts'$q$, $q$'receive', v_qty, v_amt + v_share, 'inv_receipts'$q$);
  d := pg_temp._rep(d, $q$kind, item_id, qty, amount, category_code, note, po_line_id)
      values (v_org, v_id, v_n, 'expense', v_item, v_qty, v_amt, l->>'category_code', v_lnote, nullif(l->>'po_line_id', '')::uuid);$q$,
    $q$kind, item_id, qty, amount, category_code, note, po_line_id, other)
      values (v_org, v_id, v_n, 'expense', v_item, v_qty, v_amt, l->>'category_code', v_lnote, nullif(l->>'po_line_id', '')::uuid, v_share);$q$);
  d := pg_temp._rep(d, $q$select l.category_code, sum(l.amount) amt,$q$, $q$select l.category_code, sum(l.amount + l.other) amt,$q$);
  execute d;
  drop function public.admin_inv_receipt_post_tx(uuid, uuid, date, text, text, jsonb, uuid, text);

  d := replace(pg_get_functiondef('public.admin_inv_receipt_void_tx(uuid,text)'::regprocedure), chr(13), '');
  execute pg_temp._rep(d, $q$'receive_void', -l.qty, l.amount, 'inv_receipts'$q$, $q$'receive_void', -l.qty, l.amount + l.other, 'inv_receipts'$q$);
  d := replace(pg_get_functiondef('public.admin_inv_receipt_tx(uuid)'::regprocedure), chr(13), '');
  execute pg_temp._rep(d, $q$'tax', r.tax, 'total', r.total,$q$, $q$'tax', r.tax, 'other', r.other, 'total', r.total,$q$);
end $$;
revoke execute on function public.admin_inv_receipt_post_tx(uuid, uuid, date, text, text, jsonb, uuid, text, bigint) from public, anon;
grant  execute on function public.admin_inv_receipt_post_tx(uuid, uuid, date, text, text, jsonb, uuid, text, bigint) to authenticated;

/* 用老闆的身分實際入庫四次，量完退回 */
do $$
declare
  v_owner uuid := (select auth_uid from staff where role = 'owner' and auth_uid is not null and deleted_at is null limit 1);
  v_store uuid := '22222222-2222-2222-2222-222222222222';
  v_today date := (now() at time zone 'Asia/Taipei')::date;
  v_a uuid := (select id from inv_items where name = '水餃');
  v_b uuid := (select id from inv_items where name = '刀削牛肉麵');
  j jsonb; v_id uuid;
  a text := '⚪ 沒跑到'; b text := '⚪ 沒跑到'; c text := '⚪ 沒跑到'; e text := '⚪ 沒跑到';
begin
  begin
    perform set_config('request.jwt.claims', jsonb_build_object('sub', v_owner, 'role', 'authenticated')::text, true);
    -- ⓐ 180 ＋ 295 ＋ 袋子 1 ＝ 476；作廢後庫存金額歸零
    j := public.admin_inv_receipt_post_tx(v_store, null, v_today, null, null, jsonb_build_array(jsonb_build_object('kind','item','item_id',v_a,'qty',1,'amount',180), jsonb_build_object('kind','item','item_id',v_b,'qty',1,'amount',295)), null, 'incl', 1);
    v_id := (j->>'id')::uuid;
    a := coalesce(j->>'message', '合計 ' || (select total || '、稅 ' || tax from inv_receipts where id = v_id) || '、費用 ' || (select sum(amount) from fin_entries where receipt_id = v_id)
         || '、單價 ' || (select string_agg(trim_scale(buy_price)::text, '／' order by name desc) from inv_items where id in (v_a, v_b))
         || '、成本 ' || (select sum(round(avg_cost)) from inv_store_items where store_id = v_store and item_id in (v_a, v_b)));
    perform public.admin_inv_receipt_void_tx(v_id, '測試');
    a := a || '、作廢後數量 ' || trim_scale(public._inv_qty(v_store, v_a) + public._inv_qty(v_store, v_b)) || ' 費用 ' || (select count(*) from fin_entries where receipt_id = v_id and deleted_at is null);
    -- ⓑ 850 ＋ 400 優惠 100 ＝ 1,150
    j := public.admin_inv_receipt_post_tx(v_store, null, v_today, null, null, jsonb_build_array(jsonb_build_object('kind','item','item_id',v_a,'qty',1,'amount',850), jsonb_build_object('kind','expense','category_code','ops_supplies','note','測試袋','amount',400)), null, 'exempt', -100);
    v_id := (j->>'id')::uuid;
    b := coalesce(j->>'message', '合計 ' || (select total from inv_receipts where id = v_id) || '、攤 ' || (select string_agg(other::text, '／' order by line_no) from inv_receipt_lines where receipt_id = v_id)
         || '、費用 ' || (select string_agg(amount::text, '／' order by amount desc) from fin_entries where receipt_id = v_id));
    -- ⓒ 未稅 100 ＋ 200 ＋ 運費 10 ⇒ 310 ＋ 稅 16 ＝ 326
    j := public.admin_inv_receipt_post_tx(v_store, null, v_today, null, null, jsonb_build_array(jsonb_build_object('kind','item','item_id',v_a,'qty',1,'amount',100), jsonb_build_object('kind','item','item_id',v_b,'qty',1,'amount',200)), null, 'excl', 10);
    v_id := (j->>'id')::uuid;
    c := coalesce(j->>'message', (select total || '、稅 ' || tax || '、明細加總 ' || (select sum(amount + other) from inv_receipt_lines where receipt_id = v_id) from inv_receipts where id = v_id));
    -- ⓓ 折扣太多要擋；不帶其他照舊
    j := public.admin_inv_receipt_post_tx(v_store, null, v_today, null, null, jsonb_build_array(jsonb_build_object('kind','item','item_id',v_a,'qty',1,'amount',100)), null, 'incl', -100);
    e := coalesce(j->>'reason', '🔴 沒擋');
    j := public.admin_inv_receipt_post_tx(v_store, null, v_today, null, null, jsonb_build_array(jsonb_build_object('kind','item','item_id',v_a,'qty',1,'amount',100)), null, 'incl');
    e := e || '、照舊 ' || coalesce(j->>'total', j->>'message');
    raise exception 'migi_rollback';
  exception when others then
    if sqlerrm <> 'migi_rollback' then e := '🔴 ' || sqlerrm; end if;
  end;
  perform set_config('request.jwt.claims', '', true);
  perform set_config('migi.a', coalesce(a, '空'), true); perform set_config('migi.b', coalesce(b, '空'), true);
  perform set_config('migi.c', coalesce(c, '空'), true); perform set_config('migi.e', coalesce(e, '空'), true);
end $$;

select * from (values
  (1, '180 ＋ 295 ＋ 袋子 1', current_setting('migi.a', true), current_setting('migi.a', true) = '合計 476、稅 23、費用 476、單價 180／295、成本 476、作廢後數量 0 費用 0'),
  (2, '850 ＋ 400 優惠 100', current_setting('migi.b', true), current_setting('migi.b', true) = '合計 1150、攤 -68／-32、費用 782／368'),
  (3, '未稅 300 ＋ 運費 10', current_setting('migi.c', true), current_setting('migi.c', true) = '326、稅 16、明細加總 326'),
  (4, '折扣太多擋下、不填照舊', current_setting('migi.e', true), current_setting('migi.e', true) = 'bad_other、照舊 100'),
  (5, '入庫那支只有一個版本、登入才叫得動', (select count(*) || ' 個' from pg_proc where proname = 'admin_inv_receipt_post_tx'),
      (select count(*) = 1 and bool_and(has_function_privilege('authenticated', oid, 'execute') and not has_function_privilege('anon', oid, 'execute')) from pg_proc where proname = 'admin_inv_receipt_post_tx')),
  (6, '測試沒留東西、舊單沒變', (select string_agg(doc_no || ' ' || total || ' 其他 ' || other, '、' order by doc_no) from public.inv_receipts),
      not exists (select 1 from public.inv_receipts where other <> 0) and not exists (select 1 from public.inv_items where name = '測試袋'))
) v(序, 檢查, 實際, 通過);
