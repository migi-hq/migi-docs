/* ============================================================
   開店投資：4 項 → 3 大類 11 項（跟費用同一套三層：大類 → 細項 → 會計科目）
   2026-12-04 · 使用者：「開店投資的四項還能延伸嗎？參考世界級系統、加上台灣會計項目」→ 預覽 → 「都推」
   預覽：docs/_資產/開店投資_三大類_預覽.html（https://claude.ai/artifact/TF72ijEnL9hFg4HXkDRtd5）

   會計科目照經濟部會計科目代碼表（括號是代碼，只寫在這裡的註解）；分類對照 QuickBooks 的固定資產分類
   （Leasehold Improvements／Machinery & equipment／Furniture & Fixtures）。
     固定資產     裝修工程 → 租賃權益改良（152）
                 麻將桌與營業設備、冷氣與空調、廚房與吧台設備、電腦收銀與平板 → 機（器）具及設備（144～146）
                 家具與招牌 → 生財器具
                 開店前付的訂金 → 未完工程及預付購置設備款（156）
     押金         店面押金、水電瓦斯押金 → 存出保證金（186）
     開辦與無形   開辦費 → 開辦費（177）；加盟金、授權金 → 特許權（173）
   ⚠ 要請會計師確認：冷氣（設備還是裝修）、家具（代碼表沒有獨立科目）、開辦費（查核準則第 96 條沒寫一般情況攤幾年）

   既有 4 個代碼保留（cap_fitout／cap_equipment／cap_deposit／cap_opening），只改名稱、科目、掛到大類底下；
   線上開店投資 0 筆（含已刪除），改名不影響任何已登記的資料。
   科目名稱拿掉「（資產）」「（費用）」這種後綴，跟代碼表一致（fin_accounts 改名，外鍵 on update cascade 會帶過去）。

   同一份順便：每月損益（admin_fin_pnl_tx）的大類清單只取費用的大類 —— 不然開店投資的大類會變成損益表的費用欄位。
   ============================================================ */

-- ── 1. 大類現在也可以是開店投資 ─────────────────────────
alter table public.fin_categories drop constraint if exists fin_categories_group_check;
alter table public.fin_categories add constraint fin_categories_group_check
  check (not is_group or (kind in ('expense', 'capex') and parent_code is null));

-- ── 2. 會計科目：既有的改名、補新的 ───────────────────────
update public.fin_accounts set name = '租賃權益改良' where name = '租賃權益改良（資產）';
update public.fin_accounts set name = '生財器具'     where name = '生財器具（資產）';
update public.fin_accounts set name = '存出保證金'   where name = '存出保證金（資產）';
update public.fin_accounts set name = '開辦費'       where name = '開辦費（費用）';
insert into public.fin_accounts (name, kind, sort) values
  ('機（器）具及設備',           'capex', 2015),
  ('未完工程及預付購置設備款',   'capex', 2035),
  ('特許權',                     'capex', 2050)
on conflict (name) do nothing;
update public.fin_accounts set sort = 2010 where name = '租賃權益改良';
update public.fin_accounts set sort = 2020 where name = '生財器具';
update public.fin_accounts set sort = 2060 where name = '存出保證金';
update public.fin_accounts set sort = 2040 where name = '開辦費';

-- ── 3. 三個大類 ─────────────────────────────────────────
insert into public.fin_categories (code, kind, label, sort, is_active, parent_code, is_group) values
  ('cg_fixed',   'capex', '固定資產',   3000, true, null, true),
  ('cg_deposit', 'capex', '押金',       3100, true, null, true),
  ('cg_intang',  'capex', '開辦與無形', 3200, true, null, true)
on conflict (code) do nothing;

-- ── 4. 細項：既有 4 個改名掛上大類，新增 7 個 ───────────────
update public.fin_categories set label = '裝修工程',         parent_code = 'cg_fixed',   account = '租賃權益改良',     sort = 3010 where code = 'cap_fitout';
update public.fin_categories set label = '麻將桌與營業設備', parent_code = 'cg_fixed',   account = '機（器）具及設備', sort = 3020 where code = 'cap_equipment';
update public.fin_categories set label = '店面押金',         parent_code = 'cg_deposit', account = '存出保證金',       sort = 3110 where code = 'cap_deposit';
update public.fin_categories set label = '開辦費',           parent_code = 'cg_intang',  account = '開辦費',           sort = 3210 where code = 'cap_opening';

insert into public.fin_categories (code, kind, label, sort, is_active, parent_code, is_group, account) values
  ('cap_aircon',    'capex', '冷氣與空調',       3030, true, 'cg_fixed',   false, '機（器）具及設備'),
  ('cap_kitchen',   'capex', '廚房與吧台設備',   3040, true, 'cg_fixed',   false, '機（器）具及設備'),
  ('cap_it',        'capex', '電腦、收銀與平板', 3050, true, 'cg_fixed',   false, '機（器）具及設備'),
  ('cap_furniture', 'capex', '家具與招牌',       3060, true, 'cg_fixed',   false, '生財器具'),
  ('cap_cip',       'capex', '開店前付的訂金',   3070, true, 'cg_fixed',   false, '未完工程及預付購置設備款'),
  ('cap_util_dep',  'capex', '水電、瓦斯押金',   3120, true, 'cg_deposit', false, '存出保證金'),
  ('cap_franchise', 'capex', '加盟金、授權金',   3220, true, 'cg_intang',  false, '特許權')
