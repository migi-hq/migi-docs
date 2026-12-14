/* ============================================================
   2026-12-14 · 優惠券：說明寫好處、招待只送一份、過期的不顯示
   使用者：「說明直接說明好處　例如生日暢打 當日暢打不限時數／飲料免費招待1杯／餐飲免費招待1份」

   ① 🆕 _coupon_benefit(coupon_id)：一句話講好處，全系統只有這一份
        （POS 選券彈窗、POS 會員列表、會員 App 錢包、後台都讀它，前端不自己組）
   ② _cart_pricing：「免費」的券一張只免 1 份（有好幾樣時免最貴的那一份）
        原本點 3 杯飲料會 3 杯都免；後台的說明一直寫「只免那一個商品一份」
   ③ _auto_coupons：指定商品的招待券（例：水餃招待券）也自動用，自己一類
   ④ pos_quote_tx／pos_member_detail_tx／get_wallet_tx／admin_list_coupons_tx 多回 benefit
   ⑤ get_wallet_tx：過期、用過的券不再列出來（原本過期的仍顯示「可用」）

   簽名都沒變 ⇒ CREATE OR REPLACE，不掉授權；舊版前端照樣能用。
   任何一處對不上就整份停下、什麼都不改。
   ============================================================ */

create or replace function public._coupon_benefit(p_coupon_id uuid)
returns text
language sql
stable security definer
set search_path to 'public'
as $function$
  select case
    when c.kind = 'birthday' then '當日暢打不限時數'
    when c.discount_type = 'free' then
      x.scope || '免費招待 1 ' || case when x.only_drink then '杯' else '份' end
    when c.discount_type = 'percent' then
      x.scope || ' ' || case when (100 - c.discount_value) % 10 = 0 then ((100 - c.discount_value) / 10)::text
                             else (100 - c.discount_value)::text end || ' 折'
    else x.scope || '折 $' || c.discount_value::text
  end
  || case when c.min_spend    > 0 then '，滿 $' || c.min_spend::text || ' 可用' else '' end
  || case when c.max_discount > 0 then '，最多折 $' || c.max_discount::text else '' end
  from coupons c
  cross join lateral (
    select
      -- 「限飲料、甜點」「限 水餃」⇒「飲料、甜點」「水餃」；「全品項」照舊
      btrim(regexp_replace(coalesce(public._coupon_scope_label(c.id), ''), '^限', '')) as scope,
      coalesce(
        (select p.subcategory = 'DRK' from products p where p.id = c.free_product_id),
        (select bool_and(s.scope_type = 'subcategory' and s.scope_value = 'DRK') from coupon_scopes s where s.coupon_id = c.id),
        false) as only_drink
  ) x
  where c.id = p_coupon_id
$function$;

revoke execute on function public._coupon_benefit(uuid) from public;
revoke execute on function public._coupon_benefit(uuid) from anon, authenticated;


do $patch$
declare
  v_def text; v_old text; v_new text; r record;
