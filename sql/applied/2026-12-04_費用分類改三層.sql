/* ============================================================
   費用分類改三層：大類 → 細項 → 會計科目（＋ 固定／變動）
   2026-12-04 · 使用者：「我要一次到尾，費用分類也要細分，參考世界級企業」→ 看完建議「先上線」

   ── 為什麼這樣分（對照商品：大分類 → 子分類 → 營收類別 ＋ 開關）──────────
   大類     6 個，照美國餐廳協會統一會計制度（USAR）的損益表順序：
            銷貨成本 → 人事 → 營運 → 行銷 → 場地 → 管理
            （銷貨成本＋人事 ＝ 主要成本；場地是固定、短期改不了的那一段）
   細項     38 個，登記時選這一層（每月費用登記先點大類再點細項）
   會計科目  寫在細項上，系統帶、不逐筆改（同 QuickBooks 每個科目對一個報稅行次）。
            🔴 目前是照營所稅申報書的費用科目排的**草稿**，要請會計師確認；之後改這一欄就好，不用改程式
   固定／變動 損益兩平要用（提案「損益兩平自動算」）
   規則：一個細項只對一個會計科目；會跨兩個科目的就拆成兩個細項。

   ── 換掉 12-03 那 8 類 ─────────────────────────────────
   2026-12-04 查過：舊的 8 個費用類別一筆登記都沒用過 ⇒ 直接刪掉換新的，不用搬資料。
   （下面仍然寫成「有人用就只停用、沒人用才刪」，重跑也安全）
   開店投資 4 類保留，補上會計科目（資產或費用）。
   🔜 第七個大類「折舊與攤提」不手登，之後由開店投資的金額與年數算，放進每月損益（這一份不建）。

   ── 變動 ─────────────────────────────────────────────
   fin_categories 加 parent_code（細項 → 大類）、is_group（大類）、account（會計科目，草稿）、cost_behavior（fixed／variable）
   admin_fin_month_tx      categories 多回 parent／group／account／behavior（只改那一段，其餘照 12-04 上一份）
   admin_fin_save_entry_tx 不能登記在大類上（只能選細項）；簽名不變，create or replace 不會丟授權
   _fin_pending            提醒改成「同細項就算對上」（不再比備註）
   ============================================================ */

-- ── ① 欄位 ───────────────────────────────────────────
alter table public.fin_categories add column if not exists parent_code   text references public.fin_categories(code);
alter table public.fin_categories add column if not exists is_group      boolean not null default false;
alter table public.fin_categories add column if not exists account       text;
alter table public.fin_categories add column if not exists cost_behavior text;

do $$
begin
  if not exists (select 1 from pg_constraint where conname = 'fin_categories_behavior_check') then
    alter table public.fin_categories add constraint fin_categories_behavior_check
      check (cost_behavior is null or cost_behavior in ('fixed', 'variable'));
  end if;
  -- 大類只有費用有，而且自己不掛在別的大類底下
  if not exists (select 1 from pg_constraint where conname = 'fin_categories_group_check') then
    alter table public.fin_categories add constraint fin_categories_group_check
      check (not is_group or (kind = 'expense' and parent_code is null));
  end if;
end $$;

comment on column public.fin_categories.parent_code   is '細項掛在哪個大類底下（費用才有）。大類自己是 null。';
comment on column public.fin_categories.is_group      is '大類：只用來分組與看損益，不能直接登記在上面。';
comment on column public.fin_categories.account       is '會計科目（照營所稅申報書的費用科目；開店投資是資產科目）。🔴 2026-12-04 是草稿，要請會計師確認。一個細項只對一個科目。';
comment on column public.fin_categories.cost_behavior is '固定 fixed／變動 variable，損益兩平用。';

-- ── ② 大類 6 個 ─────────────────────────────────────
insert into public.fin_categories (code, kind, label, sort, is_group) values
  ('grp_cogs',  'expense', '銷貨成本', 1000, true),
  ('grp_labor', 'expense', '人事',     2000, true),
  ('grp_ops',   'expense', '營運',     3000, true),
  ('grp_mkt',   'expense', '行銷',     4000, true),
  ('grp_occ',   'expense', '場地',     5000, true),
  ('grp_adm',   'expense', '管理',     6000, true)
