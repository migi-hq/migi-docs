-- 2026-12-17 進貨單入庫之後，收貨日與備註也能改（使用者：「應該要可以修改，例如補發票」「收貨日跟備註也要能改」）
--
-- 在此之前入庫後只開放發票號碼一格。這一份加：
--   ① inv_receipts 記「誰、什麼時候改過」（edited_at／edited_by_staff_id）
--   ② admin_inv_receipt_edit_tx(進貨單, 收貨日, 備註)
--      · 收貨日改了 ⇒ 這張記到每月費用的那幾筆日期跟著改（費用記在收貨日那個月）
--      · 庫存異動流水不改：那張表只增不改（觸發器擋），流水記的是當初入庫那一刻
--      · 擋：作廢的、已經登記在月結帳單裡的（帳單是照月份收的）、改到未來、改到退貨日之後
--      · 不擋早於採購單開單日：補開的採購單本來就會這樣
--   ③ admin_inv_receipt_tx 多回 edited_at、edited_by，卡片上寫「某某 改過」
--
-- 權限同補發票：總部、老闆、這間店的店長（_inv_can）

alter table public.inv_receipts
  add column if not exists edited_at timestamptz,
  add column if not exists edited_by_staff_id uuid references public.staff(id);

comment on column public.inv_receipts.edited_at is '入庫之後最後一次改收貨日或備註的時間（發票號碼不算）';
comment on column public.inv_receipts.edited_by_staff_id is '入庫之後最後一次改收貨日或備註的人';

create or replace function public.admin_inv_receipt_edit_tx(p_id uuid, p_date date, p_note text)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_org   uuid := public.current_org_id();
  v_staff uuid := (select staff_id from public.current_staff());
  v_today date := (now() at time zone 'Asia/Taipei')::date;
  v_note  text := nullif(btrim(coalesce(p_note, '')), '');
  r       inv_receipts%rowtype;
begin
  select * into r from inv_receipts where id = p_id and org_id = v_org for update;
  if not found then
    return jsonb_build_object('ok', false, 'reason', 'not_found', 'message', '找不到這張進貨單');
  end if;
  if not public._inv_can(r.store_id) then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部與這間店的店長可以修改進貨單');
  end if;
  if r.status <> 'posted' then
    return jsonb_build_object('ok', false, 'reason', 'void', 'message', '這張已經作廢了，不能修改');
  end if;
  if p_date is null or p_date > v_today or p_date < date '2015-01-01' then
    return jsonb_build_object('ok', false, 'reason', 'bad_date', 'message', '收貨日不能是未來的日子');
  end if;
  if char_length(v_note) > 200 then
    return jsonb_build_object('ok', false, 'reason', 'too_long', 'message', '備註最多 200 個字');
  end if;

  if p_date <> r.received_on then
    if r.bill_id is not null then
      return jsonb_build_object('ok', false, 'reason', 'in_bill', 'message', '這張已經登記在月結帳單裡，收貨日不能改；要改請先到「應付與付款排程」把它從帳單拿掉');
    end if;
    if exists (select 1 from inv_returns x where x.receipt_id = p_id and x.status = 'posted' and x.returned_on < p_date) then
      return jsonb_build_object('ok', false, 'reason', 'after_return', 'message', '這張有退貨，收貨日不能晚於退貨那天');
    end if;
  end if;

  if p_date = r.received_on and v_note is not distinct from r.note then
    return jsonb_build_object('ok', true, 'changed', false);
  end if;

  update inv_receipts
     set received_on = p_date, note = v_note, edited_at = now(), edited_by_staff_id = v_staff
   where id = p_id;

  if p_date <> r.received_on then
    update fin_entries
       set entry_date = p_date, updated_by_staff_id = v_staff, updated_at = now()
     where receipt_id = p_id and return_id is null and deleted_at is null;
  end if;

  return jsonb_build_object('ok', true, 'changed', true, 'date_changed', p_date <> r.received_on);
end $function$;

revoke execute on function public.admin_inv_receipt_edit_tx(uuid, date, text) from public, anon;
grant  execute on function public.admin_inv_receipt_edit_tx(uuid, date, text) to authenticated;

-- ③ 進貨單明細多回 edited_at／edited_by（抓線上版本換一段，先去掉 \r）
do $$
declare
  v_def text := replace(pg_get_functiondef('public.admin_inv_receipt_tx'::regproc), chr(13), '');
  v_old text := '''created_at'', r.created_at),';
  v_new text := '''created_at'', r.created_at, ''edited_at'', r.edited_at,'
             || ' ''edited_by'', (select name from staff where id = r.edited_by_staff_id)),';
begin
  if position(v_new in v_def) > 0 then
    return;  -- 已經換過
  end if;
  if (length(v_def) - length(replace(v_def, v_old, ''))) / length(v_old) <> 1 then
    perform set_config('migi.edit_msg', '🔴 admin_inv_receipt_tx 找不到要換的那一段（或不只一處），沒有改', true);
    return;
  end if;
  execute replace(v_def, v_old, v_new);
end $$;

-- 驗證（單一 SELECT）
select
  (select count(*) = 2 from information_schema.columns
    where table_schema = 'public' and table_name = 'inv_receipts' and column_name in ('edited_at', 'edited_by_staff_id')) as "① 兩個欄位在",
  (select count(*) = 1 from pg_proc where proname = 'admin_inv_receipt_edit_tx' and pronamespace = 'public'::regnamespace) as "② 修改函式只有一個版本",
  has_function_privilege('authenticated', 'public.admin_inv_receipt_edit_tx(uuid, date, text)', 'execute') as "③ 登入的人叫得動",
  not has_function_privilege('anon', 'public.admin_inv_receipt_edit_tx(uuid, date, text)', 'execute') as "④ 沒登入叫不動",
  (pg_get_functiondef('public.admin_inv_receipt_tx'::regproc) like '%''edited_by''%') as "⑤ 明細回傳改過的人",
  coalesce(nullif(current_setting('migi.edit_msg', true), ''), '✅ 沒有錯誤訊息') as "⑥ 訊息";
