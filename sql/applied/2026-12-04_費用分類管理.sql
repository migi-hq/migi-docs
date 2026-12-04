/* ============================================================
   費用分類管理：細項可以新增、改名、改會計科目、改固定／變動、停用、刪除
   2026-12-04 · 使用者：「每月費用的分類 世界級系統會有個自訂分類項目嗎？可新增修改刪除」→ 預覽 → 「做出來上線」
   預覽：docs/_資產/費用分類管理_預覽.html（https://claude.ai/artifact/9sEDwfrGk8PhBaMnSk1Mtx）

   規則（照 QuickBooks／Xero）：
     · 大類固定 6 個，只有細項能動；細項不能換大類（換了的話過去月份的大類小計會跟著變）
     · 會計科目只能從 fin_accounts 這份清單選（科目名稱照《營利事業所得稅查核準則》條名），不讓人打字
     · 登記過的細項（含已刪除的那幾筆）不能刪，只能停用；沒登記過的才能刪
     · 停用 ＝ 登記卡不再出現、每月固定不再自動帶入、不再出現在「還沒登記」與備註帶出；
       已經登記的費用照樣算、照樣顯示名稱；可以重新啟用
     · 改會計科目會套用到這個細項過去所有的費用（對照表還是草稿，會計師確認後才考慮每筆存當下的科目）
   只管費用（kind = expense）；開店投資與營收不在這裡改。

   同一份順便：
     · admin_fin_month_tx 的類別改成連停用的也回（多一個 active），不然停用之後舊的費用沒有名稱
     · 改一筆已登記、但細項已經停用的費用（例如改金額），照樣可以存
     · _fin_carry／_fin_pending／_fin_recall 跳過停用的細項
     · fin_categories 補稽核欄位（誰建的、誰最後改的、什麼時候）
   ============================================================ */

-- ── 1. 會計科目清單 ───────────────────────────────────
create table if not exists public.fin_accounts (
  name       text primary key,
  kind       text not null check (kind in ('revenue', 'expense', 'capex')),
  sort       int  not null,
  created_at timestamptz not null default now()
);
comment on table public.fin_accounts is
  '會計科目清單。費用的科目名稱照《營利事業所得稅查核準則》第五章第二節的條名（第 71～103 條），進貨照經濟部會計科目代碼表 512。'
  ' fin_categories.account 只能是這裡的名稱（外鍵）。草稿，會計師確認後再定。';
alter table public.fin_accounts enable row level security;
revoke all on public.fin_accounts from public, anon, authenticated;

insert into public.fin_accounts (name, kind, sort) values
  ('營業收入',         'revenue', 10),
  ('進貨',             'expense', 100),   -- 經濟部代碼表 512
  ('薪資支出',         'expense', 710),   -- 第 71 條（勞退提撥也在這條）
  ('租金支出',         'expense', 720),   -- 第 72 條
  ('文具用品',         'expense', 730),   -- 第 73 條
  ('旅費',             'expense', 740),   -- 第 74 條
  ('運費',             'expense', 750),   -- 第 75 條
  ('郵電費',           'expense', 760),   -- 第 76 條
  ('修繕費',           'expense', 770),   -- 第 77 條
  ('廣告費',           'expense', 780),   -- 第 78 條
  ('捐贈',             'expense', 790),   -- 第 79 條
  ('交際費',           'expense', 800),   -- 第 80 條（有年度限額）
  ('職工福利',         'expense', 810),   -- 第 81 條
  ('水電費瓦斯費',     'expense', 820),   -- 第 82 條
  ('保險費',           'expense', 830),   -- 第 83 條
  ('雜項購置',         'expense', 840),   -- 第 84 條
  ('勞務費',           'expense', 850),   -- 第 85 條
  ('研究發展費',       'expense', 860),   -- 第 86 條
  ('訓練費',           'expense', 861),   -- 第 86 條之 1
  ('權利金',           'expense', 870),   -- 第 87 條
  ('伙食費',           'expense', 880),   -- 第 88 條（每人每月 3,000 為限）
  ('書報雜誌',         'expense', 890),   -- 第 89 條
  ('稅捐',             'expense', 900),   -- 第 90 條
  ('棧儲費',           'expense', 910),   -- 第 91 條
  ('佣金支出',         'expense', 920),   -- 第 92 條
  ('燃料費',           'expense', 930),   -- 第 93 條
  ('其他費用或損失',   'expense', 1030),  -- 第 103 條
  ('存出保證金（資產）',   'capex', 2010),
  ('生財器具（資產）',     'capex', 2020),
  ('租賃權益改良（資產）', 'capex', 2030),
  ('開辦費（費用）',       'capex', 2040)
