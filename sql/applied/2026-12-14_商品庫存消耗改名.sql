-- 2026-12-14　商品的「一份用掉」改名「庫存消耗」（只改文字，行為不變）
--
-- 為什麼：管理後台商品卡片那一區，使用者定名「庫存消耗」（跟 iCHEF 同一個叫法；「一份用掉」太口語）。
--         前端 12-14 已經改好上線（migi-admin e6f0d19），後端還有 5 句回給畫面的訊息與 1 行註解寫舊名字，
--         另外兩句資料表說明也一起改。
--
-- 改什麼：
--   ① admin_upsert_product_tx：函式內文裡的舊名字換成新名字（線上查過剛好 6 處：5 句訊息 ＋ 1 行註解）。
--      做法是撈線上全文、換字、原樣重建（CREATE OR REPLACE，簽名不變 ⇒ 授權不會掉）。
--      不是剛好 6 處就不動它，最後的驗證會講出來（代表線上版本跟查的時候不一樣了，要重新看）。
--   ② product_recipes 的兩句說明。
--
-- 不改：資料表、欄位、參數名稱（product_recipes、p_uses、bad_uses 這些代號都照舊）。
-- 可以重跑：第二次跑時舊名字已經是 0 處，① 會跳過。
--
-- ✅ 2026-12-14 使用者在 Dashboard 跑過：①～⑤ 通過（換了 6 處、1 個版本、函式裡 0 處、5 句、授權沒掉），
--    提交後另外查過線上，結果相同；全庫沒有任何函式還寫著舊名字。
-- ⚠ ⑥ 印「還有 1 句」是這份驗證自己的問題，不是漏改：下面那句新的資料表說明寫「賣一份＋用掉哪些品項」，
--    是一般的句子，剛好含那四個字。
-- 🔴 同日已用「商品庫存消耗說明改一句」把那句說明換掉，全資料庫沒有舊名字了。
--    **不要再重跑這一份** —— 它會把說明寫回下面那一句，⑥ 又變紅。

do $$
declare
  v_oid  oid  := 'public.admin_upsert_product_tx(uuid,text,text,text,text,text,boolean,integer,integer,integer,boolean,boolean,text,jsonb)'::regprocedure;
  v_def  text := pg_get_functiondef(v_oid);
  v_old  text := '一份' || '用掉';     -- 拆開寫：這份檔案自己不會被「還有沒有舊名字」的掃描掃到
  v_n    int  := (length(v_def) - length(replace(v_def, v_old, ''))) / length(v_old);
begin
  if v_n = 6 then
    execute replace(v_def, v_old, '庫存消耗');
    perform set_config('migi.rename_msg', '換了 6 處', true);
  elsif v_n = 0 then
    perform set_config('migi.rename_msg', '已經換過了，這次沒有動函式', true);
  else
    perform set_config('migi.rename_msg', '🔴 線上有 ' || v_n || ' 處（查的時候是 6 處），沒有動函式，請回報', true);
  end if;
end $$;

comment on table  public.product_recipes       is '商品的庫存消耗：賣一份用掉哪些品項（成本與毛利用；日後 POS 結帳扣庫存也讀這張）。寫入只走 admin_upsert_product_tx';
comment on column public.product_recipes.yield is '一個單位做幾份（水餃 1 包做 5 份 ⇒ 5）。賣一份消耗的量 ＝ 1 ÷ yield';

-- ───────── 驗證（單一 SELECT，提交之後 Claude 會另外查一次線上）─────────
with f as (
  select p.oid, pg_get_functiondef(p.oid) as d
    from pg_proc p
   where p.pronamespace = 'public'::regnamespace and p.proname = 'admin_upsert_product_tx'
), o as (select '一份' || '用掉' as w)
select
  coalesce(nullif(current_setting('migi.rename_msg', true), ''), '🔴 沒有訊息')                                   as "① 這次做了什麼",
  case when (select count(*) from f) = 1 then '✅ 1 個版本' else '🔴 ' || (select count(*) from f) || ' 個版本' end   as "② 存商品的函式只有一個版本",
  (select case when position(o.w in f.d) = 0 then '✅ 0 處' else '🔴 還有' end from f, o limit 1)                      as "③ 函式裡沒有舊名字",
  (select case when (length(f.d) - length(replace(f.d, '「庫存消耗」', ''))) / 6 = 5
               then '✅ 5 句' else '🔴 ' || ((length(f.d) - length(replace(f.d, '「庫存消耗」', ''))) / 6) || ' 句' end from f limit 1) as "④ 回給畫面的訊息用新名字（5 句）",
  (select case when has_function_privilege('authenticated', f.oid, 'execute') and not has_function_privilege('anon', f.oid, 'execute')
               then '✅ 登入的人叫得動、沒登入叫不動' else '🔴 授權變了' end from f limit 1)                            as "⑤ 授權沒有掉",
  (select case when count(*) = 0 then '✅ 0 句' else '🔴 還有 ' || count(*) || ' 句' end
     from pg_description d, o where d.objoid = 'public.product_recipes'::regclass and position(o.w in d.description) > 0) as "⑥ 資料表說明沒有舊名字";
