-- ============================================================================
-- 2026-12-19 補登自由店 2026 年 11 月薪資（來源：使用者的「薪資計算 - 202611.pdf」）
--
-- 起因：每月損益 11 月的人事是空的（薪資還沒登記）⇒ 損益率 50%、主要成本占營收偏低，都是假的。
--
-- 規則照 2026-12-05 那一批（sql/applied/2026-12-05_匯入自由店薪資.sql）：
--   薪資支出 ＝ 應發 ＝ 月底實發 ＋ 預支 ＋ 員工自付勞健保；一人一月一筆、記在月底（11/30）
--   黃偉晉（表上叫 JIM）不記；這個月實發 0 的孝孝也不記
--   每一筆都驗算過：實發＋預支＋員工自付 ＝ 小計＋獎金（表上每一格對得上）
--
--     筠甄    14,504 ＋ 3,750            ＝ 18,254
--     艾琳     7,056 ＋ 1,850            ＝  8,906
--     KCC    18,620 ＋ 4,300            ＝ 22,920（實發 22,477 ＋ 員工自付健保 443）
--     蔡雨鑫  23,520 ＋ 6,068            ＝ 29,588
--     小田    18,816 ＋ 3,500            ＝ 22,316（實發 15,316 ＋ 預支 7,000）
--     小歪       784 ＋   100            ＝    884
--     芳      14,112 ＋ 2,050            ＝ 16,162
--                                   合計  119,030
--
-- 勞健保（公司負擔）：使用者 12-19「比照 9 跟 10 月」⇒ 繳費單 9,431 扣員工自付 443 ＝ 8,988
--   （9、10 月的繳費單都是 9,431；11 月的繳費單還沒看到，之後金額不同再改這一筆）
-- 重跑不會重複：同一天同一個名稱已經有就不再新增。
-- ============================================================================

insert into fin_entries (org_id, store_id, entry_date, kind, category_code, amount, note, source)
select '11111111-1111-1111-1111-111111111111', '22222222-2222-2222-2222-222222222222', v.d, 'expense', v.c, v.a, v.n, 'import'
  from (values
  (date '2026-11-30', 'pay_hourly', 18254, '2026年11月薪資－筠甄（實發 18,254）'),
  (date '2026-11-30', 'pay_hourly',  8906, '2026年11月薪資－艾琳（實發 8,906）'),
  (date '2026-11-30', 'pay_hourly', 22920, '2026年11月薪資－KCC（實發 22,477＋員工自付勞健保 443）'),
  (date '2026-11-30', 'pay_hourly', 29588, '2026年11月薪資－蔡雨鑫（實發 29,588）'),
  (date '2026-11-30', 'pay_hourly', 22316, '2026年11月薪資－小田（實發 15,316＋預支 7,000）'),
  (date '2026-11-30', 'pay_hourly',   884, '2026年11月薪資－小歪（實發 884）'),
  (date '2026-11-30', 'pay_hourly', 16162, '2026年11月薪資－芳（實發 16,162）'),
  (date '2026-11-30', 'pay_insurance', 8988, '2026年11月勞健保費－公司負擔（繳費單 9,431 扣員工自付 443）')
  ) as v(d, c, a, n)
 where not exists (select 1 from fin_entries e
                    where e.store_id = '22222222-2222-2222-2222-222222222222' and e.deleted_at is null
                      and e.entry_date = v.d and e.note = v.n);

-- ───── 驗證（單一 SELECT） ─────
select
  (select count(*) from fin_entries e where e.store_id = '22222222-2222-2222-2222-222222222222' and e.deleted_at is null
      and e.note like '2026年11月薪資－%') = 7                                                              as "① 11 月薪資 7 筆",
  (select coalesce(sum(e.amount), 0) from fin_entries e where e.store_id = '22222222-2222-2222-2222-222222222222' and e.deleted_at is null
      and e.note like '2026年11月薪資－%') = 119030                                                         as "② 合計 119,030",
  (select count(*) from fin_entries e where e.store_id = '22222222-2222-2222-2222-222222222222' and e.deleted_at is null
      and e.note like '2026年11月薪資－%' and (e.entry_date <> date '2026-11-30' or e.category_code <> 'pay_hourly' or e.kind <> 'expense')) = 0
                                                                                                           as "③ 都記在 11/30 的薪資支出－兼職",
  (select count(*) from fin_entries e where e.store_id = '22222222-2222-2222-2222-222222222222' and e.deleted_at is null
      and e.entry_date = date '2026-11-30' and e.category_code = 'pay_insurance' and e.amount = 8988) = 1   as "④ 11 月勞健保 8,988 一筆",
  -- 負對照：10 月那 8 筆薪資沒有被動到（12-05 匯入的）
  (select count(*) from fin_entries e where e.store_id = '22222222-2222-2222-2222-222222222222' and e.deleted_at is null
      and e.note like '2026年10月薪資－%') = 8                                                              as "⑤ 10 月薪資還是 8 筆";