on conflict (name) do nothing;

-- ── 2. 分類表：外鍵、費用細項一定要有科目與固定／變動、同名不能有兩個、稽核欄位 ──
alter table public.fin_categories drop constraint if exists fin_categories_account_fkey;
alter table public.fin_categories add constraint fin_categories_account_fkey
  foreign key (account) references public.fin_accounts(name) on update cascade;

alter table public.fin_categories drop constraint if exists fin_categories_expense_item_check;
alter table public.fin_categories add constraint fin_categories_expense_item_check
  check (is_group or kind <> 'expense' or (account is not null and cost_behavior is not null and parent_code is not null));

create unique index if not exists uq_fin_categories_label
  on public.fin_categories (kind, lower(btrim(label))) where not is_group;

alter table public.fin_categories add column if not exists created_by_staff_id uuid references public.staff(id);
alter table public.fin_categories add column if not exists updated_by_staff_id uuid references public.staff(id);
alter table public.fin_categories add column if not exists updated_at timestamptz;

-- ── 3. 讀：管理面板要的東西 ─────────────────────────────
create or replace function public.admin_fin_categories_tx()
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $function$
begin
  if not public.can('finance.write') then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部可以管理費用分類');
  end if;
  return jsonb_build_object(
    'ok', true,
    'accounts', (select coalesce(jsonb_agg(a.name order by a.sort), '[]'::jsonb)
                   from fin_accounts a where a.kind = 'expense'),
    'groups', (select coalesce(jsonb_agg(jsonb_build_object('code', g.code, 'label', g.label) order by g.sort), '[]'::jsonb)
                 from fin_categories g where g.kind = 'expense' and g.is_group),
    'items', (select coalesce(jsonb_agg(jsonb_build_object(
                       'code', c.code, 'parent', c.parent_code, 'label', c.label,
                       'account', c.account, 'behavior', c.cost_behavior, 'active', c.is_active,
                       'n', (select count(*) from fin_entries e where e.category_code = c.code and e.deleted_at is null),
                       'used', exists (select 1 from fin_entries e where e.category_code = c.code))
                     order by c.sort), '[]'::jsonb)
                from fin_categories c where c.kind = 'expense' and not c.is_group)
  );
end $function$;

-- ── 4. 新增或修改一個細項 ───────────────────────────────
-- p_code 給 null ＝ 新增（掛在 p_parent 這個大類底下）；有值 ＝ 修改（p_parent 不看，細項不換大類）
create or replace function public.admin_fin_category_save_tx(
  p_code text, p_parent text, p_label text, p_account text, p_behavior text)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_staff  uuid := (select staff_id from public.current_staff());
  v_label  text := btrim(coalesce(p_label, ''));
  v_parent text;
  v_code   text;
  v_sort   int;
