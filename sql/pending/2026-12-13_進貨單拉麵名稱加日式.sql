/* 2026/09/11 紅家那張進貨單：「味噌拉麵」「豚骨拉麵」前面加「日式」，跟商品管理同名（2026-12-13 使用者）。
   進貨單明細與它自動記的每月費用一起改；已經有「日式」的不會再加一次。 */
update public.inv_receipt_lines set note = '日式' || note
 where item_id is null and note ~ '^(味噌|豚骨)拉麵';
update public.fin_entries set note = regexp_replace(note, '(^|[^式])(味噌拉麵|豚骨拉麵)', '\1日式\2', 'g'), updated_at = now()
 where source = 'receipt' and deleted_at is null and note ~ '(^|[^式])(味噌|豚骨)拉麵';

select * from (values
  (1, '進貨單明細', (select string_agg(l.note, '、' order by l.line_no) from public.inv_receipt_lines l where l.note ~ '拉麵'),
      (select count(*) = 2 and bool_and(note like '日式%' and note not like '日式日式%') from public.inv_receipt_lines where note ~ '拉麵')),
  (2, '每月費用', (select string_agg(note, '／') from public.fin_entries where note ~ '拉麵' and deleted_at is null),
      (select count(*) = 1 and bool_and(note ~ '日式味噌拉麵' and note ~ '日式豚骨拉麵' and note !~ '日式日式') from public.fin_entries where note ~ '拉麵' and deleted_at is null))
) v(序, 檢查, 實際, 通過);
