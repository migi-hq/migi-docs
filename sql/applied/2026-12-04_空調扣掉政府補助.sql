/* ============================================================
   2026-12-04 空調扣掉政府補助 121,250（使用者：「政府有補助 121250 空調」→「世界級企業會怎麼做」）
   做法：補助沖減資產成本（IAS 20 允許的兩種做法之一，另一種是遞延收入，兩者每年損益相同）
     · 空調 342,000 → 220,750（實際自己出的錢），備註留總價與補助，事後看得出來
     · 不記成收到那個月的收入：補助是為了買這台空調，要跟著空調的使用年限分攤，
       系統日後做折舊時就照 220,750 提，等於補助自動攤到每一年
   ⚠ 稅務上政府補助要不要課稅、怎麼申報，請會計師確認
   ============================================================ */

update public.fin_entries
   set amount = 220750,
       note = '空調（總價 342,000，政府補助 121,250）',
       updated_at = now(),
       updated_by_staff_id = 'dce83044-ee32-4764-8732-66fbcc77aa9e'
 where id = '66375b9e-0b2d-49da-8c45-d49b746e2f79'
   and source = 'import' and category_code = 'cap_aircon'
   and amount = 342000 and deleted_at is null;

-- 驗證（單一 SELECT）
select concat_ws(E'\n',
  (select case when count(*) = 1 and sum(amount) = 220750 and max(note) like '%政府補助 121,250%' then '✅' else '🔴' end
          || ' 空調 ' || count(*) || ' 筆 ' || coalesce(sum(amount), 0) || '（期望 1 筆 220750，備註寫補助）'
     from public.fin_entries where source = 'import' and category_code = 'cap_aircon' and deleted_at is null),
  (select case when count(*) = 79 and sum(amount) = 3649078 then '✅' else '🔴' end
          || ' 匯入的開店投資 ' || count(*) || ' 筆 ' || sum(amount) || '（期望 79 筆 3649078 ＝ 3770328 − 121250）'
     from public.fin_entries where source = 'import' and kind = 'capex' and deleted_at is null)
) as "驗證";
