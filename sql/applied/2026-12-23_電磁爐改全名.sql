-- 兩台電磁爐改成全名「商用 4200 瓦電磁爐」（2026-12-23 使用者）
--   財產卡 S01-LV-016、S01-LV-017 的名稱，以及開店投資那兩筆付款的名稱一起改；規格照舊是「IH 爐」。
-- 只改名稱，金額、日期、折舊都不動。對不上就整份中止；重跑也會中止。
do $$
declare v_n int;
begin
  update fin_assets set name = '商用 4200 瓦電磁爐', updated_at = now()
   where deleted_at is null and code in ('S01-LV-016', 'S01-LV-017') and name = '電磁爐';
  get diagnostics v_n = row_count;
  if v_n <> 2 then raise exception '財產卡對到 % 張（應該是 2），整份不做', v_n; end if;

  update fin_entries e set note = '商用 4200 瓦電磁爐', updated_at = now()
    from fin_assets a
   where a.id = e.asset_id and a.code in ('S01-LV-016', 'S01-LV-017') and a.deleted_at is null
     and e.deleted_at is null and e.kind = 'capex' and e.note = '電磁爐';
  get diagnostics v_n = row_count;
  if v_n <> 2 then raise exception '付款對到 % 筆（應該是 2），整份不做', v_n; end if;
end $$;

-- 驗證（單一 SELECT）
select '① 兩張財產卡改成全名' as 檢查,
       case when count(*) = 2 then '✅ ' else '🔴 ' end || coalesce(string_agg(code || ' ' || name || '（' || spec || '）', '、' order by code), '') as 結果
  from fin_assets where deleted_at is null and name = '商用 4200 瓦電磁爐'
union all
select '② 兩筆付款也改了，金額沒變', case when count(*) = 2 and sum(amount) = 14785 then '✅ 7,885 ＋ 6,900' else '🔴 ' || count(*) || ' 筆' end
  from fin_entries where deleted_at is null and kind = 'capex' and note = '商用 4200 瓦電磁爐'
union all
select '③ 沒有還叫「電磁爐」的', case when (select count(*) from fin_assets where deleted_at is null and name = '電磁爐') + (select count(*) from fin_entries where deleted_at is null and note = '電磁爐') = 0 then '✅' else '🔴' end;
