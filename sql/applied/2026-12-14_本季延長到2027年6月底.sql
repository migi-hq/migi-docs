/* 本季延長到 2027/6/30（2026-12-14 使用者拍板）
   ─────────────────────────────────────────────
   原本  2026H2「2026 段位秋季賽」到 2026/12/31 ＋ 2027H1「2027 段位春季賽」2027/1/1–6/30
   改成  2026H2「2026–2027 段位賽」一路到 2027/6/30，原定的 2027H1 拿掉

   結果
   · 2027/1/1 不結算：不降段位、排名不重來、不選雀神
   · 第一位雀神（名人堂）在 2027/7/1 00:00 結算時產生
   · 下一季由排程自動建：2027H2「2027 段位秋季賽」2027/7/1–12/31（_ensure_next_seasons，不用改）

   代碼維持 2026H2：別張表用它當鑰匙，而且客人看不到；客人看到的是名稱。
   ⚠ 一定要在 2027/1/1 之前跑。過了那一刻排程已經結算，下面兩句會自己不動作（看驗證段）。
   可以重複跑。 */

-- ① 先拿掉還沒開始的 2027H1（兩季時間不能重疊，所以要先刪）
delete from public.rank_seasons rs
 where rs.code = '2027H1'
   and rs.starts_at > now()
   and not exists (select 1 from public.season_champions c     where c.org_id = rs.org_id and c.season = rs.code)
   and not exists (select 1 from public.season_start_ratings r where r.org_id = rs.org_id and r.season = rs.code);

-- ② 本季延長、改名（結束時間是「不含」的那一刻，所以寫 7/1 零點 ＝ 打到 6/30）
update public.rank_seasons rs
   set ends_at = timestamptz '2027-07-01 00:00:00+08',
       label   = '2026–2027 段位賽'
 where rs.code = '2026H2'
   and not exists (select 1 from public.season_champions c where c.org_id = rs.org_id and c.season = rs.code);

-- 驗證
with o as (select distinct org_id from public.rank_seasons),
     c as (select public.current_season_tx(o.org_id) as s from o)
select * from (
  select 1 as 序, '本季名稱與結束日' as 項目,
         case when bool_and(s->>'label' = '2026–2027 段位賽'
                        and (s->>'ends_at')::timestamptz = timestamptz '2027-07-01 00:00:00+08')
              then '✅ ' else '🔴 ' end
         || string_agg(coalesce(s->>'label','沒有賽季') || '，打到 '
              || to_char(((s->>'ends_at')::timestamptz at time zone 'Asia/Taipei') - interval '1 second', 'YYYY-MM-DD')
              || '，還有 ' || (s->>'days_left') || ' 天', '；') as 結果
    from c
  union all
  select 2, '2027/1/1 那一刻仍然是同一季（不會結算）',
         case when count(*) = 1 and min(code) = '2026H2' then '✅ ' else '🔴 ' end || coalesce(string_agg(code, '、'), '沒有賽季')
    from public.rank_seasons
   where timestamptz '2027-01-01 00:00:00+08' >= starts_at and timestamptz '2027-01-01 00:00:00+08' < ends_at
  union all
  select 3, '原定的 2027H1 已拿掉',
         case when count(*) = 0 then '✅ 沒有了' else '🔴 還在' end
    from public.rank_seasons where code = '2027H1'
  union all
  select 4, '本季還沒結算過',
         case when count(*) = 0 then '✅ 還沒有冠軍紀錄' else '🔴 已經結算了' end
    from public.season_champions where season = '2026H2'
) v order by 序;
