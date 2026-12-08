/* ============================================================
   押金兩個細項改口語名稱（2026-12-08 使用者：「照妳建議」）

   起因：同一筆房租押金 $105,000 在後台有四種寫法
     開店投資大類「押金」／數字列「押金（退得回來）」／細項「存出保證金－店面押金」／財產清冊「存出保證金」
   決定：
     · 押金只放開店投資，財產清冊不列（押金不是財產）—— 前端改，不在這份
     · 大類與數字列寫「押金」—— 大類本來就叫押金，前端改
     · 細項改口語：存出保證金－店面押金 → 店面押金、存出保證金－水電瓦斯押金 → 水電瓦斯押金
       （同日先寫房租押金，使用者改成店面押金）
     · 會計科目（account 欄）維持「存出保證金」，給會計師對帳用
   ⚠ 這是 12-04「細項名稱一律用正式科目名稱（科目－子目）」的例外，只限押金這兩個細項。

   只改名稱：fin_entries 存的是細項代碼（category_code），不存名稱 ⇒ 舊資料不用動
   ============================================================ */

update public.fin_categories
   set label = '店面押金',
       description = '店面的房租押金，退租時退回（會計科目：存出保證金）',
       updated_at = now()
 where code = 'cap_deposit';

update public.fin_categories
   set label = '水電瓦斯押金',
       description = '台電、自來水、瓦斯的保證金（會計科目：存出保證金）',
       updated_at = now()
 where code = 'cap_util_dep';

-- 驗證（單一 SELECT）
select
  (select string_agg(code || '＝' || label || '／' || coalesce(account, '（無）'), '、' order by sort)
     from public.fin_categories where parent_code = 'cg_deposit') as "① 押金的細項（名稱／會計科目）",
  case when (select count(*) from public.fin_categories
              where code in ('cap_deposit', 'cap_util_dep') and account = '存出保證金') = 2
       then '✅ 會計科目都還是存出保證金' else '🔴 會計科目被動到' end as "② 會計科目",
  case when (select label from public.fin_categories where code = 'cg_deposit') = '押金'
       then '✅ 大類仍叫押金' else '🔴 大類名稱不對' end as "③ 大類",
  (select count(*) from public.fin_categories where label like '%存出保證金－%') as "④ 還有幾個細項名稱帶「存出保證金－」（應為 0）";
