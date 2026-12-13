/* ============================================================
   還原歷史進貨・第三批：馬芬厚片 28 次 1,860 片，共 36,005（其中運費 960）
   來源：使用者給的 LINE 對話與逐筆口味（27 次），另外 1 次跟同行買。口味寫在進貨單的備註。
   做法跟前兩批一樣：is_history = true，不動庫存、不算開始用進貨單的日期；舊的「厚片」標成刪除，換成進貨單記的那一筆。

   · 用馬芬官網菜單價逐筆驗算：21 次完全對上；5 次差剛好一組 5 片 ⇒ 片數照金額，備註寫明叫幾片
   · 運費記在「其他」（每月費用照舊一筆，含運費），片的單價不含運費
   · 三筆改成實際取貨那天：05/20 → 05/19、07/29 → 07/28、09/04 → 08/31（1,570 從 9 月移到 8 月）
   · 2024/09/10 跟同行買的，不掛供應商
   · 厚片這個品項還沒有進貨單價 ⇒ 帶最後一次的平均（1,750 ÷ 85）

   🔴 舊費用的日期或金額對不上 ⇒ 整份中止，什麼都不會改。重跑也會中止。
   ============================================================ */
do $$
declare
  v_store uuid := '22222222-2222-2222-2222-222222222222';   -- MAYU 高雄自由店
  v_org   uuid := (select org_id from stores where id = v_store);
  v_code  text := (select code from stores where id = v_store);
  v_mf    uuid := (select id from inv_suppliers where name = '馬芬厚片');
  v_item  uuid := (select id from inv_items where name = '厚片' and unit = '片');
  v_owner uuid := (select id from staff where role = 'owner' and auth_uid is not null and deleted_at is null limit 1);
  v_old uuid; v_id uuid; v_no text; v_entry uuid; n record; v_peer boolean;