begin
  if not public.can('finance.write') then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部可以管理費用分類');
  end if;
  if v_label = '' then
    return jsonb_build_object('ok', false, 'reason', 'empty_label', 'message', '名稱不能空白');
  end if;
  if char_length(v_label) > 20 then
    return jsonb_build_object('ok', false, 'reason', 'long_label', 'message', '名稱最多 20 個字');
  end if;
  if not exists (select 1 from fin_accounts a where a.name = p_account and a.kind = 'expense') then
    return jsonb_build_object('ok', false, 'reason', 'bad_account', 'message', '請從清單選一個會計科目');
  end if;
  if p_behavior is null or p_behavior not in ('fixed', 'variable') then
    return jsonb_build_object('ok', false, 'reason', 'bad_behavior', 'message', '請選固定或變動');
  end if;

  if p_code is null then
    select g.code into v_parent from fin_categories g
     where g.code = p_parent and g.kind = 'expense' and g.is_group;
    if v_parent is null then
      return jsonb_build_object('ok', false, 'reason', 'bad_parent', 'message', '找不到這個大類，請重新整理');
    end if;
  else
    select c.parent_code into v_parent from fin_categories c
     where c.code = p_code and c.kind = 'expense' and not c.is_group;
    if v_parent is null then
      return jsonb_build_object('ok', false, 'reason', 'not_found', 'message', '找不到這個細項，請重新整理');
    end if;
  end if;

  if exists (select 1 from fin_categories c
              where c.kind = 'expense' and not c.is_group
                and lower(btrim(c.label)) = lower(v_label)
                and c.code is distinct from p_code) then
    return jsonb_build_object('ok', false, 'reason', 'dup_label', 'message', '已經有叫「' || v_label || '」的細項');
  end if;

  if p_code is null then
    loop
      v_code := replace(v_parent, 'grp_', '') || '_' || substr(md5(gen_random_uuid()::text), 1, 6);
      exit when not exists (select 1 from fin_categories where code = v_code);
    end loop;
    select coalesce(max(c.sort), (select g.sort from fin_categories g where g.code = v_parent)) + 10 into v_sort
      from fin_categories c where c.parent_code = v_parent;
    insert into fin_categories (code, kind, label, sort, is_active, parent_code, is_group, account, cost_behavior,
                                created_by_staff_id, updated_by_staff_id, updated_at)
    values (v_code, 'expense', v_label, v_sort, true, v_parent, false, p_account, p_behavior,
            v_staff, v_staff, now());
    return jsonb_build_object('ok', true, 'code', v_code, 'created', true);
  end if;

  update fin_categories
     set label = v_label, account = p_account, cost_behavior = p_behavior,
         updated_by_staff_id = v_staff, updated_at = now()
   where code = p_code;
  return jsonb_build_object('ok', true, 'code', p_code, 'created', false);
end $function$;

-- ── 5. 停用／重新啟用 ───────────────────────────────────
create or replace function public.admin_fin_category_active_tx(p_code text, p_active boolean)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_staff uuid := (select staff_id from public.current_staff());
begin
  if not public.can('finance.write') then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部可以管理費用分類');
  end if;
  if p_active is null then
    return jsonb_build_object('ok', false, 'reason', 'bad_value', 'message', '沒有指定要停用還是啟用');
  end if;
  update fin_categories
     set is_active = p_active, updated_by_staff_id = v_staff, updated_at = now()
   where code = p_code and kind = 'expense' and not is_group;
  if not found then
    return jsonb_build_object('ok', false, 'reason', 'not_found', 'message', '找不到這個細項，請重新整理');
  end if;
  return jsonb_build_object('ok', true, 'code', p_code, 'active', p_active);
end $function$;

-- ── 6. 刪除（只有沒登記過的）────────────────────────────
create or replace function public.admin_fin_category_delete_tx(p_code text)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $function$
begin
  if not public.can('finance.write') then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部可以管理費用分類');
  end if;
  if not exists (select 1 from fin_categories where code = p_code and kind = 'expense' and not is_group) then
    return jsonb_build_object('ok', false, 'reason', 'not_found', 'message', '找不到這個細項，請重新整理');
  end if;
  -- 連已刪除的那幾筆也算：那些還指著這個細項（外鍵），刪掉的話舊帳就沒有類別
  if exists (select 1 from fin_entries e where e.category_code = p_code) then
    return jsonb_build_object('ok', false, 'reason', 'used', 'message', '登記過的細項不能刪，可以停用');
  end if;
  delete from fin_categories where code = p_code;
  return jsonb_build_object('ok', true, 'code', p_code);
end $function$;

revoke execute on function public.admin_fin_categories_tx() from public, anon;
revoke execute on function public.admin_fin_category_save_tx(text, text, text, text, text) from public, anon;
revoke execute on function public.admin_fin_category_active_tx(text, boolean) from public, anon;
revoke execute on function public.admin_fin_category_delete_tx(text) from public, anon;
grant execute on function public.admin_fin_categories_tx() to authenticated;
grant execute on function public.admin_fin_category_save_tx(text, text, text, text, text) to authenticated;
grant execute on function public.admin_fin_category_active_tx(text, boolean) to authenticated;
grant execute on function public.admin_fin_category_delete_tx(text) to authenticated;

-- ── 7. 既有函式：停用的細項（簽名都沒變，CREATE OR REPLACE 不會丟授權）──────────

-- 7-1 讀一個月：類別連停用的也回（多 active），畫面只讓人選啟用的，舊的費用才有名稱
create or replace function public.admin_fin_month_tx(p_store uuid, p_month date)
returns jsonb
language plpgsql
security definer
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
                                                   'account', c.account, 'behavior', c.cost_behavior,
                                                   'active', c.is_active) order by c.sort), '[]'::jsonb)
        from fin_categories c),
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

