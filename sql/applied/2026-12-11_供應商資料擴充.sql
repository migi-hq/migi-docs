-- ============================================================
-- 2026-12-11 供應商資料擴充（使用者：「建廠商資料感覺很陽春，不是還會有統編或其他嗎？參考世界級系統」）
--
-- 原本只有名稱、聯絡人、電話、備註（送貨日、月結都寫在備註裡 ⇒ 系統讀不到）。
-- 照世界級系統的供應商主檔（SAP、NetSuite、QuickBooks、MarketMan）分四塊，只留一間店用得到的：
--   基本    名稱（平常叫的）、公司全名（發票上的抬頭）、統一編號（8 碼，檢查碼不對就擋）
--   聯絡    聯絡人、電話、LINE、地址
--   叫貨    叫貨方式、送貨日（週幾）、叫貨後幾天到、最低訂購金額
--   付款    付款條件（當場付現／貨到付款／月結幾天）、付款方式（現金／匯款）、匯款帳戶、通常給什麼憑證
-- 刻意不做：多位聯絡人、信用額度、供應商評等、合約價目表、供應商入口網站（那些要有專人維護）。
--
-- 有人讀的地方（不是填好看的）：
--   · 開採購單選了供應商 ⇒ 前端顯示送貨日、最低訂購金額、幾天到（admin_inv_overview_tx 多回這些欄位）
--   · 進貨單沒打發票號碼 ⇒ 每月費用那一筆的憑證照供應商的設定記「收據」或「沒有憑證」（入庫函式換一行）
--   · 付款條件、匯款帳戶：之後「應付與付款排程」讀
-- 匯款帳戶只回給老闆與總部（店長看得到供應商，但看不到帳戶）。
--
-- admin_inv_supplier_save_tx 改簽名：(p_id, p_data jsonb) —— 欄位多了，用一包 JSON 收，之後加欄位不用再改簽名。
--   ⇒ 先 DROP 舊的 6 個參數那一版，結尾補 GRANT。
--   🔴 跑完這一份到前端新版上線之間（幾分鐘），線上舊版的供應商頁存不了（叫不到舊簽名）。
-- 線上 12-11 查過：供應商 1 家（使用者自己建的），舊欄位原封不動。
-- ============================================================

alter table public.inv_suppliers add column if not exists full_name     text check (char_length(full_name) <= 80);
alter table public.inv_suppliers add column if not exists tax_id        text check (tax_id ~ '^[0-9]{8}$');
alter table public.inv_suppliers add column if not exists line_id       text check (char_length(line_id) <= 40);
alter table public.inv_suppliers add column if not exists address       text check (char_length(address) <= 120);
alter table public.inv_suppliers add column if not exists order_via     text check (order_via in ('line', 'phone', 'visit', 'web', 'self'));
alter table public.inv_suppliers add column if not exists delivery_days smallint[] check (delivery_days <@ array[0, 1, 2, 3, 4, 5, 6]::smallint[]);
alter table public.inv_suppliers add column if not exists lead_days     integer check (lead_days between 0 and 60);
alter table public.inv_suppliers add column if not exists min_order     bigint check (min_order >= 0);
alter table public.inv_suppliers add column if not exists pay_terms     text check (pay_terms in ('cash', 'cod', 'monthly'));
alter table public.inv_suppliers add column if not exists pay_days      integer check (pay_days between 1 and 180);
alter table public.inv_suppliers add column if not exists pay_method    text check (pay_method in ('cash', 'transfer'));
alter table public.inv_suppliers add column if not exists bank_name     text check (char_length(bank_name) <= 40);
alter table public.inv_suppliers add column if not exists bank_branch   text check (char_length(bank_branch) <= 40);
alter table public.inv_suppliers add column if not exists bank_account  text check (char_length(bank_account) <= 30);
alter table public.inv_suppliers add column if not exists bank_holder   text check (char_length(bank_holder) <= 60);
alter table public.inv_suppliers add column if not exists voucher       text check (voucher in ('invoice', 'receipt', 'none'));
comment on column public.inv_suppliers.name          is '平常叫的名字（清單、進貨單上顯示）';
comment on column public.inv_suppliers.full_name     is '公司全名（發票上的抬頭）';
comment on column public.inv_suppliers.order_via     is '叫貨方式：line／phone／visit 業務到店／web 網站／self 自己去買';
comment on column public.inv_suppliers.delivery_days is '送貨日：0 週日 … 6 週六';
comment on column public.inv_suppliers.pay_terms     is '付款條件：cash 當場付現／cod 貨到付款／monthly 月結（pay_days 天）';
comment on column public.inv_suppliers.voucher       is '通常給什麼憑證：invoice 統一發票／receipt 收據／none 沒有憑證。進貨單沒打發票號碼時，每月費用照這個記';