begin
  if v_mf is null or v_item is null then raise exception '找不到馬芬厚片或厚片這個品項'; end if;
  for n in select * from (values
  ('2024-08-23', '2024-08-23', 40, 940, 260, '藍莓、草莓、花生大王、巧克力、爆漿奶油、芝麻花生、奶酥、曼特寧咖啡 各 5'),
  ('2024-08-29', '2024-08-29', 20, 600, 260, '巧克力 20'),
  ('2024-09-06', '2024-09-06', 30, 770, 260, '巧克力 30'),
  ('2024-09-10', '2024-09-10', 40, 640, 0, '跟同行買的馬芬厚片'),
  ('2024-09-27', '2024-09-27', 130, 2300, 90, '巧克力 40；奶酥、爆漿奶油 各 30；花生大王、芝麻花生 各 15'),
  ('2024-12-05', '2024-12-05', 130, 2300, 90, '巧克力 55；奶酥 35；爆漿奶油 30；花生大王、草莓 各 5'),
  ('2025-01-17', '2025-01-17', 40, 680, 0, '巧克力 40'),
  ('2025-02-10', '2025-02-10', 80, 1360, 0, '巧克力 40；奶酥、爆漿奶油 各 15；花生大王、芝麻花生 各 5'),
  ('2025-03-10', '2025-03-10', 65, 1105, 0, '巧克力 40；奶酥 15；花生大王、芝麻花生 各 5'),
  ('2025-04-21', '2025-04-21', 65, 1105, 0, '巧克力 40；奶酥 15；花生大王、芝麻花生 各 5'),
  ('2025-05-27', '2025-05-27', 80, 1360, 0, '巧克力 40；奶酥、爆漿奶油 各 15；花生大王、芝麻花生 各 5'),
  ('2025-07-03', '2025-07-03', 75, 1290, 0, '巧克力 40；奶酥、爆漿奶油 各 15；花生大王、芝麻花生 各 5（叫 80 片，照金額是 75 片）'),
  ('2025-08-01', '2025-08-01', 80, 1360, 0, '巧克力 40；奶酥 15；花生大王、芝麻花生、藍莓、草莓、曼特寧咖啡 各 5'),
  ('2025-09-17', '2025-09-17', 70, 1460, 0, '萬丹紅豆、甲仙芋頭、太妃糖、蔥花培根、起士火腿、茄汁披薩、曼特寧咖啡、爆漿奶油、奶酥、花生大王、玉米焗烤、濃郁蒜香、南瓜、鮪魚洋蔥、起士肉鬆 各 5（叫 75 片，照金額是 70 片）'),
  ('2025-10-09', '2025-10-09', 45, 880, 0, '太妃糖、起士火腿、茄汁披薩、曼特寧咖啡、爆漿奶油、奶酥、玉米焗烤、濃郁蒜香、巧克力 各 5'),
  ('2025-10-30', '2025-10-30', 55, 1090, 0, '巧克力 10；太妃糖、起士火腿、茄汁披薩、曼特寧咖啡、爆漿奶油、奶酥、玉米焗烤、鮪魚洋蔥、起士肉鬆、萬丹紅豆 各 5（叫 60 片，照金額是 55 片）'),
  ('2025-11-17', '2025-11-17', 60, 1220, 0, '巧克力 15；起士火腿、茄汁披薩、爆漿奶油、玉米焗烤、鮪魚洋蔥、起士肉鬆、濃郁蒜香、蔥花培根、奶酥 各 5'),
  ('2025-12-09', '2025-12-09', 80, 1555, 0, '巧克力 15；起士火腿、甲仙芋頭、奶酥、玉米焗烤、爆漿奶油、起士肉鬆、濃郁蒜香、蔥花培根、南瓜、芝麻花生、萬丹紅豆、太妃糖 各 5（叫 75 片，照金額是 80 片）'),
  ('2026-01-09', '2026-01-09', 40, 820, 0, '起士火腿、奶酥、玉米焗烤、巧克力、爆漿奶油、起士肉鬆、太妃糖、茄汁披薩、鮪魚洋蔥 各 5（叫 45 片，照金額是 40 片）'),
  ('2026-03-05', '2026-03-05', 50, 980, 0, '巧克力 20；起士火腿、奶酥、爆漿奶油、蔥花培根、濃郁蒜香、鮪魚洋蔥 各 5'),
  ('2026-03-27', '2026-03-27', 75, 1565, 0, '巧克力 15；爆漿奶油 10；起士火腿、奶酥、玉米焗烤、起士肉鬆、茄汁披薩、蔥花培根、芝麻花生、萬丹紅豆、鮪魚洋蔥、濃郁蒜香 各 5'),
  ('2026-04-27', '2026-04-27', 60, 1255, 0, '巧克力 15；起士火腿、奶酥、玉米焗烤、起士肉鬆、茄汁披薩、爆漿奶油、芝麻花生、鮪魚洋蔥、濃郁蒜香 各 5'),
  ('2026-05-19', '2026-05-20', 85, 1785, 0, '巧克力 15；濃郁蒜香 10；起士火腿、奶酥、玉米焗烤、起士肉鬆、茄汁披薩、爆漿奶油、芝麻花生、鮪魚洋蔥、蔥花培根、甲仙芋頭、曼特寧咖啡、太妃糖 各 5'),
  ('2026-06-24', '2026-06-24', 70, 1485, 0, '巧克力 20；濃郁蒜香 10；起士火腿、奶酥、玉米焗烤、起士肉鬆、茄汁披薩、爆漿奶油、鮪魚洋蔥、蔥花培根 各 5'),
  ('2026-07-28', '2026-07-29', 70, 1435, 0, '巧克力 20；起士火腿、奶酥、玉米焗烤、起士肉鬆、茄汁披薩、爆漿奶油、鮪魚洋蔥、蔥花培根、曼特寧咖啡、芝麻花生 各 5'),
  ('2026-08-31', '2026-09-04', 75, 1570, 0, '巧克力 20；起士火腿、奶酥、玉米焗烤、起士肉鬆、茄汁披薩、爆漿奶油、鮪魚洋蔥、蔥花培根、萬丹紅豆、甲仙芋頭、太妃糖 各 5'),
  ('2026-10-01', '2026-10-01', 65, 1345, 0, '巧克力 25；起士火腿、奶酥、玉米焗烤、起士肉鬆、茄汁披薩、爆漿奶油、鮪魚洋蔥、蔥花培根 各 5'),
  ('2026-10-27', '2026-10-27', 85, 1750, 0, '巧克力 25；起士火腿、奶酥、玉米焗烤、起士肉鬆、茄汁披薩、爆漿奶油、鮪魚洋蔥、蔥花培根、萬丹紅豆、甲仙芋頭、太妃糖、曼特寧咖啡 各 5')
  ) v(d, old_d, q, a, ship, note) loop
    v_peer := n.d = '2024-09-10';
    -- 一筆換一筆：同一天、同金額的舊費用要剛好找得到
    update fin_entries set deleted_at = now(), updated_at = now(), updated_by_staff_id = v_owner
     where id = (select id from fin_entries where store_id = v_store and kind = 'expense' and source = 'import' and deleted_at is null
                                              and note = '厚片' and entry_date = n.old_d::date and amount = n.a limit 1)
    returning id into v_old;
    if v_old is null then raise exception '% 的厚片 % 元在每月費用裡找不到', n.old_d, n.a; end if;
    select 'PR-' || v_code || '-' || to_char(n.d::date, 'YYMMDD') || '-' || lpad((count(*) + 1)::text, 4, '0') into v_no
      from inv_receipts where doc_no like 'PR-' || v_code || '-' || to_char(n.d::date, 'YYMMDD') || '-%';
    insert into inv_receipts (org_id, store_id, doc_no, supplier_id, received_on, note, total, other, tax_mode, tax, is_history, created_by_staff_id)
    values (v_org, v_store, v_no, case when not v_peer then v_mf end, n.d::date, n.note, n.a, n.ship, 'exempt', 0, true, v_owner)
    returning id into v_id;
    insert into fin_entries (org_id, store_id, entry_date, kind, category_code, amount, note, source, receipt_id, voucher, created_by_staff_id, updated_by_staff_id)
    values (v_org, v_store, n.d::date, 'expense', 'cogs_food', n.a, case when v_peer then '厚片（跟同行買）' else '馬芬厚片：厚片' end, 'receipt', v_id, 'none', v_owner, v_owner)
    returning id into v_entry;
    insert into inv_receipt_lines (org_id, receipt_id, line_no, kind, item_id, qty, amount, other, category_code, fin_entry_id)
    values (v_org, v_id, 1, 'item', v_item, n.q, n.a - n.ship, n.ship, 'cogs_food', v_entry);
  end loop;
  if exists (select 1 from fin_entries where store_id = v_store and source = 'import' and deleted_at is null and note = '厚片') then
    raise exception '還有沒換到的舊費用';
  end if;
  update inv_items set buy_price = round(1750 / 85.0, 6), buy_tax = 'exempt' where id = v_item and buy_price is null;
