-- ============================================================
-- 2026-12-11 供應商：付款條件合併、付款方式可複選
-- 使用者：「當場付現跟貨到付款差在哪」「然後他可以二選一，可以匯款也能現金」
--
-- ① 付款條件：「當場付現」「貨到付款」併成一個 on_receipt（畫面寫「當場付清」）——
--    兩個都是拿到貨就付清、不欠帳，差別只在誰跑一趟；而「付現」兩個字會跟付款方式打架（當場付也可以匯款）。
--    世界級系統的付款條件也只分「收貨即付／月結幾天」。剩 on_receipt｜monthly 兩種。
-- ② 付款方式：一欄一個值 → `pay_methods text[]`（現金、匯款可以都勾）。舊欄位 `pay_method` 搬過去之後刪掉。
--
-- 存檔的函式簽名不變（p_id, p_data jsonb）⇒ CREATE OR REPLACE，GRANT 不會掉。
-- 相容：p_data 送舊的 pay_method 字串、舊的 cash／cod 也收（線上舊版前端在新版部署前還會送）。
-- 🔴 刪欄位之前先把 admin_inv_overview_tx 換掉那一行（它讀 p.pay_method，不換會在執行時壞掉）。
-- 線上 12-11 查過：供應商 1 家（友利水餃：cod、cash）；別的函式裡的 pay_method 是訂單付款，跟這張表無關。
-- ============================================================

alter table public.inv_suppliers add column if not exists pay_methods text[] check (pay_methods <@ array['cash', 'transfer']::text[]);
comment on column public.inv_suppliers.pay_methods is '付款方式，可複選：cash 現金／transfer 匯款';
comment on column public.inv_suppliers.pay_terms   is '付款條件：on_receipt 當場付清（拿到貨就付，不管誰跑一趟）／monthly 月結（pay_days 天）';

-- 舊資料搬過去（欄位還在才搬；重跑時欄位已經刪了就跳過）
do $do$
begin
  if exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'inv_suppliers' and column_name = 'pay_method') then
    execute $q$update public.inv_suppliers set pay_methods = array[pay_method] where pay_method is not null and pay_methods is null$q$;
  end if;
end $do$;

alter table public.inv_suppliers drop constraint if exists inv_suppliers_pay_terms_check;
update public.inv_suppliers set pay_terms = 'on_receipt' where pay_terms in ('cash', 'cod');
alter table public.inv_suppliers add constraint inv_suppliers_pay_terms_check check (pay_terms in ('on_receipt', 'monthly'));

-- ── 庫存總覽：供應商的 pay_method 換成 pay_methods（撈線上版換一行；找不到就整份失敗，已經換過就跳過）──
do $do$
declare
  v_def text := pg_get_functiondef('public.admin_inv_overview_tx'::regproc);
  v_old text := $t$'pay_method', p.pay_method,$t$;
  v_n   int;
begin
  if position('''pay_methods''' in v_def) > 0 then
    return;
  end if;
  v_n := (length(v_def) - length(replace(v_def, v_old, ''))) / length(v_old);
  if v_n <> 1 then
    raise exception '改不了 admin_inv_overview_tx：要換的那一行找到 % 處（應該剛好 1 處）', v_n;
  end if;
  execute replace(v_def, v_old, $t$'pay_methods', coalesce(to_jsonb(p.pay_methods), '[]'::jsonb),$t$);
end $do$;

alter table public.inv_suppliers drop column if exists pay_method;

-- ── 存供應商（簽名不變，全文重寫）────────────────────────────
-- p_data 的鍵：name, full_name, tax_id, contact, phone, line_id, address, order_via, delivery_days [0..6], lead_days, min_order,
--              pay_terms（on_receipt／monthly）, pay_days, pay_methods ['cash','transfer'], bank_name, bank_branch, bank_account, bank_holder, voucher, note, active
create or replace function public.admin_inv_supplier_save_tx(p_id uuid, p_data jsonb)
returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare
  v_org     uuid := public.current_org_id();
  v_staff   uuid := (select staff_id from public.current_staff());
  d         jsonb := coalesce(p_data, '{}'::jsonb);
  v_name    text := btrim(coalesce(d->>'name', ''));
  v_tax     text := nullif(regexp_replace(coalesce(d->>'tax_id', ''), '[\s-]', '', 'g'), '');
  v_via     text := nullif(d->>'order_via', '');
  v_terms   text := nullif(d->>'pay_terms', '');
  v_vch     text := nullif(d->>'voucher', '');
  v_days    smallint[];
  v_methods text[];
  v_lead    numeric := nullif(d->>'lead_days', '')::numeric;
  v_min     numeric := nullif(d->>'min_order', '')::numeric;
  v_pdays   numeric := nullif(d->>'pay_days', '')::numeric;
  v_id      uuid;