on conflict (code) do update set label = excluded.label, sort = excluded.sort, is_group = true, is_active = true;

-- ── ③ 細項 38 個 ────────────────────────────────────
insert into public.fin_categories (code, kind, label, sort, parent_code, account, cost_behavior) values
  -- 銷貨成本
  ('cogs_drink',    'expense', '飲料進貨',         1010, 'grp_cogs', '進貨（銷貨成本）', 'variable'),
  ('cogs_food',     'expense', '餐點與甜點進貨',   1020, 'grp_cogs', '進貨（銷貨成本）', 'variable'),
  ('cogs_snack',    'expense', '零嘴進貨',         1030, 'grp_cogs', '進貨（銷貨成本）', 'variable'),
  ('cogs_merch',    'expense', '周邊商品進貨',     1040, 'grp_cogs', '進貨（銷貨成本）', 'variable'),
  -- 人事
  ('pay_salary',    'expense', '正職薪資',         2010, 'grp_labor', '薪資支出', 'fixed'),
  ('pay_hourly',    'expense', '兼職時薪',         2020, 'grp_labor', '薪資支出', 'variable'),
  ('pay_bonus',     'expense', '獎金',             2030, 'grp_labor', '薪資支出', 'variable'),
  ('pay_insurance', 'expense', '勞健保（公司負擔）', 2040, 'grp_labor', '保險費', 'fixed'),
  ('pay_pension',   'expense', '勞退提撥',         2050, 'grp_labor', '退休金', 'fixed'),
  ('pay_meal',      'expense', '員工伙食',         2060, 'grp_labor', '伙食費', 'fixed'),
  ('pay_welfare',   'expense', '員工福利',         2070, 'grp_labor', '職工福利', 'fixed'),
  ('pay_training',  'expense', '教育訓練',         2080, 'grp_labor', '訓練費', 'fixed'),
  -- 營運
  ('ops_power',     'expense', '電費',             3010, 'grp_ops', '水電瓦斯費', 'variable'),
  ('ops_water_gas', 'expense', '水費與瓦斯',       3020, 'grp_ops', '水電瓦斯費', 'variable'),
  ('ops_net',       'expense', '網路與電話',       3030, 'grp_ops', '郵電費', 'fixed'),
  ('ops_sms',       'expense', '簡訊與推播',       3040, 'grp_ops', '郵電費', 'variable'),
  ('ops_card_fee',  'expense', '刷卡與行動支付手續費', 3050, 'grp_ops', '其他費用', 'variable'),
  ('ops_software',  'expense', '系統與軟體月費',   3060, 'grp_ops', '其他費用', 'fixed'),
  ('ops_tiles',     'expense', '牌具與桌墊耗損',   3070, 'grp_ops', '其他費用', 'variable'),
  ('ops_supplies',  'expense', '杯具紙巾等耗材',   3080, 'grp_ops', '其他費用', 'variable'),
  ('ops_clean_sup', 'expense', '清潔用品',         3090, 'grp_ops', '其他費用', 'variable'),
  ('ops_clean_svc', 'expense', '清潔外包',         3100, 'grp_ops', '勞務費', 'fixed'),
  ('ops_repair',    'expense', '設備維修',         3110, 'grp_ops', '修繕費', 'variable'),
  -- 行銷
  ('mkt_ads',       'expense', '廣告投放',         4010, 'grp_mkt', '廣告費', 'variable'),
  ('mkt_print',     'expense', '印刷、招牌、文宣', 4020, 'grp_mkt', '廣告費', 'fixed'),
  ('mkt_event',     'expense', '活動與贈品',       4030, 'grp_mkt', '廣告費', 'variable'),
  -- 場地
  ('occ_rent',      'expense', '租金',             5010, 'grp_occ', '租金支出', 'fixed'),
  ('occ_mgmt',      'expense', '管理費',           5020, 'grp_occ', '租金支出', 'fixed'),
  ('occ_insurance', 'expense', '營業場所保險',     5030, 'grp_occ', '保險費', 'fixed'),
  ('occ_tax',       'expense', '房屋稅與其他稅捐', 5040, 'grp_occ', '稅捐', 'fixed'),
  -- 管理
  ('adm_accounting','expense', '記帳與會計師',     6010, 'grp_adm', '勞務費', 'fixed'),
  ('adm_legal',     'expense', '律師與顧問',       6020, 'grp_adm', '勞務費', 'fixed'),
  ('adm_office',    'expense', '文具與辦公用品',   6030, 'grp_adm', '文具用品', 'fixed'),
  ('adm_travel',    'expense', '交通差旅',         6040, 'grp_adm', '旅費', 'variable'),
  ('adm_freight',   'expense', '運費',             6050, 'grp_adm', '運費', 'variable'),
  ('adm_entertain', 'expense', '交際',             6060, 'grp_adm', '交際費', 'variable'),
  ('adm_donation',  'expense', '捐贈',             6070, 'grp_adm', '捐贈', 'variable'),
  ('adm_misc',      'expense', '其他雜支',         6080, 'grp_adm', '其他費用', 'variable')