begin
  for r in
    select * from (values
      -- ② 招待只送一份：先照舊算「涵蓋的總額」（最低消費看它），再挑最貴的那一份
      ('_cart_pricing',
$o$          cut := case cp.discount_type
                   when 'free'    then cap
$o$,
$n$          -- 🆕 2026-12-14：「免費」一張只免 1 份，有好幾樣時免最貴的那一份；其他品項不碰
          if cp.discount_type = 'free' then
            k := null;
            for i in 1 .. n loop
              if v_match[i] and least(l_unit[i], l_rem[i]) > coalesce(least(l_unit[k], l_rem[k]), 0) then k := i; end if;
            end loop;
            cap := coalesce(least(l_unit[k], l_rem[k]), 0);
            for i in 1 .. n loop v_match[i] := (i = k); end loop;
          end if;

          cut := case cp.discount_type
                   when 'free'    then cap
$n$),
      -- ③ 指定商品的招待券自己一類，排在餐飲券前面（先送指定的，餐飲券再挑別的）
      ('_auto_coupons',
$o$array['birthday', 'fee', 'fnb']$o$,
$n$array['birthday', 'fee', 'item', 'fnb']$n$),
      ('_auto_coupons',
$o$                                   when 'fee'      then 'table_discount'
$o$,
$n$                                   when 'fee'      then 'table_discount'
                                   when 'item'     then 'generic'
$n$),
      ('_auto_coupons',
$o$         and not (mc.id = any(v_ids))
$o$,
$n$         and not (mc.id = any(v_ids))
         and (v_slot <> 'item' or (cp.discount_type = 'free' and cp.free_product_id is not null))
$n$),
      -- ④ 多回 benefit
      ('pos_quote_tx',
$o$        select mc.id, c.name, c.kind
$o$,
$n$        select mc.id, c.name, c.kind, public._coupon_benefit(c.id) as benefit
$n$),
      ('pos_quote_tx',
$o$'kind', oc.kind, 'ok', true,$o$,
$n$'kind', oc.kind, 'benefit', oc.benefit, 'ok', true,$n$),
      ('pos_quote_tx',
$o$'kind', oc.kind, 'ok', false,$o$,
$n$'kind', oc.kind, 'benefit', oc.benefit, 'ok', false,$n$),
      ('pos_member_detail_tx',
$o$          'scope_label', public._coupon_scope_label(c.id),
$o$,
$n$          'scope_label', public._coupon_scope_label(c.id), 'benefit', public._coupon_benefit(c.id),
$n$),
      ('admin_list_coupons_tx',
$o$      'scope_label', public._coupon_scope_label(c.id),
$o$,
$n$      'scope_label', public._coupon_scope_label(c.id), 'benefit', public._coupon_benefit(c.id),
$n$),
      ('get_wallet_tx',
$o$'scope_label', public._coupon_scope_label(c.coupon_id),$o$,
$n$'scope_label', public._coupon_scope_label(c.coupon_id), 'benefit', public._coupon_benefit(c.coupon_id),$n$),
      -- ⑤ 過期、用過的不列
      ('get_wallet_tx',
$o$      and mc.status = 'active'
$o$,
$n$      and mc.status = 'active' and mc.used_at is null
      and (mc.expires_at is null or mc.expires_at > now())
$n$)
    ) as t(fn, o, n)
  loop
    if (select count(*) from pg_proc where pronamespace = 'public'::regnamespace and proname = r.fn) <> 1 then
      raise exception '% 不是剛好一個版本，整份停下', r.fn;
    end if;
    select replace(pg_get_functiondef(oid), E'\r', '') into v_def
      from pg_proc where pronamespace = 'public'::regnamespace and proname = r.fn;
    v_old := replace(r.o, E'\r', ''); v_new := replace(r.n, E'\r', '');
    if (length(v_def) - length(replace(v_def, v_old, ''))) / length(v_old) <> 1 then
      raise exception '% 裡要換的那一段不是剛好一處，整份停下：%', r.fn, left(v_old, 60);
    end if;
    execute replace(v_def, v_old, v_new);
  end loop;
end $patch$;


/* ── 驗證（行為另見 sql/checks/2026-12-14_驗優惠券招待只送一份.sql）── */
with f as (
  select p.oid, p.proname, pg_get_functiondef(p.oid) d
    from pg_proc p
   where p.pronamespace = 'public'::regnamespace and p.prokind = 'f'
     and p.proname in ('_coupon_benefit', '_cart_pricing', '_auto_coupons', 'pos_quote_tx',
                       'pos_member_detail_tx', 'get_wallet_tx', 'admin_list_coupons_tx')
)
select concat_ws(E'\n',
  case when (select count(*) from f) = 7 then '✅ ① 7 支都只有一個版本'
       else '🔴 ① 應該 7 支，實際 ' || (select count(*) from f) end,
  case when (select count(*) from f where proname in ('pos_quote_tx', 'pos_member_detail_tx', 'get_wallet_tx', 'admin_list_coupons_tx')
                                      and d ~ 'public\._coupon_benefit\(') = 4
       then '✅ ② 四支都會回好處說明' else '🔴 ② 有一支沒有回好處說明' end,
  case when (select count(*) from f where proname in ('pos_quote_tx', 'pos_member_detail_tx', 'get_wallet_tx', 'admin_list_coupons_tx')
                                      and has_function_privilege('authenticated', oid, 'execute')) = 4
       then '✅ ③ 四支登入的人照樣叫得動' else '🔴 ③ 有一支登入的人叫不動了' end,
  case when not (select has_function_privilege('authenticated', oid, 'execute') or has_function_privilege('anon', oid, 'execute')
                   from f where proname = '_coupon_benefit')
       then '✅ ④ 說明函式前端直接叫不到' else '🔴 ④ 說明函式前端叫得到' end,
  '線上每張券的說明：' || E'\n' || coalesce((
    select string_agg('　' || c.name || ' → ' || coalesce(public._coupon_benefit(c.id), '🔴 空的'), E'\n' order by c.created_at)
      from coupons c where c.deleted_at is null), '（沒有券）')
) as "驗證";
