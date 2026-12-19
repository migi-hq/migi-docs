-- ============================================================
-- 總部記帳單位（2026-12-19 使用者：「我要把 MIGI 總部也加進來，總部有一些支出」）
--
-- 使用者拍板：
--   · 總部的費用不分攤到門市 —— 門市損益、回本只看門市自己（連鎖餐飲的「四牆損益」）
--   · 算總部的：系統開發與維護、雲端與網域訂閱、商標與法務、官網、總部人員的薪資；已經記在自由店的不搬
--   · 日後收加盟店的月費是總部的營收 ⇒ 先留一個營收類別「權利金收入」
--
-- 做法：門市清單加一列「MIGI 總部」（store_type = '總部'、is_virtual = true、is_active = false）
--   跟好友練習賽那一列一樣，POS、會員 App、配桌都看不到；只有記錢的地方認得它：
--   ① 每月費用登記、財產清冊、每月損益可以選總部（前端用 finStores()）
--   ② 每月損益選「全部」＝ 全公司：門市＋總部（_fin_pnl_core 的門市範圍加上總部）
--   ③ 財產可以記在總部（admin_fin_assets_tx／asset_save／asset_move 的門市檢查加上總部）
--   ④ 訂閱與月費選「記在總部」的（store_id 是 null）扣款時記進總部的每月費用（_sub_post）
--      在此之前那種訂閱只留在訂閱頁、不進任何損益
--   ⑤ 每月損益選總部時，沒有營收的月份記 0（src = 'hq'），不顯示「還沒補」
--
-- 改既有函式的方法：撈線上全文 → 換掉指定的那一段 → 換的次數不對就整份回滾（同 kind → revenue_type 那批的 guard）
-- ============================================================

-- 1. 門市類型多一個「總部」
alter table public.stores drop constraint stores_store_type_chk;
alter table public.stores add constraint stores_store_type_chk
  check (store_type is null or store_type = any (array['直營', '加盟', '系統授權', '自家場', '總部']));

-- 2. 每個機構一列總部（掛在總部法人底下）
insert into public.stores (org_id, name, code, store_type, is_virtual, is_active, is_test, entity_id, photos, note)
select o.id, 'MIGI 總部', 'HQ', '總部', true, false, false,
       (select le.id from legal_entities le where le.org_id = o.id and le.kind = 'hq' order by le.created_at limit 1),
       '[]'::jsonb, '系統建立，請勿刪除：總部的費用、財產記在這裡；POS 與會員 App 看不到'
  from orgs o
 where exists (select 1 from stores s where s.org_id = o.id and s.deleted_at is null and not s.is_virtual)
   and not exists (select 1 from stores s where s.org_id = o.id and s.store_type = '總部' and s.deleted_at is null);

-- 3. 找總部那一列（只有後端用）
create or replace function public._hq_store(p_org uuid)
returns uuid
language sql
stable security definer
set search_path to 'public'
as $$
  select id from stores where org_id = p_org and store_type = '總部' and deleted_at is null order by created_at limit 1
$$;
revoke execute on function public._hq_store(uuid) from public;
revoke execute on function public._hq_store(uuid) from anon, authenticated;

-- 4. 營收類別：權利金收入（留給日後收加盟店的月費；只有總部能選，前端過濾）
insert into public.fin_categories (code, kind, label, sort, is_active, is_group, account, description)
values ('royalty_in', 'revenue', '權利金收入', 45, true, false, '營業收入', '加盟店付給總部的加盟月費、授權金。只有總部用')
on conflict (code) do nothing;

-- 5. 既有函式：門市範圍加上總部；訂閱記在總部的扣款進總部
do $$
declare
  r record; v_def text; v_new text; v_n int;
begin
  for r in select * from (values
      ('public._fin_pnl_core(uuid,uuid)',         'not coalesce(s.is_virtual, false)', '(not coalesce(s.is_virtual, false) or s.store_type = ''總部'')', 1),
      ('public.admin_fin_assets_tx(uuid)',        'not coalesce(s.is_virtual, false)', '(not coalesce(s.is_virtual, false) or s.store_type = ''總部'')', 1),
      ('public._sub_post(date)',                  's.store_id',                        'coalesce(s.store_id, public._hq_store(s.org_id))', 2)
    ) t(fn, old, new, cnt)
  loop
    v_def := pg_get_functiondef(r.fn::regprocedure);
    v_n := (length(v_def) - length(replace(v_def, r.old, ''))) / length(r.old);
    if v_n <> r.cnt then raise exception '% 預期換 % 處，實際找到 % 處', r.fn, r.cnt, v_n; end if;
    v_new := replace(v_def, r.old, r.new);
    execute v_new;
  end loop;

  -- 財產存檔與移轉的簽名比較長，用名字找（各只有一個版本）
  for r in select * from (values
      ('admin_fin_asset_save_tx', 2),
      ('admin_fin_asset_move_tx', 1)
    ) t(fn, cnt)
  loop
    select pg_get_functiondef(p.oid) into v_def from pg_proc p
     where p.pronamespace = 'public'::regnamespace and p.proname = r.fn;
    v_n := (length(v_def) - length(replace(v_def, 'not coalesce(s.is_virtual, false)', ''))) / length('not coalesce(s.is_virtual, false)');
    if v_n <> r.cnt then raise exception '% 預期換 % 處，實際找到 % 處', r.fn, r.cnt, v_n; end if;
    execute replace(v_def, 'not coalesce(s.is_virtual, false)', '(not coalesce(s.is_virtual, false) or s.store_type = ''總部'')');
  end loop;
