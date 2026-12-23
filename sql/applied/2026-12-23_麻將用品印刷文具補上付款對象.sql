-- 麻將用品、印刷品、文具、影印、攝影、KOL 等 31 筆補上付款對象（2026-12-23 使用者逐筆回答）；MAYU 高雄自由店，金額、日期、細項都不變
--
--   買東西的 24 筆 52,229 元 ⇒ 換成進貨單，同一天同一家併成一張，共 18 張（補登的 is_history，不動庫存、不進應付）
--     MAYU 總部 8 筆、九乘九 5 筆、健豪 4 筆、大創 3 筆、健大鎖印行 2 筆、小北百貨 1 筆、宜得利 1 筆
--   不是東西的 7 筆 25,666 元 ⇒ 直接在那一筆填付款對象，不開進貨單
--     影印費 4 筆（晴宏影印）、形象攝影（多點影像）、LINE 群組防翻群機器人（蝦皮）、KOL 社群宣傳（高雄點）
--   「價目牌」改名「客製小物價格牌」（使用者）；「高雄點 IG、FB 廣告」改名「KOL 社群宣傳貼文（IG、FB）」（高雄點是 KOL，付款對象另外記）
--   新增付款對象：大創、健豪、健大鎖印行（進貨）；晴宏影印、多點影像、高雄點（其他）
--   憑證與稅別照那一家的設定；健大鎖印行不知道給什麼憑證，先不填、記免稅
--
-- 🔴 有一筆對不上 ⇒ 整份中止，什麼都不會改。重跑也會中止。

do $$
declare
  v_store uuid := '22222222-2222-2222-2222-222222222222';   -- MAYU 高雄自由店
  v_org   uuid := (select org_id from stores where id = v_store);
  v_code  text := (select code from stores where id = v_store);
  v_owner uuid := (select id from staff where role = 'owner' and auth_uid is not null and deleted_at is null limit 1);
  s inv_suppliers%rowtype; v_id uuid; v_entry uuid; v_no text; v_line int;
  v_docs int := 0; v_n int := 0; v_sum bigint := 0; v_svc int := 0; v_svcsum bigint := 0;
  v_was bigint; v_now bigint; d record; r record;