begin
  if not public.can('finance.write') then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部可以設定供應商');
  end if;
  if v_name = '' or char_length(v_name) > 60 then
    return jsonb_build_object('ok', false, 'reason', 'bad_name', 'message', '名稱要 1～60 個字');
  end if;
  if exists (select 1 from inv_suppliers x where x.org_id = v_org and lower(btrim(x.name)) = lower(v_name) and x.id is distinct from p_id) then
    return jsonb_build_object('ok', false, 'reason', 'dup_name', 'message', '已經有一個叫「' || v_name || '」的供應商');
  end if;
  if v_tax is not null and not public._tw_tax_id_ok(v_tax) then
    return jsonb_build_object('ok', false, 'reason', 'bad_tax_id', 'message', '統一編號不對（要 8 碼數字，而且檢查碼要對），請再看一次');
  end if;
  if v_via is not null and v_via not in ('line', 'phone', 'visit', 'web', 'self') then
    return jsonb_build_object('ok', false, 'reason', 'bad_order_via', 'message', '不認得的叫貨方式');
  end if;
  -- 舊的兩個值（12-11 併掉之前）當成當場付清
  if v_terms in ('cash', 'cod') then
    v_terms := 'on_receipt';
  end if;
  if v_terms is not null and v_terms not in ('on_receipt', 'monthly') then
    return jsonb_build_object('ok', false, 'reason', 'bad_pay_terms', 'message', '不認得的付款條件');
  end if;
  -- 付款方式：新的送陣列；舊版前端送一個字串
  if d ? 'pay_methods' and jsonb_typeof(d->'pay_methods') = 'array' then
    if exists (select 1 from jsonb_array_elements_text(d->'pay_methods') x where x not in ('cash', 'transfer')) then
      return jsonb_build_object('ok', false, 'reason', 'bad_pay_method', 'message', '不認得的付款方式');
    end if;
    select array_agg(distinct x order by x) into v_methods from jsonb_array_elements_text(d->'pay_methods') x;
  elsif nullif(d->>'pay_method', '') is not null then
    if d->>'pay_method' not in ('cash', 'transfer') then
      return jsonb_build_object('ok', false, 'reason', 'bad_pay_method', 'message', '不認得的付款方式');
    end if;
    v_methods := array[d->>'pay_method'];
  end if;
  if v_vch is not null and v_vch not in ('invoice', 'receipt', 'none') then
    return jsonb_build_object('ok', false, 'reason', 'bad_voucher', 'message', '不認得的憑證種類');
  end if;
  if v_lead is not null and (v_lead <> round(v_lead) or v_lead not between 0 and 60) then
    return jsonb_build_object('ok', false, 'reason', 'bad_lead', 'message', '幾天到要是 0～60 的整數');
  end if;
  if v_min is not null and (v_min <> round(v_min) or v_min < 0) then
    return jsonb_build_object('ok', false, 'reason', 'bad_min', 'message', '最低訂購金額要是 0 以上的整數');
  end if;
  if v_terms = 'monthly' then
    v_pdays := coalesce(v_pdays, 30);
    if v_pdays <> round(v_pdays) or v_pdays not between 1 and 180 then
      return jsonb_build_object('ok', false, 'reason', 'bad_pay_days', 'message', '月結天數要是 1～180 的整數');
    end if;
  else
    v_pdays := null;   -- 不是月結就沒有天數
  end if;
  if d ? 'delivery_days' and jsonb_typeof(d->'delivery_days') = 'array' then
    if exists (select 1 from jsonb_array_elements_text(d->'delivery_days') x where x !~ '^[0-6]$') then
      return jsonb_build_object('ok', false, 'reason', 'bad_days', 'message', '送貨日不對');
    end if;
    select array_agg(distinct x::smallint order by x::smallint) into v_days from jsonb_array_elements_text(d->'delivery_days') x;
  end if;

  if p_id is null then
    insert into inv_suppliers (org_id, name, created_by_staff_id) values (v_org, v_name, v_staff) returning id into v_id;
  else
    select id into v_id from inv_suppliers where id = p_id and org_id = v_org for update;
    if v_id is null then
      return jsonb_build_object('ok', false, 'reason', 'not_found', 'message', '找不到這個供應商');
    end if;
  end if;
  update inv_suppliers
     set name = v_name,
         full_name    = nullif(left(btrim(coalesce(d->>'full_name', '')), 80), ''),
         tax_id       = v_tax,
         contact      = nullif(left(btrim(coalesce(d->>'contact', '')), 30), ''),
         phone        = nullif(left(btrim(coalesce(d->>'phone', '')), 30), ''),
         line_id      = nullif(left(btrim(coalesce(d->>'line_id', '')), 40), ''),
         address      = nullif(left(btrim(coalesce(d->>'address', '')), 120), ''),
         order_via    = v_via,
         delivery_days = v_days,
         lead_days    = v_lead,
         min_order    = v_min,
         pay_terms    = v_terms,
         pay_days     = v_pdays,
         pay_methods  = v_methods,
         bank_name    = nullif(left(btrim(coalesce(d->>'bank_name', '')), 40), ''),
         bank_branch  = nullif(left(btrim(coalesce(d->>'bank_branch', '')), 40), ''),
         bank_account = nullif(left(regexp_replace(coalesce(d->>'bank_account', ''), '\s', '', 'g'), 30), ''),
         bank_holder  = nullif(left(btrim(coalesce(d->>'bank_holder', '')), 60), ''),
         voucher      = v_vch,
         note         = nullif(left(btrim(coalesce(d->>'note', '')), 200), ''),
         is_active    = coalesce((d->>'active')::boolean, is_active),
         updated_by_staff_id = v_staff, updated_at = now()
   where id = v_id;
  return jsonb_build_object('ok', true, 'id', v_id, 'created', p_id is null);