on conflict (code) do update
  set label = excluded.label, sort = excluded.sort, parent_code = excluded.parent_code,
      account = excluded.account, cost_behavior = excluded.cost_behavior, is_active = true;

-- 開店投資：補會計科目（資產；開辦費是費用）
update public.fin_categories set account = '租賃權益改良（資產）' where code = 'cap_fitout';
update public.fin_categories set account = '生財器具（資產）'     where code = 'cap_equipment';
update public.fin_categories set account = '存出保證金（資產）'   where code = 'cap_deposit';
update public.fin_categories set account = '開辦費（費用）'       where code = 'cap_opening';
-- 營收：營業收入
update public.fin_categories set account = '營業收入' where kind = 'revenue';

-- ── ④ 舊的 8 類：沒人用就刪，有人用只停用 ──────────────
update public.fin_categories c set is_active = false
 where c.code in ('cogs', 'payroll', 'rent', 'utilities', 'marketing', 'maintenance', 'fees', 'admin')
   and exists (select 1 from public.fin_entries e where e.category_code = c.code);
delete from public.fin_categories c
 where c.code in ('cogs', 'payroll', 'rent', 'utilities', 'marketing', 'maintenance', 'fees', 'admin')
   and not exists (select 1 from public.fin_entries e where e.category_code = c.code);

-- ── ⑤ 讀一個月：categories 多回四個欄位 ──────────────
create or replace function public.admin_fin_month_tx(p_store uuid, p_month date)
returns jsonb
language plpgsql
volatile security definer
set search_path to 'public'
as $function$
declare
  v_org  uuid := public.current_org_id();
  v_from date := date_trunc('month', p_month)::date;
  v_to   date := (date_trunc('month', p_month) + interval '1 month')::date;
  v_carried int := 0;
