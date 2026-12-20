/* ============================================================
   兩平上座率 → 打平上座率（2026-12-21，使用者：「兩平上座率有其他名稱嗎？說明也很難懂」→ 照建議）
   跟「投資回收」頁的「打平營收」配成一對：一個看營收、一個看桌子坐了多滿。

   只換給人看的字，邏輯一行不動（三支都用 replace 改，找不到那段字就整份失敗）：
   · _daily_report_payload       LINE 日報的「（兩平 42%」→「（打平 42%」（日報目前暫停，恢復時就是新字）
   · admin_set_report_target_tx   錯誤訊息
   · admin_fin_budget_save_tx     錯誤訊息
   程式碼裡的 breakeven、report_targets.breakeven_occupancy 不改名（程式代號不跟著畫面改）

   ⏸ 刻意沒做「自動算」：系統只記到全店約 4% 的桌時（2026-10 自由店 26,296 分鐘 ÷ 14 桌全月 625,000 分鐘，
     營收卻是全店的 32.9 萬），用它推出來的打平上座率會錯得離譜。等全部桌都在 POS 開桌（正式上線）再做。

   驗證：單一 SELECT，不 raise
   ============================================================ */
do $$
declare
  v_fn text; v_old text; v_new text; v_def text;
begin
  for v_fn, v_old, v_new in
    select * from (values
      ('public._daily_report_payload',       '''（兩平 ''',                           '''（打平 '''),
      ('public.admin_set_report_target_tx', '''兩平上座率要在 0% 到 100% 之間''',      '''打平上座率要在 0% 到 100% 之間'''),
      ('public.admin_fin_budget_save_tx',   '''兩平上座率要在 0% 到 100% 之間''',      '''打平上座率要在 0% 到 100% 之間''')) x
  loop
    -- 三支都只有一個版本（2026-12-21 查過），用名稱找
    select pg_get_functiondef(p.oid) into v_def
      from pg_proc p where p.proname = split_part(v_fn, '.', 2) and p.pronamespace = 'public'::regnamespace;
    if v_def is null or position(v_old in v_def) = 0 then
      raise exception '% 找不到要換的字 %', v_fn, v_old;
    end if;
    execute replace(v_def, v_old, v_new);
  end loop;
end $$;

-- ── 驗證（單一 SELECT）──────────────────────────────
select
  (select case when pg_get_functiondef(p.oid) like '%（打平 %' and pg_get_functiondef(p.oid) not like '%''（兩平 %'
          then '✅' else '🔴' end from pg_proc p where proname = '_daily_report_payload' and pronamespace = 'public'::regnamespace) || ' ① LINE 日報寫打平' as "①",
  (select case when bool_and(pg_get_functiondef(p.oid) like '%打平上座率要在%' and pg_get_functiondef(p.oid) not like '%兩平上座率要在%')
          then '✅' else '🔴' end from pg_proc p
    where proname in ('admin_set_report_target_tx', 'admin_fin_budget_save_tx') and pronamespace = 'public'::regnamespace) || ' ② 兩支存檔的錯誤訊息寫打平' as "②",
  (select count(*)::text from pg_proc where proname in ('_daily_report_payload', 'admin_set_report_target_tx', 'admin_fin_budget_save_tx')
      and pronamespace = 'public'::regnamespace) || ' 支（應該是 3：沒有多出新版本）' as "③";
