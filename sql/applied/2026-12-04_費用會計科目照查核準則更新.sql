/* ============================================================
   費用細項的會計科目：照《營利事業所得稅查核準則》條名更新
   2026-12-04 · 只改 fin_categories.account 的文字，不動細項、代碼、已登記的費用

   依據（全國法規資料庫 PCode=G0340051，第五章第二節各項費用，原文）：
     第 71 條 薪資支出    第八款：依勞工退休金條例提繳之勞工退休金，在當年度已付薪資總額 15% 內以費用列支
                          ⇒ 勞退提撥歸「薪資支出」（草稿原本寫「退休金」）
     第 82 條 水電費瓦斯費 ⇒ 條名就是這四個字（草稿寫「水電瓦斯費」）
     第 84 條 雜項購置    以雜項購置列帳之資產，符合第 77 條之 1（耐用年限不及二年或不超過 8 萬元）
                          得列取得年度費用 ⇒ 牌具與桌墊（小額生財器具）歸這裡
     第 103 條 其他費用或損失 「公會會費及不屬以上各條之費用」⇒ 條名改成全名
                          刷卡手續費、軟體月費、杯具紙巾、清潔用品、其他雜支：準則沒有專門條目，留在這裡
   經濟部會計科目代碼表：512 進貨（在 511 銷貨成本底下）⇒ 「進貨（銷貨成本）」改成「進貨」

   刻意不改：大樓管理費維持「租金支出」—— 第 72 條沒有提到管理費，也沒有寫它不算，交給會計師。
   ⚠ 這張表仍是草稿，會計師看過再定。
   ============================================================ */

update public.fin_categories set account = '薪資支出'       where code = 'pay_pension';
update public.fin_categories set account = '水電費瓦斯費'   where code in ('ops_power', 'ops_water_gas');
update public.fin_categories set account = '雜項購置'       where code = 'ops_tiles';
update public.fin_categories set account = '其他費用或損失' where code in ('ops_card_fee', 'ops_software', 'ops_supplies', 'ops_clean_sup', 'adm_misc');
update public.fin_categories set account = '進貨'           where code in ('cogs_drink', 'cogs_food', 'cogs_snack', 'cogs_merch');

-- ── 驗證（單一 SELECT）────────────────────────────────
-- 期望：改了 13 筆（1 + 2 + 1 + 5 + 4）；舊寫法 0 筆；開店投資與營收的科目原封不動（4 + 4 = 8 筆）
select
  case when (select count(*) from public.fin_categories where
               (code = 'pay_pension' and account = '薪資支出')
            or (code in ('ops_power','ops_water_gas') and account = '水電費瓦斯費')
            or (code = 'ops_tiles' and account = '雜項購置')
            or (code in ('ops_card_fee','ops_software','ops_supplies','ops_clean_sup','adm_misc') and account = '其他費用或損失')
            or (code in ('cogs_drink','cogs_food','cogs_snack','cogs_merch') and account = '進貨')) = 13
       then '✅ ① 13 筆都改好了' else '🔴 ① 改好的不是 13 筆' end
  || E'\n' ||
  case when (select count(*) from public.fin_categories
              where account in ('退休金', '水電瓦斯費', '其他費用', '進貨（銷貨成本）')) = 0
       then '✅ ② 舊寫法一筆都不剩' else '🔴 ② 還有舊寫法' end
  || E'\n' ||
  case when (select count(*) from public.fin_categories where kind = 'capex' and account like '%（%）') = 4
        and (select count(*) from public.fin_categories where kind = 'revenue' and account = '營業收入') = 4
       then '✅ ③ 開店投資與營收的科目沒被動到' else '🔴 ③ 開店投資或營收的科目變了' end
  || E'\n' ||
  '📋 現在的科目：' || (select string_agg(account || ' ' || n, '、' order by account)
                         from (select account, count(*) n from public.fin_categories
                                where kind = 'expense' and not is_group group by account) s)
  as "驗證";