end $$;

-- 6. 每月損益：多回 hq；選總部時沒有營收的月份記 0（src = 'hq'），不算「還沒補」
create or replace function public.admin_fin_pnl_tx(p_store uuid)
returns jsonb
language plpgsql
stable security definer
set search_path to 'public'
as $$
declare
  v_org uuid := public.current_org_id();
  v_hq boolean := false;
  v_months jsonb;
begin
  if not public.can('finance.read') then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部可以看損益');
  end if;
  if p_store is not null and not exists (select 1 from stores where id = p_store and org_id = v_org and deleted_at is null) then
    return jsonb_build_object('ok', false, 'reason', 'bad_store', 'message', '找不到這間門市');
  end if;
  v_hq := p_store is not null and exists (select 1 from stores where id = p_store and store_type = '總部');
  v_months := public._fin_pnl_core(v_org, p_store);
  if v_hq then
    select coalesce(jsonb_agg(case when x->>'src' = 'miss' then x || jsonb_build_object('src', 'hq', 'rev_total', 0) else x end
                              order by x->>'month'), '[]'::jsonb)
      into v_months from jsonb_array_elements(v_months) x;
  end if;
  return jsonb_build_object(
    'ok', true,
    'today', (now() at time zone 'Asia/Taipei')::date,
    'hq', v_hq,
    'revenue_types', (select coalesce(jsonb_agg(jsonb_build_object('code', c.code, 'label', c.label) order by c.sort), '[]'::jsonb)
                        from fin_categories c where c.kind = 'revenue' and c.is_active),
    -- 只取費用的大類（2026-12-04 開店投資也有大類之後）＋ 資產清冊算出來的「折舊與攤提」（代碼 dep，不在分類表裡）
    'groups', (select coalesce(jsonb_agg(jsonb_build_object('code', c.code, 'label', c.label) order by c.sort), '[]'::jsonb)
                 from fin_categories c where c.kind = 'expense' and c.is_group and c.is_active)
              || jsonb_build_array(jsonb_build_object('code', 'dep', 'label', '折舊與攤提')),
    'months', v_months);
end $$;

-- ── 驗證（單一 SELECT）──
with hq as (select s.* from stores s where s.store_type = '總部' and s.deleted_at is null)
select
  (select count(*) = 1 and bool_and(is_virtual and not is_active and code = 'HQ' and entity_id is not null) from hq) as "① 總部一列、虛擬、停用、掛總部法人",
  (select public._hq_store(org_id) = id from hq) as "② 找得到總部",
  (select is_active and kind = 'revenue' from fin_categories where code = 'royalty_in') as "③ 權利金收入",
  (select count(*) = 4 from pg_proc p where p.pronamespace = 'public'::regnamespace
     and p.proname in ('_fin_pnl_core', 'admin_fin_assets_tx', 'admin_fin_asset_save_tx', 'admin_fin_asset_move_tx')
     and pg_get_functiondef(p.oid) like '%or s.store_type = ''總部''%') as "④ 四支門市範圍含總部",
  (select pg_get_functiondef('public._sub_post(date)'::regprocedure) like '%coalesce(s.store_id, public._hq_store(s.org_id))%') as "⑤ 記在總部的訂閱進總部",
  (select pg_get_functiondef('public.admin_fin_pnl_tx(uuid)'::regprocedure) like '%''hq'', v_hq%'
      and exists (select 1 from pg_proc pr, aclexplode(pr.proacl) a where pr.oid = 'public.admin_fin_pnl_tx(uuid)'::regprocedure
                   and a.grantee = 'authenticated'::regrole::oid and a.privilege_type = 'EXECUTE')) as "⑥ 每月損益回傳 hq、前端照樣叫得到",
  (select jsonb_typeof(public._fin_pnl_core(hq.org_id, hq.id)) = 'array' from hq) as "⑦ 總部的損益算得出來";