end $$;

with l as (select l.*, r.total, r.other as ship, r.received_on, r.supplier_id, r.note as rnote, r.pay_later
             from inv_receipt_lines l join inv_receipts r on r.id = l.receipt_id
            where r.is_history and l.item_id = (select id from inv_items where name = '厚片' and unit = '片')),
     e as (select * from fin_entries where receipt_id in (select receipt_id from l) and deleted_at is null)
select * from (values
  (1, '張數、片數、金額', (select count(*) || ' 張 ' || trim_scale(sum(qty)) || ' 片 ' || sum(total) || '（運費 ' || sum(ship) || '）' from l), (select count(*) = 28 and sum(qty) = 1860 and sum(total) = 36005 and sum(ship) = 960 from l)),
  (2, '一片多少（最低～最高，不含運費）', (select round(min(amount / qty), 2) || '～' || round(max(amount / qty), 2) from l), (select min(amount / qty) = 16 and max(amount / qty) <= 22 from l)),
  (3, '跟同行買的那一張沒有掛供應商', (select string_agg(received_on || ' ' || trim_scale(qty) || ' 片 ' || total, '、') from l where supplier_id is null), (select count(*) = 1 and min(total) = 640 and min(qty) = 40 from l where supplier_id is null)),
  (4, '每張單＝每月費用，舊的都換掉了', (select count(*) || ' 筆舊的還在' from fin_entries where source = 'import' and note = '厚片' and deleted_at is null),
      (select count(*) = 28 and sum(amount) = 36005 from e) and not exists (select 1 from l left join e on e.receipt_id = l.receipt_id where e.amount is distinct from l.total or e.entry_date <> l.received_on or l.amount + l.other <> l.total)
      and not exists (select 1 from fin_entries where source = 'import' and note = '厚片' and deleted_at is null)),
  (5, '庫存沒被動到、沒有混進應付', (select count(*) || ' 筆異動' from inv_moves where ref_id in (select receipt_id from l)), not exists (select 1 from inv_moves where ref_id in (select receipt_id from l)) and not exists (select 1 from l where pay_later)),
  (6, '厚片的進貨單價', (select trim_scale(round(buy_price, 2))::text from inv_items where name = '厚片' and unit = '片'), (select round(buy_price, 2) = 20.59 from inv_items where name = '厚片' and unit = '片'))
) v(序, 檢查, 實際, 通過);