-- ── 內部：統一編號檢查碼 ─────────────────────────────────────
--   8 碼各乘 1,2,1,2,1,2,4,1，乘積的十位數與個位數相加，全部加總能被 5 整除（財政部 2023 年起的新規則，舊規則是 10）；
--   第 7 碼是 7 的話，總和加 1 能被 5 整除也算對。
create or replace function public._tw_tax_id_ok(p text)
returns boolean language sql immutable set search_path to 'public' as $$
  select case when p !~ '^[0-9]{8}$' then false else (
    select (s.total % 5 = 0) or (substr(p, 7, 1) = '7' and (s.total + 1) % 5 = 0)
      from (select sum((d * w) / 10 + (d * w) % 10) as total
              from (select substr(p, i, 1)::int as d, (array[1, 2, 1, 2, 1, 2, 4, 1])[i] as w from generate_series(1, 8) i) x) s) end;
$$;
revoke execute on function public._tw_tax_id_ok(text) from public, anon, authenticated;

-- ── 存供應商（改簽名）──────────────────────────────────────────
-- p_data 的鍵：name, full_name, tax_id, contact, phone, line_id, address, order_via, delivery_days [0..6], lead_days, min_order,
--              pay_terms, pay_days, pay_method, bank_name, bank_branch, bank_account, bank_holder, voucher, note, active
drop function if exists public.admin_inv_supplier_save_tx(uuid, text, text, text, text, boolean);
create or replace function public.admin_inv_supplier_save_tx(p_id uuid, p_data jsonb)
returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare
  v_org    uuid := public.current_org_id();
  v_staff  uuid := (select staff_id from public.current_staff());
  d        jsonb := coalesce(p_data, '{}'::jsonb);
  v_name   text := btrim(coalesce(d->>'name', ''));
  v_tax    text := nullif(regexp_replace(coalesce(d->>'tax_id', ''), '[\s-]', '', 'g'), '');
  v_via    text := nullif(d->>'order_via', '');
  v_terms  text := nullif(d->>'pay_terms', '');
  v_method text := nullif(d->>'pay_method', '');
  v_vch    text := nullif(d->>'voucher', '');
  v_days   smallint[];
  v_lead   numeric := nullif(d->>'lead_days', '')::numeric;
  v_min    numeric := nullif(d->>'min_order', '')::numeric;
  v_pdays  numeric := nullif(d->>'pay_days', '')::numeric;
  v_id     uuid;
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
  if v_terms is not null and v_terms not in ('cash', 'cod', 'monthly') then
    return jsonb_build_object('ok', false, 'reason', 'bad_pay_terms', 'message', '不認得的付款條件');
  end if;
  if v_method is not null and v_method not in ('cash', 'transfer') then
    return jsonb_build_object('ok', false, 'reason', 'bad_pay_method', 'message', '不認得的付款方式');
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
         pay_method   = v_method,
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
revoke execute on function public.admin_inv_supplier_save_tx(uuid, jsonb) from public, anon;
grant  execute on function public.admin_inv_supplier_save_tx(uuid, jsonb) to authenticated;

-- ── 兩支大函式各換一行（撈線上版；找不到那一行就整份失敗，已經改過就跳過）──────────
create or replace function pg_temp.migi_patch(p_fn text, p_marker text, p_old text, p_new text)
returns void language plpgsql as $f$
declare
  v_def text := pg_get_functiondef(p_fn::regproc);
  v_n   int;
begin
  if position(p_marker in v_def) > 0 then
    return;
  end if;
  v_n := (length(v_def) - length(replace(v_def, p_old, ''))) / length(p_old);
  if v_n <> 1 then
    raise exception '改不了 %：要換的那一行找到 % 處（應該剛好 1 處）：%', p_fn, v_n, left(p_old, 60);
  end if;
  execute replace(v_def, p_old, p_new);
end $f$;