begin
  if not public.can('finance.write') then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部可以登記營收與費用');
  end if;
  if p_month is null then
    return jsonb_build_object('ok', false, 'reason', 'bad_month', 'message', '沒有指定月份');
  end if;
  if not exists (select 1 from stores where id = p_store and org_id = v_org and deleted_at is null) then
    return jsonb_build_object('ok', false, 'reason', 'bad_store', 'message', '找不到這間門市');
  end if;

  v_carried := public._fin_carry(p_store, v_from);

  return jsonb_build_object(
    'ok', true,
    'month', v_from,
    'today', (now() at time zone 'Asia/Taipei')::date,
    'carried', v_carried,
    'categories', (
      select coalesce(jsonb_agg(jsonb_build_object('code', c.code, 'kind', c.kind, 'label', c.label,
                                                   'parent', c.parent_code, 'group', c.is_group,
                                                   'account', c.account, 'behavior', c.cost_behavior) order by c.sort), '[]'::jsonb)
        from fin_categories c where c.is_active),
    'revenue', (
      select coalesce(jsonb_agg(jsonb_build_object('date', e.entry_date, 'code', e.category_code, 'amount', e.amount)), '[]'::jsonb)
        from fin_entries e
       where e.store_id = p_store and e.kind = 'revenue' and e.deleted_at is null
         and e.entry_date >= v_from and e.entry_date < v_to),
    'expenses', (
      select coalesce(jsonb_agg(jsonb_build_object('id', e.id, 'date', e.entry_date, 'code', e.category_code,
                                                   'amount', e.amount, 'note', e.note,
                                                   'fixed', e.is_fixed, 'from', e.from_entry_id, 'source', e.source)
                                order by e.entry_date, e.created_at), '[]'::jsonb)
        from fin_entries e
       where e.store_id = p_store and e.kind = 'expense' and e.deleted_at is null
         and e.entry_date >= v_from and e.entry_date < v_to),
    'pending', public._fin_pending(p_store, v_from),
    'recall', public._fin_recall(p_store, v_from),
    'capex', (
      select coalesce(jsonb_agg(jsonb_build_object('id', e.id, 'date', e.entry_date, 'code', e.category_code,
                                                   'amount', e.amount, 'note', e.note)
                                order by e.entry_date, e.created_at), '[]'::jsonb)
        from fin_entries e
       where e.store_id = p_store and e.kind = 'capex' and e.deleted_at is null),
    'months', (
      select coalesce(jsonb_agg(jsonb_build_object('month', s.m, 'revenue', s.rev, 'revenue_days', s.days, 'expense', s.exp)
                                order by s.m), '[]'::jsonb)
        from (select date_trunc('month', e.entry_date)::date as m,
                     coalesce(sum(e.amount) filter (where e.kind = 'revenue'), 0) as rev,
                     count(distinct e.entry_date) filter (where e.kind = 'revenue') as days,
                     coalesce(sum(e.amount) filter (where e.kind = 'expense'), 0) as exp
                from fin_entries e
               where e.store_id = p_store and e.deleted_at is null and e.kind in ('revenue', 'expense')
               group by 1) s)
  );
end $function$;

-- ── ⑥ 新增或修改一筆：不能登記在大類上 ─────────────────
create or replace function public.admin_fin_save_entry_tx(
  p_id uuid, p_store uuid, p_date date, p_code text, p_amount bigint, p_note text,
  p_fixed boolean default false, p_from uuid default null)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_org   uuid := public.current_org_id();
  v_staff uuid := (select staff_id from public.current_staff());
  v_today date := (now() at time zone 'Asia/Taipei')::date;
  v_kind  text;
  v_note  text := nullif(left(btrim(coalesce(p_note, '')), 200), '');
  v_fixed boolean;
  v_id    uuid;
