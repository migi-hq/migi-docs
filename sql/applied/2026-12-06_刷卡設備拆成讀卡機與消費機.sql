/* ============================================================
   刷卡設備拆成讀卡機與消費機（2026-12-06）
   使用者：「S01-LV-027 是原本讀卡機壞掉買新的」「S01-LV-011 有分讀卡機跟消費機」

   現況：S01-LV-011「會員卡刷卡設備」一套 ＝ 2024/06/24 一張單據 8,835（讀卡機＋消費機，啟點）
         S01-LV-027「讀卡機」＝ 2024/08/12 2,261，汰換故障的原讀卡機
   改成（使用者選：讀卡機以汰換價 2,261 推估，剩下算消費機）：
     S01-LV-011 → 「會員卡消費機」1 台，付款 6,574（原單據金額改小、名稱寫明拆分）
     S01-LV-030 🆕「會員卡讀卡機」1 台，付款 2,261（從原單據拆出的新一筆），
                已報廢、報廢日 2024/08/12（＝換新那台的購買日，最站得住的證據）
     S01-LV-027 → 名稱「會員卡讀卡機」，規格寫明它汰換的是 S01-LV-030

   ⚠ 兩台都是低價值資產（費用化列管）：付款那個月一次算費用 ⇒ 2024 年 6 月的費用總數不變（6,574 ＋ 2,261 ＝ 8,835）
   ⚠ 拆出來的那一筆照原本的來源（import）記，日期、門市、細項跟原單據一樣
   可重複跑：S01-LV-030 已經存在就整份不動
   ============================================================ */

do $$
declare
  v_old   fin_assets%rowtype;
  v_new   uuid;
  v_e     fin_entries%rowtype;
begin
  if exists (select 1 from fin_assets where code = 'S01-LV-030' and deleted_at is null) then
    return;
  end if;
  select * into v_old from fin_assets where code = 'S01-LV-011' and deleted_at is null;
  select * into v_e   from fin_entries where id = '53b43a5f-72c1-4f7a-a02a-6d6a27790a46' and deleted_at is null;
  if v_old.id is null or v_e.id is null or v_e.amount <> 8835 or v_e.asset_id is distinct from v_old.id then
    return;   -- 狀態跟預期不一樣就不動，驗證段會紅
  end if;

  -- ① 原讀卡機：新的一張財產卡（已報廢）
  insert into fin_assets (org_id, store_id, code, name, spec, qty, unit, account, treatment, acquired_on, in_service_on, useful_years,
                          status, disposed_on, disposal_note, place_store_id, place_id, location)
  values (v_old.org_id, v_old.store_id, 'S01-LV-030', '會員卡讀卡機',
          '啟點；原與消費機同一張單據（2024/06/24 整套 8,835），成本以汰換價 2,261 推估拆出',
          1, '台', v_old.account, v_old.treatment, v_old.acquired_on, v_old.in_service_on, v_old.useful_years,
          'disposed', date '2024-08-12', '故障，2024/08/12 由 S01-LV-027 汰換（實際故障日不確定，以換新那台的購買日記）',
          v_old.place_store_id, v_old.place_id, v_old.location)
  returning id into v_new;

  -- ② 單據拆成兩筆：原那筆留給消費機，拆出 2,261 給讀卡機
  update fin_entries
     set amount = 6574, note = '會員卡消費機（啟點）（與讀卡機同一張單據 8,835，讀卡機以汰換價 2,261 推估拆出）', updated_at = now()
   where id = v_e.id;
  insert into fin_entries (org_id, store_id, entry_date, kind, category_code, amount, note, source, asset_id, is_fixed)
  values (v_e.org_id, v_e.store_id, v_e.entry_date, v_e.kind, v_e.category_code, 2261,
          '會員卡讀卡機（啟點）（與消費機同一張單據 8,835，以汰換價 2,261 推估拆出）', v_e.source, v_new, false);

  -- ③ 兩張舊卡改名與規格
  update fin_assets
     set name = '會員卡消費機', unit = '台',
         spec = '啟點；原與讀卡機同一張單據（2024/06/24 整套 8,835），讀卡機以汰換價 2,261 推估拆出（S01-LV-030）',
         updated_at = now()
   where id = v_old.id;
  update fin_assets
     set name = '會員卡讀卡機', spec = '啟點；汰換故障的原讀卡機（S01-LV-030）', updated_at = now()
   where code = 'S01-LV-027' and deleted_at is null;
end $$;


-- ── 驗證（單一 SELECT）──
select case
  when (select count(*) from fin_assets where code = 'S01-LV-030' and deleted_at is null
          and name = '會員卡讀卡機' and status = 'disposed' and disposed_on = date '2024-08-12') = 1
   and (select coalesce(sum(e.amount), 0) from fin_entries e join fin_assets a on a.id = e.asset_id
         where a.code = 'S01-LV-030' and e.deleted_at is null) = 2261
   and (select coalesce(sum(e.amount), 0) from fin_entries e join fin_assets a on a.id = e.asset_id
         where a.code = 'S01-LV-011' and e.deleted_at is null) = 6574
   and (select name from fin_assets where code = 'S01-LV-011' and deleted_at is null) = '會員卡消費機'
   and (select name from fin_assets where code = 'S01-LV-027' and deleted_at is null) = '會員卡讀卡機'
   and (select sum(amount) from fin_entries where deleted_at is null and entry_date = date '2024-06-24'
          and note ~ '會員卡(讀卡機|消費機)（啟點）（與') = 8835
  then '✅ 拆好了：消費機 S01-LV-011 6,574、原讀卡機 S01-LV-030 2,261（2024/08/12 已報廢）、新讀卡機 S01-LV-027；單據合計仍是 8,835'
  else '🔴 跟預期不一樣：S01-LV-030 '
       || coalesce((select status || '／' || coalesce(disposed_on::text, '沒日期') from fin_assets where code = 'S01-LV-030' and deleted_at is null), '不存在')
       || '、S01-LV-011 付款合計 '
       || coalesce((select sum(e.amount)::text from fin_entries e join fin_assets a on a.id = e.asset_id where a.code = 'S01-LV-011' and e.deleted_at is null), '0')
end as "驗證";
