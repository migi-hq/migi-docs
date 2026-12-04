-- ============================================================================
-- 2026-12-05 折舊殘值改成 0（使用者：「改殘值0」）
--
-- 原本：殘值 ＝ round(成本 ÷（耐用年數＋1）) —— 台灣稅務實務的慣例，**現行法規沒有這個算式**
--   （所得稅法第 54 條、施行細則第 48 條、查核準則第 95 條都只說「應預估殘值」）。
-- 現在：殘值 ＝ 0（IFRS 的做法：殘值是「用完之後實際能賣多少」，裝潢、冷氣、麻將桌幾乎賣不掉）。
--
-- 只改 _fin_dep_residual 一支 —— _fin_dep_monthly、_fin_asset_calc、_fin_pnl_core、admin_fin_assets_tx
--   全部透過它取殘值（12-05 掃全庫確認，沒有別的地方自己算）。
-- 簽名不變 ⇒ create or replace，授權不會掉。
--
-- 自由店四項照年數攤的影響（各項 round(成本 ÷ 60)）：
--   室內裝修工程 2,576,600 → 42,943　空調 220,750 → 3,679　麻將桌 245,000 → 4,083　麻將椅 156,815 → 2,614
--   每月折舊 44,433 → 53,319；第 60 個月攤剩下的，5 年後帳面價值歸 0。
-- ⚠ 會計師若要求保留殘值，改回這一支就好。
-- ============================================================================

create or replace function public._fin_dep_residual(p_cost bigint, p_years integer)
 returns bigint
 language sql
 immutable
 set search_path to 'public'
as $function$ select 0::bigint $function$;

comment on function public._fin_dep_residual(bigint, integer) is
  '折舊的預留殘值。2026-12-05 起一律 0（使用者拍板；原本是成本÷(年數+1)，那是實務慣例不是法條）。全系統只有這一支決定殘值。';

-- 驗證（單一 SELECT，不用 raise）
with k as (select * from public._fin_asset_calc('11111111-1111-1111-1111-111111111111', '22222222-2222-2222-2222-222222222222',
                                                (now() at time zone 'Asia/Taipei')::date)),
a as (select a.*, k.cost, k.residual, k.monthly, k.months, k.accum, k.book from fin_assets a join k on k.asset_id = a.id),
n as (select ((extract(year from (now() at time zone 'Asia/Taipei')) - 2024) * 12
              + extract(month from (now() at time zone 'Asia/Taipei')) - 8 + 1)::int as m),   -- 2024/08 起到這個月共幾個月
p as (select sum((x->>'dep')::bigint) as dep
        from jsonb_array_elements(public._fin_pnl_core('11111111-1111-1111-1111-111111111111', '22222222-2222-2222-2222-222222222222')) x)
select concat_ws(E'\n',
  (select case when public._fin_dep_residual(2576600, 5) = 0 and public._fin_dep_monthly(2576600, 5) = 42943 then '✅' else '🔴' end
          || ' 室內裝修工程：殘值 ' || public._fin_dep_residual(2576600, 5) || '（期望 0）、月折舊 '
          || public._fin_dep_monthly(2576600, 5) || '（期望 2576600÷60 ＝ 42943）'),
  (select case when sum(residual) filter (where treatment = 'depreciate') = 0
                and sum(monthly) filter (where treatment = 'depreciate') = 53319 then '✅' else '🔴' end
          || ' 四項照年數攤：殘值合計 ' || sum(residual) filter (where treatment = 'depreciate') || '（期望 0）、每月折舊 '
          || sum(monthly) filter (where treatment = 'depreciate') || '（期望 42943＋3679＋4083＋2614 ＝ 53319）' from a),
  (select case when sum(accum) filter (where treatment = 'depreciate') = 53319 * (select m from n)
                and sum(book) filter (where treatment = 'depreciate') = 3199165 - 53319 * (select m from n) then '✅' else '🔴' end
          || ' 累計 ' || sum(accum) filter (where treatment = 'depreciate') || '（另算 53319 × ' || (select m from n) || ' 個月）、帳面 '
          || sum(book) filter (where treatment = 'depreciate') || '（另算 3199165 − 累計）' from a),
  (select case when bool_and(cost - monthly * 59 > 0) then '✅' else '🔴' end
          || ' 第 60 個月攤剩下的都是正數：' || string_agg(code || ' ' || (cost - monthly * 59), '、' order by code)
     from a where treatment = 'depreciate'),
  (select case when p.dep = (select sum(accum) from a where treatment = 'depreciate') + 311712 then '✅' else '🔴' end
          || ' 每月損益的折舊與攤提加總 ' || p.dep || ' ＝ 清冊累計折舊 ＋ 費用化列管 311712（兩支函式算出同一個數字）' from p),
  (select case when has_function_privilege('authenticated', 'public.admin_fin_assets_tx(uuid)', 'execute')
               then '✅' else '🔴' end || ' 後台讀清冊的函式授權還在')
) as "驗證";
