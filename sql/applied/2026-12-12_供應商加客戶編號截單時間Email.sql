-- 2026-12-12 供應商加「客戶編號」「幾點前叫貨」「Email」
--
-- 使用者：「不是通常要有客戶編號嗎」—— 廠商給我們店的編號，叫貨報這個號碼對方才查得到
--   （NetSuite 供應商的 Account Number、QuickBooks 供應商的 Account no. 就是這一格；NetSuite 會印在採購單上）。
--
-- · 跟著「店」：每間店送貨地點不同，廠商給的編號也不同 ⇒ inv_suppliers.customer_nos 存 { 門市 id: 編號 }，畫面看上方選的那間店
-- · admin_inv_overview_tx      suppliers 每家多回 customer_no（p_store 那間店的）
-- · admin_inv_supplier_save_tx p_data 多收 store_id ＋ customer_no：只改那間店的編號，空白＝拿掉；沒送就不動（舊版前端不受影響）
-- · 同日使用者：「供應商資料你盤點目前，看有沒有漏掉什麼常用的」⇒ 對過鼎新 A1／B2、Odoo、Square、Supy 之後再補兩格：
--   order_cutoff 幾點前叫貨（過了就趕不上這一趟）、email（收對帳單與電子發票）。沒送就不動
-- · 兩支簽名都不變（create or replace），授權不會掉；函式內容用「找到剛好一處才換」的方式改，對不上就整份失敗、什麼都不留
-- · ② 起的行為測試在子交易裡跑，跑完退掉，不留任何資料

alter table public.inv_suppliers add column if not exists customer_nos jsonb not null default '{}'::jsonb;
alter table public.inv_suppliers add column if not exists order_cutoff time;
alter table public.inv_suppliers add column if not exists email text;
comment on column public.inv_suppliers.order_cutoff is '幾點前叫貨才趕得上（台北時間）';
comment on column public.inv_suppliers.email is '廠商的 Email（對帳單、電子發票）';
comment on column public.inv_suppliers.customer_nos is '廠商給我們的客戶編號，{ 門市 id: 編號 }；每間店各自一個';

do $migi$
declare
  v text;
  a text;
begin
  if not exists (select 1 from pg_constraint where conname = 'inv_suppliers_customer_nos_obj') then
    alter table public.inv_suppliers add constraint inv_suppliers_customer_nos_obj check (jsonb_typeof(customer_nos) = 'object');
  end if;

  -- 讀
  v := pg_get_functiondef('public.admin_inv_overview_tx(uuid)'::regprocedure);
  if v !~ 'customer_nos' then
    a := $a$'order_via', p.order_via,$a$;
    if (length(v) - length(replace(v, a, ''))) / length(a) <> 1 then raise exception 'overview 對不上，沒有改'; end if;
    execute replace(v, a, a || $b$ 'customer_no', p.customer_nos ->> p_store::text, 'order_cutoff', to_char(p.order_cutoff, 'HH24:MI'), 'email', p.email,$b$);
  end if;

  -- 存
  v := pg_get_functiondef('public.admin_inv_supplier_save_tx(uuid, jsonb)'::regprocedure);
  if v !~ 'customer_nos' then
    a := 'order_via    = v_via,';
    if (length(v) - length(replace(v, a, ''))) / length(a) <> 1 then raise exception 'supplier_save 對不上，沒有改'; end if;
    execute replace(v, a, a || $b$
         -- 客戶編號跟著店：只改送來的那間店；空白＝拿掉；沒送或不是自己機構的店就不動
         customer_nos = case
           when d ? 'customer_no' and exists (select 1 from stores st where st.id::text = d->>'store_id' and st.org_id = v_org and st.deleted_at is null)
           then case when nullif(btrim(coalesce(d->>'customer_no', '')), '') is null then customer_nos - (d->>'store_id')
                     else customer_nos || jsonb_build_object(d->>'store_id', left(btrim(d->>'customer_no'), 30)) end
           else customer_nos end,
         order_cutoff = case when not d ? 'order_cutoff' then order_cutoff
                             when d->>'order_cutoff' ~ '^([01][0-9]|2[0-3]):[0-5][0-9]$' then (d->>'order_cutoff')::time end,
         email        = case when d ? 'email' then nullif(left(btrim(coalesce(d->>'email', '')), 80), '') else email end,$b$);
  end if;
end $migi$;