-- 7-2 存一筆費用：新登記只能選啟用的細項；改一筆已經登記的、細項沒換，停用了也照樣能存
create or replace function public.admin_fin_save_entry_tx(p_id uuid, p_store uuid, p_date date, p_code text, p_amount bigint, p_note text, p_fixed boolean DEFAULT false, p_from uuid DEFAULT NULL::uuid)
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
  -- 停用的細項：只有「改一筆本來就是這個細項的」可以
  select c.kind into v_kind from fin_categories c
   where c.code = p_code and c.kind in ('expense', 'capex') and not c.is_group
     and (c.is_active
          or (p_id is not null and exists (select 1 from fin_entries x
                                            where x.id = p_id and x.category_code = p_code and x.deleted_at is null)));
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

-- 7-3 每月固定：停用的細項不再往下帶
create or replace function public._fin_carry(p_store uuid, p_upto date)
returns integer
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_today date := (now() at time zone 'Asia/Taipei')::date;
  v_last  date := least(date_trunc('month', p_upto)::date, date_trunc('month', v_today)::date);
  v_m     date;
  v_eom   date;
  v_day   date;
  v_n     int := 0;
  r       record;
begin
  -- 從最早一筆固定費用的下一個月開始，一個月一個月往下帶（前一個月帶出來的，下一圈會再往下帶）
  select date_trunc('month', min(e.entry_date))::date into v_m
    from fin_entries e
   where e.store_id = p_store and e.kind = 'expense' and e.is_fixed and e.deleted_at is null;
  if v_m is null then return 0; end if;
  v_m := (v_m + interval '1 month')::date;

  while v_m <= v_last loop
    v_eom := (v_m + interval '1 month' - interval '1 day')::date;
    for r in
      select e.* from fin_entries e
       where e.store_id = p_store and e.kind = 'expense' and e.is_fixed and e.deleted_at is null
         and e.entry_date >= (v_m - interval '1 month')::date and e.entry_date < v_m
         -- 停用的細項不再帶（2026-12-04 費用分類管理）
         and exists (select 1 from fin_categories k where k.code = e.category_code and k.is_active)
         and not exists (select 1 from fin_entries c where c.from_entry_id = e.id and c.source = 'carried')
         -- 那個月已經有同類別、同備註（月份不算）的一筆就不帶：補帳時可能先手動打過，帶了會重複，而且兩筆會一路往下長
         and not exists (select 1 from fin_entries t
                          where t.store_id = p_store and t.kind = 'expense' and t.deleted_at is null
                            and t.entry_date >= v_m and t.entry_date <= v_eom
                            and t.category_code = e.category_code
                            and regexp_replace(coalesce(t.note, ''), '^\d+ 月', '') = regexp_replace(coalesce(e.note, ''), '^\d+ 月', ''))
       order by e.entry_date, e.created_at
    loop
      -- 月底那天帶到月底；其他照同一天，超過那個月的天數就落在月底
      if r.entry_date = (date_trunc('month', r.entry_date) + interval '1 month' - interval '1 day')::date then
        v_day := v_eom;
      else
        v_day := least(v_m + (extract(day from r.entry_date)::int - 1), v_eom);
      end if;
      continue when v_day > v_today;   -- 還沒到那一天，之後打開再帶

      insert into fin_entries (org_id, store_id, entry_date, kind, category_code, amount, note,
                               is_fixed, from_entry_id, source)
      values (r.org_id, p_store, v_day, 'expense', r.category_code, r.amount,
              regexp_replace(r.note, '^\d+ 月', extract(month from v_m)::int || ' 月'),
              true, r.id, 'carried')
      on conflict (from_entry_id) where source = 'carried' do nothing;
      if found then v_n := v_n + 1; end if;
    end loop;
    v_m := (v_m + interval '1 month')::date;
  end loop;
  return v_n;
end $function$;

