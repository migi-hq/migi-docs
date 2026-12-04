/* ============================================================
   暫停每天 06:30 的 LINE 日報
   2026-12-04 · 使用者：「先把每日報表傳 LINE 的動作暫停」

   只把排程 daily-report 設成停用（active = false），排程本身、_daily_report_send、通知種類都留著。
   要恢復的時候跑：
     select cron.alter_job((select jobid from cron.job where jobname = 'daily-report'), active := true);
   ⚠ 停用期間的日報不會補送（恢復之後從下一個 06:30 開始）。
   ============================================================ */

select cron.alter_job((select jobid from cron.job where jobname = 'daily-report'), active := false);

-- ── 驗證（單一 SELECT）────────────────────────────────
select case
         when (select active from cron.job where jobname = 'daily-report') = false
           then '✅ daily-report 已暫停（排程還在，之後可以恢復）'
         when not exists (select 1 from cron.job where jobname = 'daily-report')
           then '🔴 找不到 daily-report 這個排程'
         else '🔴 daily-report 還是啟用中'
       end as "驗證";
