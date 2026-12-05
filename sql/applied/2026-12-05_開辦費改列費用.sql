/* ============================================================
   開辦費改列費用：營業登記代辦費移回每月費用，停用「開辦費」細項
   2026-12-05 · 使用者同意（「照妳建議」）

   為什麼
   · 會計準則：IFRS 第 38 號第 69 段規定，設立與開業前的支出一律在發生時認列費用，不能列成資產
   · 稅法：所得稅法 2009 年修正後，開辦費不再分年攤提。查核準則第 96 條第四款只剩過渡規定
     （98 年 5 月 28 日以前發生、還沒攤完的）
   ⇒ 2024-05-13 的營業登記代辦費 6,150，就是那個月的費用
   · 12-05 稍早那份把它從「勞務費－會計師」改成開店投資的「開辦費」，是我改錯了，這份改回去

   做什麼
   ① 那一筆：kind capex → expense，細項 cap_opening → adm_accounting（勞務費－會計師），
      日期、金額、名稱都不變
   ② 停用 cap_opening（不刪：細項被外鍵指著，停用就是登記卡選不到）
      並把說明改成停用的理由，下次有人在管理分類看到才知道為什麼

   影響
   · 資產清冊「還沒列冊」只剩店面押金（押金本來就單獨列在清單最下面）
   · 每月損益 2024 年 5 月多 6,150 費用；開店投資總額少 6,150
   ============================================================ */

update public.fin_entries
   set kind = 'expense',
       category_code = 'adm_accounting',
       updated_at = now()
 where category_code = 'cap_opening'
   and kind = 'capex'
   and deleted_at is null
   and entry_date = date '2024-05-13'
   and amount = 6150;

update public.fin_categories
   set is_active = false,
       description = '已停用（2026-12-05）：所得稅法 2009 年修正後開辦費不再分年攤提，IFRS 也規定開業前支出發生時就認列費用。開幕前的花費請記在每月費用登記，照性質選細項（例：登記代辦記勞務費－會計師）。',
       updated_at = now()
 where code = 'cap_opening';

/* ── 驗證（單一 SELECT） ── */
select
  case when (select count(*) from public.fin_entries
              where category_code = 'adm_accounting' and kind = 'expense' and deleted_at is null
                and entry_date = date '2024-05-13' and amount = 6150) = 1
       then '✅' else '🔴' end || ' ① 營業登記代辦費 6,150 是 2024-05-13 的費用（勞務費－會計師）' || E'\n' ||
  case when (select count(*) from public.fin_entries
              where category_code = 'cap_opening' and deleted_at is null) = 0
       then '✅' else '🔴' end || ' ② 開辦費底下沒有任何一筆了' || E'\n' ||
  case when (select not is_active from public.fin_categories where code = 'cap_opening')
       then '✅' else '🔴' end || ' ③ 開辦費細項已停用' || E'\n' ||
  case when (select count(*) from public.fin_entries
              where kind = 'capex' and asset_id is null and deleted_at is null
                and category_code not in ('cap_deposit', 'cap_util_dep')) = 0
       then '✅' else '🔴' end || ' ④ 還沒列冊的開店投資：除了押金一筆都沒有' as "驗證";