do $do$
begin
  -- 庫存總覽：供應商多回新欄位；匯款帳戶只給老闆與總部
  perform pg_temp.migi_patch('public.admin_inv_overview_tx', '''delivery_days''',
    $t$'note', p.note, 'active', p.is_active,$t$,
    $t$'note', p.note, 'active', p.is_active,
                                                   'full_name', p.full_name, 'tax_id', p.tax_id, 'line_id', p.line_id, 'address', p.address,
                                                   'order_via', p.order_via, 'delivery_days', coalesce(to_jsonb(p.delivery_days), '[]'::jsonb),
                                                   'lead_days', p.lead_days, 'min_order', p.min_order,
                                                   'pay_terms', p.pay_terms, 'pay_days', p.pay_days, 'pay_method', p.pay_method, 'voucher', p.voucher,
                                                   'bank', case when public.can('finance.write') then jsonb_build_object(
                                                             'name', p.bank_name, 'branch', p.bank_branch, 'account', p.bank_account, 'holder', p.bank_holder) end,$t$);

  -- 入庫：沒打發票號碼 ⇒ 每月費用的憑證照供應商的設定（收據／沒有憑證）；設成統一發票卻沒打號碼的照舊留空（＝還缺憑證）
  perform pg_temp.migi_patch('public.admin_inv_receipt_post_tx', 's.voucher in (''receipt'', ''none'')',
    $t$case when nullif(btrim(coalesce(p_invoice_no, '')), '') is not null then 'invoice' end, v_staff, v_staff)$t$,
    $t$case when nullif(btrim(coalesce(p_invoice_no, '')), '') is not null then 'invoice'
                 else (select s.voucher from inv_suppliers s where s.id = p_supplier and s.voucher in ('receipt', 'none')) end, v_staff, v_staff)$t$);
end $do$;

-- ============================================================
-- 驗證（單一 SELECT；行為另外跑 sql/checks/2026-12-11_驗供應商資料擴充.sql）
-- ============================================================
select
  (select case when count(*) = 16 then '✅' else '🔴 ' || count(*) || '/16' end from information_schema.columns
    where table_schema = 'public' and table_name = 'inv_suppliers'
      and column_name in ('full_name', 'tax_id', 'line_id', 'address', 'order_via', 'delivery_days', 'lead_days', 'min_order', 'pay_terms', 'pay_days',
                          'pay_method', 'bank_name', 'bank_branch', 'bank_account', 'bank_holder', 'voucher')) as "① 供應商 16 個新欄位",
  (select case when count(*) = 1 and max(pg_get_function_identity_arguments(oid)) = 'p_id uuid, p_data jsonb' then '✅'
               else '🔴 ' || count(*) || ' 版：' || coalesce(string_agg(pg_get_function_identity_arguments(oid), ' ／ '), '') end
     from pg_proc where pronamespace = 'public'::regnamespace and proname = 'admin_inv_supplier_save_tx') as "② 存供應商只剩新簽名一個版本",
  (select case when has_function_privilege('authenticated', oid, 'execute') and not has_function_privilege('anon', oid, 'execute') then '✅' else '🔴' end
     from pg_proc where pronamespace = 'public'::regnamespace and proname = 'admin_inv_supplier_save_tx') as "③ 後台叫得到、沒登入的叫不到",
  -- 統編檢查碼：兩個真的統編要過（22099131、04541302），改一碼的、長度不對的、有字母的要擋
  (select case when public._tw_tax_id_ok('22099131') and public._tw_tax_id_ok('04541302')
                and not public._tw_tax_id_ok('22099132') and not public._tw_tax_id_ok('2209913') and not public._tw_tax_id_ok('2209913A')
                and not has_function_privilege('authenticated', 'public._tw_tax_id_ok(text)', 'execute')
               then '✅' else '🔴' end) as "④ 統編檢查碼：對的過、錯的擋",
  (select case when d ~ '''delivery_days''' and d ~ '''bank'', case when public\.can' and d ~ '''backfill_n''|''po_tolerance''' then '✅' else '🔴' end
     from (select pg_get_functiondef('public.admin_inv_overview_tx'::regproc) d) x) as "⑤ 總覽多回供應商新欄位、帳戶只給老闆與總部",
  (select case when d ~ 's\.voucher in \(''receipt'', ''none''\)' and d ~ '''need_po''' then '✅' else '🔴' end
     from (select pg_get_functiondef('public.admin_inv_receipt_post_tx'::regproc) d) x) as "⑥ 入庫的憑證照供應商設定（店長的擋牆還在）",
  (select count(*) || ' 家，舊欄位：' || coalesce(string_agg(name || '／' || coalesce(contact, '—'), '、'), '—') from inv_suppliers) as "⑦ 既有供應商沒被動到";
