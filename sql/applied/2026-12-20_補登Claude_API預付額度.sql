-- 2026-12-20 補登 8/9 兩筆 Claude API 預付額度（使用者：「申請 API 金鑰」→「要」）
-- 依據：Anthropic 收據（Invoice VRMGQPUU-0001／0002，One-time credit purchase，各 US$5）
--   8/9 13:33 收據 2893-1035-9675 ⇒ 卡 9097（中信 MUJI）
--   8/9 13:43 收據 2273-0875-5420 ⇒ 卡 7506（台新 Richart，已停用）
-- 記在總部的每月費用（不是訂閱：用完才再買，不是每月固定扣）。
-- 台幣先照 US$5 × 32 ≈ 160 估，看到信用卡帳單再到每月費用改。
-- 重跑安全：同一天、同一張收據號碼已經有就不再記。

insert into public.fin_entries (org_id, store_id, entry_date, kind, category_code, amount, note, source, voucher, voucher_note, created_by_staff_id, updated_by_staff_id)
select o.org_id, o.id, date '2026-08-09', 'expense', 'ops_software', 160, v.note, 'manual', 'receipt', v.vn,
       'dce83044-ee32-4764-8732-66fbcc77aa9e', 'dce83044-ee32-4764-8732-66fbcc77aa9e'
  from (select id, org_id from public.stores where store_type = '總部' limit 1) o,
       (values ('Claude API 預付額度 US$5（中信 MUJI 9097，台幣為估計）', 'Anthropic 收據 2893-1035-9675'),
               ('Claude API 預付額度 US$5（台新 Richart 7506，台幣為估計）', 'Anthropic 收據 2273-0875-5420')) v(note, vn)
 where not exists (select 1 from public.fin_entries e where e.entry_date = date '2026-08-09' and e.voucher_note = v.vn and e.deleted_at is null);

-- 驗證（單一 SELECT；期望全是 true）
select
  (select count(*) from public.fin_entries e join public.stores s on s.id = e.store_id
    where s.store_type = '總部' and e.entry_date = date '2026-08-09' and e.deleted_at is null
      and e.voucher_note in ('Anthropic 收據 2893-1035-9675', 'Anthropic 收據 2273-0875-5420')) = 2 as "① 兩筆記在總部 8/9",
  (select sum(amount) from public.fin_entries e
    where e.entry_date = date '2026-08-09' and e.deleted_at is null
      and e.voucher_note in ('Anthropic 收據 2893-1035-9675', 'Anthropic 收據 2273-0875-5420')) = 320 as "② 合計 $320（估計）";
