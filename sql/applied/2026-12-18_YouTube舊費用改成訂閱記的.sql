/* ============================================================
   YouTube 的舊費用改成「訂閱記的」（2026-12-18 使用者在每月費用登記看到 12/01 那筆沒有跟訂閱連動）

   起因：12-16 把 YouTube 搬進「訂閱與月費」時，2024/08～2026/12 那 29 筆舊費用有掛上訂閱扣款（sub_charges.entry_id），
         但來源還是「匯入」（28 筆）和「每月固定帶入」（12/01 那筆）。
         每月費用頁與後端只認來源是「訂閱」的才鎖住、才標「訂閱」 ⇒ 這 29 筆看起來是一般費用、可以直接改或刪。
   修法：只改來源（順手把每月固定取消），金額、日期、細項都不動。以後的扣款由排程記，本來就是「訂閱」。
   ============================================================ */
update fin_entries e set source = 'sub', is_fixed = false, updated_at = now()
 where e.deleted_at is null and e.source in ('import', 'carried')
   and exists (select 1 from sub_charges c where c.entry_id = e.id and c.deleted_at is null);

-- 驗證（單一 SELECT）
select
  (select count(*) from fin_entries e where e.deleted_at is null and exists (select 1 from sub_charges c where c.entry_id = e.id and c.deleted_at is null)
     and e.source <> 'sub')                                                                                     as "① 掛在訂閱上、來源不是訂閱的（應該是 0）",
  (select count(*) || ' 筆 ' || sum(e.amount) from fin_entries e join sub_charges c on c.entry_id = e.id and c.deleted_at is null
    where e.deleted_at is null and e.source = 'sub')                                                           as "② 訂閱記的費用（應該是 29 筆 7540）",
  (select count(*) = 0 from fin_entries e where e.deleted_at is null and e.source = 'sub' and e.is_fixed)       as "③ 沒有被當成每月固定";
