/* ============================================================
   跟 MAYU 大順店買的紙杯，品項改叫「MAYU 紙杯」（45 張，49,100 個）
   2026-12-23 使用者指定

   · 原本的品項「紙杯」改名「MAYU 紙杯」（預設供應商本來就是 MAYU 大順店）
   · 旺來昌那 8 張不是 MAYU 的杯子 ⇒ 另建一個「紙杯」（非庫存、預設供應商旺來昌）接過去
   · 每月費用的名稱一起改；日期、金額、數量都不動
   🔴 張數對不上 ⇒ 整份中止，什麼都不會改。重跑也會中止。
   ============================================================ */
do $$
declare
  v_org   uuid := '11111111-1111-1111-1111-111111111111';
  v_mayu  uuid := (select id from inv_suppliers where org_id = v_org and name = 'MAYU 大順店');
  v_wlc   uuid := (select id from inv_suppliers where org_id = v_org and name = '旺來昌');
  v_old   uuid := (select id from inv_items where org_id = v_org and name = '紙杯');
  v_owner uuid := (select id from staff where role = 'owner' and auth_uid is not null and deleted_at is null limit 1);
  v_new uuid; v_n int;
begin
  if v_mayu is null or v_wlc is null or v_old is null then raise exception '找不到供應商或品項「紙杯」'; end if;
  if exists (select 1 from inv_items where org_id = v_org and name = 'MAYU 紙杯') then raise exception '已經有「MAYU 紙杯」了'; end if;

  update inv_items set name = 'MAYU 紙杯', supplier_id = v_mayu, updated_at = now(), updated_by_staff_id = v_owner where id = v_old;
  insert into inv_items (org_id, name, kind, unit, cost_category, count_cycle, buy_tax, is_stock, supplier_id, created_by_staff_id, updated_by_staff_id)
  values (v_org, '紙杯', 'supply', '個', 'ops_supplies', 'weekly', 'incl', false, v_wlc, v_owner, v_owner) returning id into v_new;

  update inv_receipt_lines l set item_id = v_new
    from inv_receipts r where r.id = l.receipt_id and l.item_id = v_old and r.supplier_id = v_wlc;
  get diagnostics v_n = row_count;
  if v_n <> 8 then raise exception '旺來昌的紙杯是 % 行（應該是 8）', v_n; end if;

  update inv_receipt_lines l set note = 'MAYU 紙杯'
    from inv_receipts r where r.id = l.receipt_id and l.item_id = v_old and r.supplier_id = v_mayu;
  get diagnostics v_n = row_count;
  if v_n <> 45 then raise exception '大順店的紙杯是 % 行（應該是 45）', v_n; end if;

  update fin_entries e set note = replace(e.note, 'MAYU 大順店：紙杯 ', 'MAYU 大順店：MAYU 紙杯 '), updated_at = now(), updated_by_staff_id = v_owner
    from inv_receipts r where r.id = e.receipt_id and r.supplier_id = v_mayu and e.deleted_at is null and e.note like 'MAYU 大順店：紙杯 %';
  get diagnostics v_n = row_count;
  if v_n <> 45 then raise exception '每月費用是 % 筆（應該是 45）', v_n; end if;
end $$;

-- 驗證（單一 SELECT）
with l as (select l.*, i.name nm, s.name sup, r.total from inv_receipt_lines l join inv_items i on i.id = l.item_id join inv_receipts r on r.id = l.receipt_id join inv_suppliers s on s.id = r.supplier_id
            where i.name in ('MAYU 紙杯', '紙杯') and r.status = 'posted')
select * from (values
  (1, 'MAYU 紙杯都是大順店', (select string_agg(distinct sup, '、') || ' ' || count(*) || ' 張 ' || trim_scale(sum(qty)) || ' 個 ' || sum(amount + other) from l where nm = 'MAYU 紙杯'),
      (select count(*) = 45 and sum(qty) = 49100 and sum(amount + other) = 107030 and bool_and(sup = 'MAYU 大順店') from l where nm = 'MAYU 紙杯')),
  (2, '紙杯都是旺來昌', (select string_agg(distinct sup, '、') || ' ' || count(*) || ' 張 ' || trim_scale(sum(qty)) || ' 個 ' || sum(amount) from l where nm = '紙杯'),
      (select count(*) = 8 and sum(qty) = 650 and sum(amount) = 1897 and bool_and(sup = '旺來昌') from l where nm = '紙杯')),
  (3, '每月費用的名稱', (select note from fin_entries where note like 'MAYU 大順店：MAYU 紙杯%' and deleted_at is null order by entry_date desc limit 1),
      (select count(*) = 45 and sum(amount) = 107030 from fin_entries where note like 'MAYU 大順店：MAYU 紙杯%' and deleted_at is null)
      and not exists (select 1 from fin_entries where note like 'MAYU 大順店：紙杯%' and deleted_at is null))
) v(序, 檢查, 實際, 通過);