begin
  if not public.can('finance.write') then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部可以登記營收與費用');
  end if;
  if not exists (select 1 from stores where id = p_store and org_id = v_org and deleted_at is null) then
    return jsonb_build_object('ok', false, 'reason', 'bad_store', 'message', '找不到這間門市');
  end if;
  if p_date is null or p_date > v_today or p_date < date '2015-01-01' then
    return jsonb_build_object('ok', false, 'reason', 'bad_date', 'message', '日期不對：不能登記未來的日期');
  end if;
  -- 類別決定它是費用還是開店投資；只能選細項（大類只用來分組）；營收不走這一支
  select c.kind into v_kind from fin_categories c
   where c.code = p_code and c.kind in ('expense', 'capex') and c.is_active and not c.is_group;
  if v_kind is null then
    return jsonb_build_object('ok', false, 'reason', 'bad_category', 'message', '請選一個細項（例如租金、電費）');
  end if;
  if p_amount is null or p_amount <= 0 then
    return jsonb_build_object('ok', false, 'reason', 'bad_amount', 'message', '金額要大於 0');
  end if;
  v_fixed := coalesce(p_fixed, false) and v_kind = 'expense';   -- 開店投資沒有每月固定

  if p_id is null then
    -- 從「還沒登記」那一列登記：p_from 要是同一間店、上個月的一筆費用，而且這個月還沒登記過
    if p_from is not null then
      if not exists (select 1 from fin_entries f
                      where f.id = p_from and f.org_id = v_org and f.store_id = p_store and f.kind = 'expense'
                        and f.deleted_at is null
                        and f.entry_date >= (date_trunc('month', p_date) - interval '1 month')::date
                        and f.entry_date < date_trunc('month', p_date)::date) then
        return jsonb_build_object('ok', false, 'reason', 'bad_from', 'message', '找不到上個月的那一筆，請重新整理');
      end if;
      if exists (select 1 from fin_entries c where c.from_entry_id = p_from and c.deleted_at is null) then
        return jsonb_build_object('ok', false, 'reason', 'already', 'message', '這一筆這個月已經登記過了，請重新整理');
      end if;
    end if;

    insert into fin_entries (org_id, store_id, entry_date, kind, category_code, amount, note,
                             is_fixed, from_entry_id, source, created_by_staff_id, updated_by_staff_id)
    values (v_org, p_store, p_date, v_kind, p_code, p_amount, v_note,
            v_fixed, p_from, 'manual', v_staff, v_staff)
    returning id into v_id;
    return jsonb_build_object('ok', true, 'id', v_id, 'created', true);
  end if;

  -- 修改：來源（從哪一筆來、是不是自動帶入的）不跟著改
  update fin_entries
     set store_id = p_store, entry_date = p_date, kind = v_kind, category_code = p_code,
         amount = p_amount, note = v_note, is_fixed = v_fixed,
         updated_by_staff_id = v_staff, updated_at = now()
   where id = p_id and org_id = v_org and deleted_at is null and kind in ('expense', 'capex')
  returning id into v_id;
  if v_id is null then
    return jsonb_build_object('ok', false, 'reason', 'not_found', 'message', '找不到這一筆，可能已經被刪除');
  end if;
  return jsonb_build_object('ok', true, 'id', v_id, 'created', false);
end $function$;

-- ── ⑦ 還沒登記的提醒：同細項就算對上（不再比備註）───────────
-- 細項分到「電費」「租金」這麼細之後，細項本身就認得出是哪一筆；
-- 原本要「同類別又同備註」，用細項登記電費、沒寫備註時提醒還會留著。照筆數一筆抵一筆（兩家進貨就要兩筆）。
create or replace function public._fin_pending(p_store uuid, p_month date)
returns jsonb
language sql
stable security definer
set search_path to 'public'
as $function$
  with b as (
    select date_trunc('month', p_month)::date as m0,
           (date_trunc('month', p_month) - interval '1 month')::date as p0,
           extract(month from p_month)::int as mn
  ),
  pm as (   -- 上個月、不是固定的、還在的
    select e.* from fin_entries e, b
     where e.store_id = p_store and e.kind = 'expense' and e.deleted_at is null and not e.is_fixed
       and e.entry_date >= b.p0 and e.entry_date < b.m0
  ),
  cur as (  -- 這個月還在的
    select e.* from fin_entries e, b
     where e.store_id = p_store and e.kind = 'expense' and e.deleted_at is null
       and e.entry_date >= b.m0 and e.entry_date < (b.m0 + interval '1 month')::date
  ),
  cand as ( -- 沒有被指著、也沒按「這個月沒有」的
    select pm.*, row_number() over (partition by pm.category_code order by pm.entry_date, pm.created_at) as rk
      from pm
     where not exists (select 1 from cur where cur.from_entry_id = pm.id)
       and not exists (select 1 from fin_entry_skips s where s.entry_id = pm.id)
  ),
  free as ( -- 這個月自己登記、沒指著上個月任何一筆的：同細項一筆抵一筆
    select cur.category_code, count(*) as n
      from cur
     where cur.from_entry_id is null or cur.from_entry_id not in (select id from pm)
     group by 1
  )
  select coalesce(jsonb_agg(jsonb_build_object(
           'id', c.id, 'date', c.entry_date, 'code', c.category_code, 'amount', c.amount,
           'note', regexp_replace(coalesce(c.note, ''), '^\d+ 月', b.mn || ' 月'))
         order by c.entry_date, c.created_at), '[]'::jsonb)
    from cand c
    cross join b
    left join free f on f.category_code = c.category_code
   where c.rk > coalesce(f.n, 0)