end $$;

-- ============================================================
-- 驗證（單一 SELECT；行為重跑 sql/checks/2026-12-11_驗供應商資料擴充.sql）
-- ============================================================
select
  (select case when count(*) filter (where column_name = 'pay_methods') = 1 and count(*) filter (where column_name = 'pay_method') = 0 then '✅' else '🔴' end
     from information_schema.columns where table_schema = 'public' and table_name = 'inv_suppliers') as "① 付款方式改成可複選的欄位、舊欄位刪掉",
  (select case when pg_get_constraintdef(oid) ~ 'on_receipt' and pg_get_constraintdef(oid) !~ '''cod''' then '✅' else '🔴 ' || pg_get_constraintdef(oid) end
     from pg_constraint where conrelid = 'public.inv_suppliers'::regclass and conname = 'inv_suppliers_pay_terms_check') as "② 付款條件只剩當場付清與月結",
  (select case when count(*) = 1 and bool_and(has_function_privilege('authenticated', oid, 'execute')) and not bool_or(has_function_privilege('anon', oid, 'execute'))
               then '✅' else '🔴 ' || count(*) || ' 版' end
     from pg_proc where pronamespace = 'public'::regnamespace and proname = 'admin_inv_supplier_save_tx') as "③ 存供應商還是一個版本、後台叫得到",
  (select case when d ~ '''pay_methods''' and d !~ 'p\.pay_method[^s]' and d ~ '''delivery_days''' and d ~ '''backfill_n''' then '✅' else '🔴' end
     from (select pg_get_functiondef('public.admin_inv_overview_tx'::regproc) d) x) as "④ 總覽改回付款方式的清單（其他鍵都還在）",
  (select coalesce(string_agg(name || '：' || coalesce(pay_terms, '—') || '／' || coalesce(array_to_string(pay_methods, '＋'), '—'), '、'), '—')
     from inv_suppliers) as "⑤ 既有供應商搬過來的樣子";