on conflict (code) do nothing;

-- 開店投資的細項也一定要有科目與大類
alter table public.fin_categories drop constraint if exists fin_categories_capex_item_check;
alter table public.fin_categories add constraint fin_categories_capex_item_check
  check (is_group or kind <> 'capex' or (account is not null and parent_code is not null));

-- ── 5. 每月損益的大類只取費用的 ─────────────────────────
create or replace function public.admin_fin_pnl_tx(p_store uuid)
returns jsonb
language plpgsql
stable security definer
set search_path to 'public'
as $function$
declare
  v_org uuid := public.current_org_id();
begin
  if not public.can('finance.read') then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部可以看損益');
  end if;
  if p_store is not null and not exists (select 1 from stores where id = p_store and org_id = v_org and deleted_at is null) then
    return jsonb_build_object('ok', false, 'reason', 'bad_store', 'message', '找不到這間門市');
  end if;
  return jsonb_build_object(
    'ok', true,
    'today', (now() at time zone 'Asia/Taipei')::date,
    'revenue_types', (select coalesce(jsonb_agg(jsonb_build_object('code', c.code, 'label', c.label) order by c.sort), '[]'::jsonb)
                        from fin_categories c where c.kind = 'revenue' and c.is_active),
    -- 只取費用的大類（2026-12-04 開店投資也有大類之後）
    'groups', (select coalesce(jsonb_agg(jsonb_build_object('code', c.code, 'label', c.label) order by c.sort), '[]'::jsonb)
                 from fin_categories c where c.kind = 'expense' and c.is_group and c.is_active),
    'months', public._fin_pnl_core(v_org, p_store));
end $function$;

-- ── 驗證（單一 SELECT，不 raise）────────────────────────
-- 期望：開店投資大類 3、細項 11（7 ＋ 2 ＋ 2）；科目 31 − 4 改名不變 ＋ 3 新增 = 34；
--      舊的帶後綴科目 0；費用大類仍 6；損益的大類清單只有費用的 6 個；授權還在
select
  case when (select count(*) from public.fin_categories where kind = 'capex' and is_group) = 3
        and (select count(*) from public.fin_categories where kind = 'capex' and not is_group and parent_code = 'cg_fixed') = 7
        and (select count(*) from public.fin_categories where kind = 'capex' and not is_group and parent_code = 'cg_deposit') = 2
        and (select count(*) from public.fin_categories where kind = 'capex' and not is_group and parent_code = 'cg_intang') = 2
        and (select count(*) from public.fin_categories where kind = 'capex' and not is_group and parent_code is null) = 0
       then '✅ ① 開店投資 3 大類、11 細項，每一項都掛在大類底下' else '🔴 ① 開店投資的大類或細項數量不對' end
  || E'\n' ||
  case when (select count(*) from public.fin_accounts) = 34
        and (select count(*) from public.fin_accounts where name like '%（資產）' or name like '%（費用）') = 0
        and (select count(*) from public.fin_categories c where c.kind = 'capex' and not c.is_group
              and c.account in (select name from public.fin_accounts where kind = 'capex')) = 11
       then '✅ ② 科目 34 個、沒有舊的後綴、11 個細項的科目都在清單裡' else '🔴 ② 科目對不上：' || (select count(*) from public.fin_accounts) end
  || E'\n' ||
  case when (select count(*) from public.fin_categories where kind = 'expense' and is_group) = 6
        and (select count(*) from public.fin_categories where kind = 'expense' and not is_group) = 38
       then '✅ ③ 費用沒被動到（6 大類、38 細項）' else '🔴 ③ 費用的分類數量變了' end
  || E'\n' ||
  case when pg_get_functiondef('public.admin_fin_pnl_tx(uuid)'::regprocedure) ~ 'c\.kind = ''expense'' and c\.is_group'
        and has_function_privilege('authenticated', 'public.admin_fin_pnl_tx(uuid)'::regprocedure, 'EXECUTE')
        and (select count(*) from pg_proc where pronamespace = 'public'::regnamespace and proname = 'admin_fin_pnl_tx') = 1
       then '✅ ④ 每月損益只取費用大類、授權還在、只有一個版本' else '🔴 ④ 每月損益那支不對' end
  || E'\n' ||
  case when exists (select 1 from pg_constraint where conname = 'fin_categories_capex_item_check')
        and pg_get_constraintdef((select oid from pg_constraint where conname = 'fin_categories_group_check')) ~ 'capex'
       then '✅ ⑤ 約束：開店投資可以有大類、細項一定要有科目與大類' else '🔴 ⑤ 約束不對' end
  as "驗證";
