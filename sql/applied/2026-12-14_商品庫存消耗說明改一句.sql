-- 2026-12-14　product_recipes 的資料表說明改一句（只改說明文字）
--
-- 為什麼：同日「商品庫存消耗改名」那份的驗證 ⑥ 一直印紅 —— 不是漏改，是那份寫的新說明
--         「賣一份＋用掉哪些品項」是一般句子，剛好含舊名字那四個字，掃描分不出來。
--         這裡把那句話換個講法，之後掃「還有沒有舊名字」就不會再被自己的說明觸發。
--
-- 不改：函式、資料表、欄位、授權，全部不動。
-- 可以重跑。⚠ 跑過這份之後不要再重跑「商品庫存消耗改名」那一份（它會把說明寫回去，⑥ 又變紅）。

comment on table public.product_recipes is '商品的庫存消耗：賣一份會消耗哪些品項（成本與毛利用；日後 POS 結帳扣庫存也讀這張）。寫入只走 admin_upsert_product_tx';

-- ───────── 驗證（單一 SELECT，提交之後 Claude 會另外查一次線上）─────────
with o as (select '一份' || '用掉' as w)     -- 拆開寫：這份檔案自己不會被掃到
select
  case when obj_description('public.product_recipes'::regclass, 'pg_class') like '商品的庫存消耗：賣一份會消耗哪些品項%'
       then '✅ 已換成新的說法' else '🔴 沒換到' end                                                        as "① 資料表說明",
  (select case when count(*) = 0 then '✅ 0 句' else '🔴 還有 ' || count(*) || ' 句' end
     from pg_description d, o where position(o.w in d.description) > 0)                                    as "② 全資料庫的說明沒有舊名字",
  (select case when count(*) = 0 then '✅ 0 支' else '🔴 還有 ' || count(*) || ' 支' end
     from pg_proc p, o
    where p.pronamespace = 'public'::regnamespace and p.prokind = 'f'
      and position(o.w in pg_get_functiondef(p.oid)) > 0)                                                  as "③ 全資料庫的函式沒有舊名字";