-- 7-4 還沒登記：停用的細項不提醒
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
  pm as (   -- 上個月、不是固定的、還在的、細項沒停用的
    select e.* from fin_entries e, b
     where e.store_id = p_store and e.kind = 'expense' and e.deleted_at is null and not e.is_fixed
       and e.entry_date >= b.p0 and e.entry_date < b.m0
       and exists (select 1 from fin_categories k where k.code = e.category_code and k.is_active)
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

-- 7-5 備註帶出以前登記過的：停用的細項不帶
create or replace function public._fin_recall(p_store uuid, p_month date)
returns jsonb
language sql
stable security definer
set search_path to 'public'
as $function$
  select coalesce(jsonb_agg(jsonb_build_object('note', x.note, 'code', x.category_code, 'amount', x.amount)
                            order by x.entry_date desc), '[]'::jsonb)
    from (
      select distinct on (regexp_replace(e.note, '^\d+ 月', ''))
             regexp_replace(e.note, '^\d+ 月', extract(month from p_month)::int || ' 月') as note,
             e.category_code, e.amount, e.entry_date
        from fin_entries e
       where e.store_id = p_store and e.kind = 'expense' and e.deleted_at is null
         and btrim(coalesce(e.note, '')) <> ''
         and exists (select 1 from fin_categories k where k.code = e.category_code and k.is_active)
       order by regexp_replace(e.note, '^\d+ 月', ''), e.entry_date desc, e.created_at desc
    ) x
$function$;

-- ── 驗證（單一 SELECT，不 raise）────────────────────────
-- 期望：科目 31 個（營收 1 ＋ 費用 26 ＋ 開店投資 4）；38 個費用細項的科目都在清單裡；
--      新的 4 支 authenticated 叫得到、anon 叫不到；改過的 5 支都看得到停用的判斷
select
  case when (select count(*) from public.fin_accounts) = 31
        and (select count(*) from public.fin_accounts where kind = 'expense') = 26
       then '✅ ① 會計科目 31 個（費用 26）' else '🔴 ① 會計科目數量不對：' || (select count(*) from public.fin_accounts) end
  || E'\n' ||
  case when exists (select 1 from pg_constraint where conname = 'fin_categories_account_fkey')
        and exists (select 1 from pg_constraint where conname = 'fin_categories_expense_item_check')
        and exists (select 1 from pg_indexes where indexname = 'uq_fin_categories_label')
        and (select count(*) from public.fin_categories c
              where c.kind = 'expense' and not c.is_group
                and c.account in (select name from public.fin_accounts where kind = 'expense')) = 38
       then '✅ ② 外鍵、檢查、同名限制都在；38 個細項的科目都在清單裡' else '🔴 ② 約束或科目對不上' end
  || E'\n' ||
  case when (select count(*) from pg_proc p
              where p.pronamespace = 'public'::regnamespace
                and p.proname in ('admin_fin_categories_tx', 'admin_fin_category_save_tx',
                                  'admin_fin_category_active_tx', 'admin_fin_category_delete_tx')
                and has_function_privilege('authenticated', p.oid, 'EXECUTE')
                and not has_function_privilege('anon', p.oid, 'EXECUTE')) = 4
       then '✅ ③ 新的 4 支：登入的人叫得到、沒登入叫不到' else '🔴 ③ 新函式的授權不對' end
  || E'\n' ||
  case when (select count(*) from pg_proc p
              where p.pronamespace = 'public'::regnamespace
                and p.proname in ('_fin_carry', '_fin_pending', '_fin_recall')
                and pg_get_functiondef(p.oid) ~ 'k\.code = e\.category_code and k\.is_active') = 3
        and pg_get_functiondef('public.admin_fin_save_entry_tx(uuid, uuid, date, text, bigint, text, boolean, uuid)'::regprocedure)
            ~ 'x\.category_code = p_code'
        and pg_get_functiondef('public.admin_fin_month_tx(uuid, date)'::regprocedure) ~ '''active'', c\.is_active'
        and has_function_privilege('authenticated', 'public.admin_fin_month_tx(uuid, date)'::regprocedure, 'EXECUTE')
        and has_function_privilege('authenticated', 'public.admin_fin_save_entry_tx(uuid, uuid, date, text, bigint, text, boolean, uuid)'::regprocedure, 'EXECUTE')
       then '✅ ④ 改過的 5 支都有停用的判斷，授權還在' else '🔴 ④ 改過的函式少了停用的判斷或授權' end
  || E'\n' ||
  case when (select count(*) from pg_proc p where p.pronamespace = 'public'::regnamespace
              and p.proname in ('admin_fin_month_tx', 'admin_fin_save_entry_tx', '_fin_carry', '_fin_pending', '_fin_recall')) = 5
       then '✅ ⑤ 每支只有一個版本' else '🔴 ⑤ 出現多載版本' end
  as "驗證";