$function$;

-- ── 驗證（單一 SELECT；只讀，不 raise）─────────────────
-- 期望：大類 6；細項 38 ＝ 銷貨成本 4 ＋ 人事 8 ＋ 營運 11 ＋ 行銷 3 ＋ 場地 4 ＋ 管理 8
select 格, 結果 from (
  select 1 as 序, '① fin_categories 多了四欄與兩條檢查' as 格,
         case when (select count(*) from information_schema.columns
                     where table_schema = 'public' and table_name = 'fin_categories'
                       and column_name in ('parent_code', 'is_group', 'account', 'cost_behavior')) = 4
               and (select count(*) from pg_constraint
                     where conname in ('fin_categories_behavior_check', 'fin_categories_group_check')) = 2
              then '✅' else '🔴' end as 結果
  union all
  select 2, '② 大類 6 個、細項 38 個（各大類 4／8／11／3／4／8）',
         (select case when count(*) filter (where is_group) = 6
                       and count(*) filter (where not is_group and parent_code is not null) = 38
                      then '✅ ' else '🔴 ' end
                 || '大類 ' || count(*) filter (where is_group) || '／細項 ' || count(*) filter (where not is_group and parent_code is not null)
                 || '（' || (select string_agg(g.label || ' ' || (select count(*) from fin_categories i where i.parent_code = g.code and i.is_active), '／' order by g.sort)
                               from fin_categories g where g.is_group) || '）'
            from fin_categories where kind = 'expense' and is_active)
  union all
  select 3, '③ 每個細項都掛在有效的大類下、有會計科目、有固定／變動',
         (select case when count(*) = 0 then '✅' else '🔴 ' || count(*)::text || ' 個不完整：' || string_agg(i.code, '、') end
            from fin_categories i
           where i.kind = 'expense' and i.is_active and not i.is_group
             and (i.account is null or i.cost_behavior is null
                  or not exists (select 1 from fin_categories g where g.code = i.parent_code and g.is_group and g.is_active)))
  union all
  select 4, '④ 舊的 8 類已經不在（沒有大類、也不是大類的有效費用類別 ＝ 0）',
         (select case when count(*) = 0 then '✅' else '🔴 還有 ' || string_agg(code, '、') end
            from fin_categories where kind = 'expense' and is_active and not is_group and parent_code is null)
  union all
  select 5, '⑤ 開店投資 4 類、營收 4 類都有會計科目',
         (select case when count(*) = 0 then '✅' else '🔴 ' || string_agg(code, '、') || ' 沒有' end
            from fin_categories where kind in ('capex', 'revenue') and is_active and account is null)
  union all
  select 6, '⑥ 儲存那支只收細項（判斷式裡排除大類）',
         case when pg_get_functiondef('public.admin_fin_save_entry_tx(uuid, uuid, date, text, bigint, text, boolean, uuid)'::regprocedure)
                   ~ 'and\s+not\s+c\.is_group' then '✅' else '🔴' end
  union all
  select 7, '⑦ 兩支函式各一個版本、登入的人叫得動、沒登入的叫不動',
         (select case when count(*) = 2
                       and bool_and(exists (select 1 from aclexplode(p.proacl) a where a.grantee = 'authenticated'::regrole::oid and a.privilege_type = 'EXECUTE'))
                       and not bool_or(exists (select 1 from aclexplode(p.proacl) a where a.grantee in (0, 'anon'::regrole::oid) and a.privilege_type = 'EXECUTE'))
                      then '✅' else '🔴 ' || count(*)::text || ' 個版本' end
            from pg_proc p
           where p.pronamespace = 'public'::regnamespace and p.proname in ('admin_fin_month_tx', 'admin_fin_save_entry_tx'))
) t order by 序;