begin
  select coalesce(sum(amount), 0) into v_was from fin_entries where store_id = v_store and kind = 'expense' and deleted_at is null;

  -- 新的付款對象
  for r in select * from (values ('大創', 'goods', 'invoice', 'incl'), ('健豪', 'goods', 'invoice', 'incl'), ('健大鎖印行', 'goods', null, 'exempt'),
                                 ('晴宏影印', 'other', null, null), ('多點影像', 'other', null, null), ('高雄點', 'other', null, null)) t(nm, k, vch, tax)
  loop
    if exists (select 1 from inv_suppliers where org_id = v_org and name = r.nm) then raise exception '名單上已經有「%」', r.nm; end if;
    insert into inv_suppliers (org_id, name, payee_kind, order_via, pay_terms, voucher, tax_mode, created_by_staff_id, updated_by_staff_id)
    values (v_org, r.nm, r.k, case when r.k = 'goods' then 'self' end, case when r.k = 'goods' then 'on_receipt' end, r.vch, r.tax, v_owner, v_owner);
  end loop;

  create temp table _fix on commit drop as
  select e.id, e.entry_date, e.amount, e.category_code, x.sup, x.goods, coalesce(x.new_note, e.note) as note
    from (values
      (date '2024-06-24', '備用麻將 2 組', 2604, 'MAYU 總部', true, null),
      (date '2024-06-24', '籌碼卡 8,000 張（含運費 1,023）', 5897, 'MAYU 總部', true, null),
      (date '2024-06-24', '牌尺 17 組', 1785, 'MAYU 總部', true, null),
      (date '2024-06-24', '坐墊樣品 2 個', 457, 'MAYU 總部', true, null),
      (date '2024-06-24', '會員卡 2,000 張（啟點）', 23250, 'MAYU 總部', true, null),
      (date '2024-08-12', '風骰 16 個（含運費）', 1328, 'MAYU 總部', true, null),
      (date '2024-08-12', '坐墊 13 個', 2910, 'MAYU 總部', true, null),
      (date '2024-12-28', '會員卡', 7000, 'MAYU 總部', true, null),
      (date '2024-08-19', '籌碼卡收納盒', 330, '大創', true, null),
      (date '2024-08-19', '籌碼卡收納盒', 1100, '大創', true, null),
      (date '2024-09-19', '花牌收納盒', 813, '大創', true, null),
      (date '2026-02-16', '麻將籃、濾水網', 109, '小北百貨', true, null),
      (date '2024-11-29', '識別證貼紙', 115, '健豪', true, null),
      (date '2025-02-16', '入會申請書印製', 735, '健豪', true, null),
      (date '2025-08-11', '入會申請書印製', 746, '健豪', true, null),
      (date '2026-02-28', '入會申請書印製', 746, '健豪', true, null),
      (date '2025-01-16', '壓克力架', 85, '九乘九', true, null),
      (date '2025-04-01', '價目牌', 138, '九乘九', true, '客製小物價格牌'),
      (date '2024-09-19', '會員卡收納冊', 263, '九乘九', true, null),
      (date '2024-11-19', '會員卡收納冊', 355, '九乘九', true, null),
      (date '2025-06-20', '會員卡收納冊', 263, '九乘九', true, null),
      (date '2024-08-05', '文具收納盒', 800, '宜得利', true, null),
      (date '2024-09-18', '統一發票章', 200, '健大鎖印行', true, null),
      (date '2025-06-11', '公司章', 200, '健大鎖印行', true, null),
      (date '2025-03-16', '影印費', 56, '晴宏影印', false, null),
      (date '2025-03-16', '影印費', 70, '晴宏影印', false, null),
      (date '2025-10-07', '影印費', 20, '晴宏影印', false, null),
      (date '2025-12-08', '影印費', 20, '晴宏影印', false, null),
      (date '2024-08-12', '形象攝影（8/8 拍攝）', 20000, '多點影像', false, null),
      (date '2024-08-12', '高雄點 IG、FB 廣告', 4000, '高雄點', false, 'KOL 社群宣傳貼文（IG、FB）'),
      (date '2025-08-11', 'LINE 群組防翻群機器人', 1500, '蝦皮', false, null)) x(d, note, amt, sup, goods, new_note)
    join fin_entries e on e.store_id = v_store and e.kind = 'expense' and e.source = 'import' and e.deleted_at is null and e.supplier_id is null
                      and e.entry_date = x.d and e.note = x.note and e.amount = x.amt
                      and e.category_code in ('ops_tiles', 'mkt_print', 'adm_office', 'mkt_ads', 'ops_software');

  -- 買東西的：一天一家一張進貨單
  for d in select entry_date, sup, sum(amount)::bigint as total from _fix where goods group by entry_date, sup order by entry_date, sup loop
    v_docs := v_docs + 1; v_line := 0;
    select * into strict s from inv_suppliers where org_id = v_org and name = d.sup;
    select 'PR-' || v_code || '-' || to_char(d.entry_date, 'YYMMDD') || '-' || lpad((coalesce(max(right(doc_no, 4)::int), 0) + 1)::text, 4, '0') into v_no
      from inv_receipts where doc_no like 'PR-' || v_code || '-' || to_char(d.entry_date, 'YYMMDD') || '-%';
    insert into inv_receipts (org_id, store_id, doc_no, supplier_id, received_on, note, total, other, tax_mode, tax, is_history, created_by_staff_id)
    values (v_org, v_store, v_no, s.id, d.entry_date, '從帳還原', d.total, 0, coalesce(s.tax_mode, 'exempt'),
            case when s.tax_mode = 'incl' then round(d.total * 5 / 105.0) else 0 end, true, v_owner)
    returning id into v_id;
    for r in select * from _fix where goods and entry_date = d.entry_date and sup = d.sup order by amount desc loop
      v_line := v_line + 1; v_n := v_n + 1; v_sum := v_sum + r.amount;
      update fin_entries set deleted_at = now(), updated_at = now(), updated_by_staff_id = v_owner where id = r.id;
      insert into fin_entries (org_id, store_id, entry_date, kind, category_code, amount, note, source, receipt_id, voucher, created_by_staff_id, updated_by_staff_id)
      values (v_org, v_store, r.entry_date, 'expense', r.category_code, r.amount, r.note, 'receipt', v_id, s.voucher, v_owner, v_owner)
      returning id into v_entry;
      insert into inv_receipt_lines (org_id, receipt_id, line_no, kind, item_id, qty, amount, category_code, note, other, fin_entry_id)
      values (v_org, v_id, v_line, 'expense', null, null, r.amount, r.category_code, r.note, 0, v_entry);
    end loop;
  end loop;
  if v_docs <> 18 or v_n <> 24 or v_sum <> 52229 then raise exception '買東西的對到 % 張 % 筆 % 元（應該是 18 張 24 筆 52229），整份不做', v_docs, v_n, v_sum; end if;

  -- 不是東西的：直接填
  for r in select * from _fix where not goods loop
    update fin_entries set supplier_id = (select id from inv_suppliers where org_id = v_org and name = r.sup), note = r.note, updated_at = now(), updated_by_staff_id = v_owner where id = r.id;
    v_svc := v_svc + 1; v_svcsum := v_svcsum + r.amount;
  end loop;
  if v_svc <> 7 or v_svcsum <> 25666 then raise exception '影印、攝影、機器人、KOL 對到 % 筆 % 元（應該是 7 筆 25666），整份不做', v_svc, v_svcsum; end if;

  select coalesce(sum(amount), 0) into v_now from fin_entries where store_id = v_store and kind = 'expense' and deleted_at is null;
  if v_was <> v_now then raise exception '費用合計變了（% → %），整份不做', v_was, v_now; end if;
  perform set_config('migi.was', v_was::text, true);