-- ── 行為測試：子交易裡造一家供應商，跑完退掉 ─────────────────────
do $t$
declare
  v_s01 text := '22222222-2222-2222-2222-222222222222';
  v_s02 text := '931cd0ee-b6bd-4fc5-9f25-16d618d6994a';
  v_uid uuid := (select auth_uid from staff where role in ('owner', 'hq') and auth_uid is not null and deleted_at is null order by role desc limit 1);
  v_id  uuid;
  r     jsonb;
  v_msg text := '';
  v_get text;
begin
  begin
    perform set_config('request.jwt.claims', json_build_object('sub', v_uid, 'role', 'authenticated')::text, true);
    r := public.admin_inv_supplier_save_tx(null, jsonb_build_object('name', '客戶編號測試行', 'store_id', v_s01, 'customer_no', ' A-001 ',
                                                                       'order_cutoff', '15:30', 'email', ' order@example.com '));
    v_id := (r->>'id')::uuid;
    if v_id is null then raise exception '測試供應商建不起來：%', r; end if;
    perform public.admin_inv_supplier_save_tx(v_id, jsonb_build_object('name', '客戶編號測試行', 'store_id', v_s02, 'customer_no', 'B-002'));

    select s->>'customer_no' into v_get from jsonb_array_elements(public.admin_inv_overview_tx(v_s01::uuid)->'suppliers') s where s->>'id' = v_id::text;
    v_msg := v_msg || case when v_get = 'A-001' then '✅' else '🔴 ' || coalesce(v_get, '空的') end || ' 自由店讀到自己的編號（前後空白去掉）';
    select s->>'customer_no' into v_get from jsonb_array_elements(public.admin_inv_overview_tx(v_s02::uuid)->'suppliers') s where s->>'id' = v_id::text;
    v_msg := v_msg || '　' || case when v_get = 'B-002' then '✅' else '🔴 ' || coalesce(v_get, '空的') end || ' 前鎮店讀到自己的、沒有互相蓋掉';

    select concat_ws('/', s->>'order_cutoff', s->>'email') into v_get from jsonb_array_elements(public.admin_inv_overview_tx(v_s01::uuid)->'suppliers') s where s->>'id' = v_id::text;
    v_msg := v_msg || '　' || case when v_get = '15:30/order@example.com' then '✅' else '🔴 ' || coalesce(v_get, '空的') end || ' 截單時間與 Email 存得進去、讀得出來';

    perform public.admin_inv_supplier_save_tx(v_id, jsonb_build_object('name', '客戶編號測試行'));
    v_msg := v_msg || '　' || case when (select customer_nos ->> v_s01 = 'A-001' and order_cutoff = '15:30' and email is not null from inv_suppliers where id = v_id) then '✅' else '🔴' end || ' 舊版前端沒送就不動';
    perform public.admin_inv_supplier_save_tx(v_id, jsonb_build_object('name', '客戶編號測試行', 'store_id', v_s01, 'customer_no', ''));
    v_msg := v_msg || '　' || case when (select customer_nos from inv_suppliers where id = v_id) = jsonb_build_object(v_s02, 'B-002') then '✅' else '🔴' end || ' 清空只拿掉那間店的';
    raise exception 'migi_rollback';
  exception when others then
    if sqlerrm <> 'migi_rollback' then v_msg := v_msg || '　🔴 ' || sqlerrm; end if;
  end;
  perform set_config('migi.t', v_msg, true);
end $t$;

-- ── 驗證（單一 SELECT）────────────────────────────────────────
select '① 欄位與兩支函式都改到' as "檢查",
       case when (select count(*) from pg_proc where pronamespace = 'public'::regnamespace and prokind = 'f'
                   and proname in ('admin_inv_overview_tx', 'admin_inv_supplier_save_tx') and prosrc ~ 'customer_nos') = 2
             and exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'inv_suppliers' and column_name = 'customer_nos')
             and (select count(*) from information_schema.columns where table_schema = 'public' and table_name = 'inv_suppliers' and column_name in ('order_cutoff', 'email')) = 2
            then '✅' else '🔴' end as "結果"
union all
select '② 行為', coalesce(nullif(current_setting('migi.t', true), ''), '🔴 沒有訊息')
union all
select '③ 授權沒變：登入的人可以、沒登入的不行', case when bool_and(has_function_privilege('authenticated', p.oid, 'execute') and not has_function_privilege('anon', p.oid, 'execute')) and count(*) = 2
            then '✅ 各一個版本' else '🔴' end
  from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('admin_inv_overview_tx', 'admin_inv_supplier_save_tx')
union all
select '④ 測試資料沒有留下', case when not exists (select 1 from inv_suppliers where name = '客戶編號測試行') then '✅' else '🔴' end
order by 1;
