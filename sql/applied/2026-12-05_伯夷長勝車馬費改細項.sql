/* ============================================================
   伯夷、長勝的車馬費改細項（2026-12-05 使用者說明身分並選定）
   原本三筆都記在「勞務費－律師及顧問」，但兩位都不是顧問：
   · 伯夷是網紅 KOL：2026-10-19 的車馬費 5,840 與計程車資 210
   · 長勝是麻將桌廠商：2026-11-28 車馬費 10,000（使用者：也算廣告費）
   ⇒ 三筆都改記廣告費－活動及贈品（mkt_event），名稱補上身分，日期、金額不變
   ============================================================ */

update public.fin_entries
   set category_code = 'mkt_event', note = '車馬費（伯夷，網紅）', updated_at = now()
 where id = '0ff1c0a3-8b84-4427-8b8c-c81aed481e9a' and deleted_at is null;

update public.fin_entries
   set category_code = 'mkt_event', note = '計程車資（伯夷，網紅）', updated_at = now()
 where id = '80e1244c-dc87-4bab-8ffd-95b98335b01f' and deleted_at is null;

update public.fin_entries
   set category_code = 'mkt_event', note = '車馬費（長勝，麻將桌廠商）', updated_at = now()
 where id = '7cb7f780-0ede-4f0a-94c2-2d665d3b891b' and deleted_at is null;

/* ── 驗證（單一 SELECT） ── */
select
  case when (select count(*) from public.fin_entries
              where id in ('0ff1c0a3-8b84-4427-8b8c-c81aed481e9a', '80e1244c-dc87-4bab-8ffd-95b98335b01f')
                and category_code = 'mkt_event' and deleted_at is null) = 2
       then '✅' else '🔴' end || ' ① 伯夷兩筆（6,050）是廣告費－活動及贈品' || E'\n' ||
  case when (select count(*) from public.fin_entries
              where id = '7cb7f780-0ede-4f0a-94c2-2d665d3b891b'
                and category_code = 'mkt_event' and amount = 10000 and deleted_at is null) = 1
       then '✅' else '🔴' end || ' ② 長勝 10,000 是廣告費－活動及贈品' || E'\n' ||
  case when not exists (select 1 from public.fin_entries
                         where deleted_at is null and category_code = 'adm_legal'
                           and (note like '%伯夷%' or note like '%長勝%'))
       then '✅' else '🔴' end || ' ③ 勞務費－律師及顧問底下沒有伯夷、長勝了' as "驗證";