end $$;

-- 驗證（單一 SELECT）
with e as (select e.*, coalesce(r.supplier_id, e.supplier_id) as sid from fin_entries e left join inv_receipts r on r.id = e.receipt_id
            where e.store_id = '22222222-2222-2222-2222-222222222222' and e.deleted_at is null and e.kind = 'expense'),
     t as (select e.category_code, e.note, e.amount, s.name as sup from e left join inv_suppliers s on s.id = e.sid)
select '① 麻將用品、印刷品、文具都有付款對象' as 檢查,
       case when count(*) filter (where sup is null) = 0 then '✅ ' else '🔴 還有 ' || count(*) filter (where sup is null) || ' 筆空的，' end || count(*) || ' 筆' as 結果
  from t where category_code in ('ops_tiles', 'mkt_print', 'adm_office')
union all
select '② 新的六家', case when count(*) = 6 then '✅ ' else '🔴 ' end || string_agg(name || ' ' || n || ' 筆 ' || a || ' 元', '、' order by a desc)
  from (select s.name, count(e.id) n, sum(e.amount) a from inv_suppliers s join e on e.sid = s.id where s.name in ('大創', '健豪', '健大鎖印行', '晴宏影印', '多點影像', '高雄點') group by 1) q
union all
select '③ 進貨單明細等於總額、不動庫存', case when not exists (select 1 from inv_receipts r where r.is_history and r.total <> (select coalesce(sum(l.amount), 0) from inv_receipt_lines l where l.receipt_id = r.id) + coalesce(r.other, 0) and r.created_at > now() - interval '10 minutes')
         and not exists (select 1 from inv_moves m join inv_receipts r on r.id = m.ref_id where r.is_history) then '✅' else '🔴 對不起來' end
union all
select '④ 兩個改名', case when exists (select 1 from t where note = 'KOL 社群宣傳貼文（IG、FB）' and sup = '高雄點') and exists (select 1 from t where note = '客製小物價格牌' and sup = '九乘九') and not exists (select 1 from t where note = '價目牌') then '✅ 客製小物價格牌、KOL 社群宣傳貼文（IG、FB）' else '🔴' end
union all
select '⑤ 費用合計沒有變', case when sum(amount)::text = current_setting('migi.was', true) then '✅ ' else '🔴 ' end || to_char(sum(amount), 'FM999,999,999') || ' 元' from e;
