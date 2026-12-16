-- ============================================================
-- 2026-12-16 訂閱改成設定「每月幾號扣款」，下次扣款日系統自己算；YouTube 改成每月 1 號
--
-- 使用者：「應該不是下次扣款日，而是設定每月扣款日，然後系統自動顯示下次扣款日」
--   月繳選每月幾號；年繳選每年幾月幾號。31 ＝ 月底（小月落在最後一天）
--   改扣款日時，這一期已經扣過就從下一期開始，不會一個月記兩筆
--   最晚取消日只有年繳有，改成填「要提前幾天取消」（cancel_by ＝ 下次扣款日往前推，每年自己往後移）
-- 使用者：「YouTube 每月固定 1 號收，從 2024/08/01 到現在都是」
--   過去 29 筆一個月剛好一筆，各搬到同一個月的 1 號；月份、金額不變 ⇒ 每月損益不受影響
-- 簽名都沒變（畫面多送 day、month、cancel_days 三格；舊版畫面送 next_on 照樣能存）。可以重跑。
-- ============================================================

-- ── 一、存檔：下次扣款日在後端算 ──
create or replace function public.admin_sub_save_tx(p_id uuid, p_data jsonb) returns jsonb
language plpgsql security definer set search_path to 'public' as $f$
declare
  v_org uuid := public.current_org_id();
  v_staff uuid := (select staff_id from public.current_staff());
  v_today date := (now() at time zone 'Asia/Taipei')::date;
  o subscriptions%rowtype;
  v_name text := btrim(coalesce(p_data->>'name', ''));
  v_store uuid := nullif(p_data->>'store_id', '')::uuid;
  v_owner uuid := nullif(p_data->>'owner_id', '')::uuid;
  v_card uuid := nullif(p_data->>'card_id', '')::uuid;
  v_cycle text := p_data->>'cycle';
  v_cur text := coalesce(nullif(p_data->>'currency', ''), 'TWD');
  v_amt numeric := round(nullif(p_data->>'amount', '')::numeric, 2);
  v_twd bigint := round(nullif(p_data->>'twd', '')::numeric)::bigint;
  v_next date := nullif(p_data->>'next_on', '')::date;
  v_cancel date := nullif(p_data->>'cancel_by', '')::date;
  v_code text := p_data->>'category_code';
  v_active boolean := coalesce((p_data->>'active')::boolean, true);
  v_d int := nullif(p_data->>'day', '')::int;                 -- 每月（每年那個月）幾號扣，31 ＝ 月底
  v_m int := nullif(p_data->>'month', '')::int;               -- 年繳：幾月
  v_early int := nullif(p_data->>'cancel_days', '')::int;     -- 年繳：要提前幾天取消
  v_day int; v_id uuid;
begin
  if not coalesce(public.can('finance.write'), false) then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部與執行長可以改訂閱與月費');
  end if;
  if p_id is not null then
    select * into o from subscriptions where id = p_id and org_id = v_org for update;
    if not found then return jsonb_build_object('ok', false, 'reason', 'not_found', 'message', '找不到這項訂閱，請重新整理'); end if;
  end if;
  if v_name = '' then return jsonb_build_object('ok', false, 'reason', 'no_name', 'message', '名稱要填'); end if;
  if v_cycle is null or v_cycle not in ('month', 'year') then return jsonb_build_object('ok', false, 'reason', 'bad_cycle', 'message', '請選月繳或年繳'); end if;
  if v_cur not in ('TWD', 'USD', 'JPY', 'EUR') then return jsonb_build_object('ok', false, 'reason', 'bad_currency', 'message', '沒有這個幣別'); end if;
  if v_cur = 'TWD' then v_amt := round(v_amt); v_twd := v_amt::bigint; end if;
  if v_amt is null or v_amt <= 0 or v_twd is null or v_twd <= 0 then return jsonb_build_object('ok', false, 'reason', 'bad_amount', 'message', '金額要大於 0'); end if;
  -- 🆕 12-16 設定「每月幾號」（年繳：每年幾月幾號），下次扣款日在這裡算，不用人填
  if p_data ? 'day' then
    if v_d is null or v_d not between 1 and 31 or (v_cycle = 'year' and (v_m is null or v_m not between 1 and 12)) then
      return jsonb_build_object('ok', false, 'reason', 'no_day', 'message', case v_cycle when 'year' then '請選每年幾月幾號扣款' else '請選每月幾號扣款' end);
    end if;
    if v_early not between 0 and 180 then return jsonb_build_object('ok', false, 'reason', 'bad_early', 'message', '提前取消的天數要在 0 到 180 之間'); end if;
    if o.id is not null and o.is_active and v_active and o.cycle = v_cycle and o.anchor_day = v_d and (v_cycle = 'month' or extract(month from o.next_on) = v_m) then
      v_next := o.next_on;   -- 扣款日沒改
    elsif o.id is not null and not v_active then
      v_next := o.next_on;   -- 取消訂閱：日期不動
    else
      v_next := public._month_day(case v_cycle when 'year' then make_date(extract(year from v_today)::int, v_m, 1) else date_trunc('month', v_today)::date end, v_d);
      if v_next < v_today then v_next := public._sub_next(v_next, v_cycle, v_d); end if;
      -- 這一期（這個月、這一年）已經扣過 ⇒ 從下一期開始，不會一個月記兩筆
      if exists (select 1 from sub_charges c where c.sub_id = o.id and (c.charge_on = v_next
                   or (c.deleted_at is null and date_trunc(v_cycle, c.charge_on) = date_trunc(v_cycle, v_next)))) then
        v_next := public._sub_next(v_next, v_cycle, v_d);
      end if;
    end if;
    v_cancel := case when v_cycle = 'year' then v_next - v_early end;
  end if;
  if v_next is null then return jsonb_build_object('ok', false, 'reason', 'no_next', 'message', '下次扣款日要填'); end if;
  -- 以前的日期會讓系統把過去的每一期都補記一遍 ⇒ 新增、改日期、重新訂閱時只能填今天以後
  if v_active and v_next < v_today and (o.id is null or o.next_on <> v_next or not o.is_active) then
    return jsonb_build_object('ok', false, 'reason', 'past', 'message', '下次扣款日要填今天或之後');
  end if;
  if v_cancel > v_next then return jsonb_build_object('ok', false, 'reason', 'bad_cancel', 'message', '最晚取消日要在下次扣款日之前'); end if;
  if v_store is not null and not exists (select 1 from stores where id = v_store and org_id = v_org and deleted_at is null and not coalesce(is_virtual, false)) then
    return jsonb_build_object('ok', false, 'reason', 'bad_store', 'message', '找不到這間門市'); end if;
  if v_owner is not null and not exists (select 1 from staff where id = v_owner and org_id = v_org) then
    return jsonb_build_object('ok', false, 'reason', 'bad_owner', 'message', '找不到這位負責人'); end if;
  if v_card is not null and not exists (select 1 from pay_cards where id = v_card and org_id = v_org) then
    return jsonb_build_object('ok', false, 'reason', 'bad_card', 'message', '找不到這張卡片'); end if;
  if not exists (select 1 from fin_categories where code = v_code and kind = 'expense' and not is_group and code not like 'cogs%' and (is_active or code = o.category_code)) then
    return jsonb_build_object('ok', false, 'reason', 'bad_category', 'message', '請選一個費用細項'); end if;
  v_day := coalesce(v_d, case when o.next_on = v_next then o.anchor_day else extract(day from v_next)::int end);

  if p_id is null then
    insert into subscriptions (org_id, store_id, name, purpose, owner_staff_id, cycle, currency, amount, twd, next_on, anchor_day, cancel_by, card_id, account, url,
                               category_code, note, is_active, ended_on, created_by_staff_id, updated_by_staff_id)
    values (v_org, v_store, left(v_name, 60), nullif(btrim(p_data->>'purpose'), ''), v_owner, v_cycle, v_cur, v_amt, v_twd, v_next, v_day, v_cancel, v_card,
            nullif(btrim(p_data->>'account'), ''), nullif(btrim(p_data->>'url'), ''), v_code, nullif(btrim(p_data->>'note'), ''),
            v_active, case when not v_active then v_today end, v_staff, v_staff)
    returning id into v_id;
  else
    update subscriptions set store_id = v_store, name = left(v_name, 60), purpose = nullif(btrim(p_data->>'purpose'), ''), owner_staff_id = v_owner, cycle = v_cycle,
           currency = v_cur, amount = v_amt, twd = v_twd, next_on = v_next, anchor_day = v_day, cancel_by = v_cancel, card_id = v_card,
           account = nullif(btrim(p_data->>'account'), ''), url = nullif(btrim(p_data->>'url'), ''), category_code = v_code, note = nullif(btrim(p_data->>'note'), ''),
           is_active = v_active, ended_on = case when v_active then null else coalesce(o.ended_on, v_today) end, updated_by_staff_id = v_staff, updated_at = now()
     where id = p_id;
    v_id := p_id;
  end if;
  return jsonb_build_object('ok', true, 'id', v_id);
end $f$;

-- ── 二、清單多回「幾號扣」 ──
do $$
declare d text := pg_get_functiondef('public.admin_subs_tx()'::regprocedure); o text := '''next_on'', b.next_on, ''cancel_by'', b.cancel_by,';
begin
  if d ~ '''cancel_days''' then return; end if;   -- 已經加過
  if (length(d) - length(replace(d, o, ''))) / length(o) <> 1 then raise exception '要換的地方找不到'; end if;
  execute replace(d, o, o || ' ''day'', b.anchor_day, ''cancel_days'', b.next_on - b.cancel_by,');
end $$;

-- ── 三、YouTube 改成每月 1 號 ──
update public.fin_entries e
   set entry_date = date_trunc('month', e.entry_date)::date, updated_at = now()
  from public.sub_charges c join public.subscriptions b on b.id = c.sub_id
 where e.id = c.entry_id and b.name = 'YouTube Music Premium' and b.org_id = '11111111-1111-1111-1111-111111111111'
   and extract(day from e.entry_date) <> 1;

update public.sub_charges c
   set charge_on = date_trunc('month', c.charge_on)::date, updated_at = now()
  from public.subscriptions b
 where b.id = c.sub_id and b.name = 'YouTube Music Premium' and b.org_id = '11111111-1111-1111-1111-111111111111'
   and extract(day from c.charge_on) <> 1;

update public.subscriptions
   set next_on = date '2027-01-01', anchor_day = 1, updated_at = now()
 where name = 'YouTube Music Premium' and org_id = '11111111-1111-1111-1111-111111111111'
   and next_on = date '2027-01-13';

-- ── 四、行為測試：包在會還原的區塊裡，一筆都不留 ──
do $$
declare
  v_org uuid := '11111111-1111-1111-1111-111111111111'; t date := (now() at time zone 'Asia/Taipei')::date;
  k1 text := 'Utestday' || replace(gen_random_uuid()::text, '-', ''); m uuid; a uuid; b uuid; r jsonb; x jsonb; n1 date; n2 date; msg text := '';
  j jsonb := jsonb_build_object('cycle', 'month', 'currency', 'TWD', 'amount', 100, 'category_code', 'ops_software', 'store_id', '');
  yd date := ((now() at time zone 'Asia/Taipei')::date - 1); tm date := ((now() at time zone 'Asia/Taipei')::date + 1);
begin
  begin
    insert into members (org_id, display_name, line_user_id, is_test) values (v_org, '訂閱測試總部', k1, true) returning id into m;
    insert into staff (org_id, name, role, store_id, member_id) values (v_org, '訂閱測試總部', 'hq', null, m);
    perform set_config('request.jwt.claims', json_build_object('sub', gen_random_uuid(), 'role', 'authenticated', 'app_metadata', json_build_object('line_user_id', k1))::text, true);
    -- ⓐ 今天那一號 ⇒ 今天；昨天那一號 ⇒ 下個月
    a := (public.admin_sub_save_tx(null, j || jsonb_build_object('name', '訂閱測試甲', 'day', extract(day from t)::int))->>'id')::uuid;
    b := (public.admin_sub_save_tx(null, j || jsonb_build_object('name', '訂閱測試乙', 'day', extract(day from yd)::int))->>'id')::uuid;
    select next_on into n1 from subscriptions where id = a; select next_on into n2 from subscriptions where id = b;
    msg := msg || case when n1 = t and n2 > t and n2 <= t + 31 and extract(day from n2) = extract(day from yd) then '✅' else '🔴 ' || n1 || ' ' || n2 end || ' ⓐ 今天扣的從今天算，過了的算下個月' || chr(10);
    -- ⓑ 扣過這一期之後改日子 ⇒ 下個月開始，不會一個月兩筆
    perform public._sub_post(t);
    r := public.admin_sub_save_tx(a, j || jsonb_build_object('name', '訂閱測試甲', 'day', 31));
    select next_on into n1 from subscriptions where id = a;
    msg := msg || case when (r->>'ok')::boolean and n1 = public._month_day((date_trunc('month', t) + interval '1 month')::date, 31) and (select anchor_day from subscriptions where id = a) = 31
                       then '✅' else '🔴 ' || coalesce(r::text, '') || coalesce(n1::text, '') end || ' ⓑ 這個月扣過才改日子，從下個月開始；31 ＝ 月底' || chr(10);
    -- ⓒ 只改名字 ⇒ 下次扣款日不動
    r := public.admin_sub_save_tx(a, j || jsonb_build_object('name', '訂閱測試甲改名', 'day', 31));
    msg := msg || case when (select next_on from subscriptions where id = a) = n1 then '✅' else '🔴' end || ' ⓒ 只改名字，下次扣款日不動' || chr(10);
    -- ⓓ 年繳：昨天的月日 ⇒ 明年；提前 30 天取消；月繳沒有取消日
    r := public.admin_sub_save_tx(b, j || jsonb_build_object('name', '訂閱測試乙', 'cycle', 'year', 'month', extract(month from tm)::int, 'day', extract(day from tm)::int, 'cancel_days', 30));
    x := (select q from jsonb_array_elements(public.admin_subs_tx()->'subs') q where (q->>'id')::uuid = b);
    msg := msg || case when (r->>'ok')::boolean and (x->>'next_on')::date = tm and (x->>'cancel_days')::int = 30 and (x->>'day')::int = extract(day from tm)::int
                        and (select cancel_by is null from subscriptions where id = a)
                        and public.admin_sub_save_tx(b, j || jsonb_build_object('name', '訂閱測試乙', 'cycle', 'year', 'day', 5))->>'reason' = 'no_day'
                       then '✅' else '🔴 ' || coalesce(r::text, '') || coalesce(x::text, '') end || ' ⓓ 年繳選幾月幾號、提前 30 天取消；沒選月份擋下；月繳沒有取消日';
    raise exception 'migi_rollback';
  exception when others then
    perform set_config('request.jwt.claims', '', true);
    perform set_config('migi.sd', msg || case when sqlerrm = 'migi_rollback' then '' else chr(10) || '🔴 測到一半出錯：' || sqlerrm end, true);
  end;
end $$;

-- 驗證
select
  coalesce(nullif(current_setting('migi.sd', true), ''), '🔴 沒有測試訊息')  as "① 行為測試",
  (select case when count(*) = 1 and bool_and(has_function_privilege('authenticated', oid, 'execute') and not has_function_privilege('anon', oid, 'execute')) and not exists (select 1 from public.subscriptions where name like '訂閱測試%')
               then '✅' else '🔴' end || ' 只有一個版本、登入的人才能用，測試沒留東西' from pg_proc where pronamespace = 'public'::regnamespace and proname = 'admin_sub_save_tx')  as "② 權限",
  case when count(*) = 29 and bool_and(extract(day from c.charge_on) = 1 and e.entry_date = c.charge_on and e.amount = 260)
        and count(distinct c.charge_on) = 29 and min(c.charge_on) = date '2024-08-01' and max(c.charge_on) = date '2026-12-01'
       then '✅' else '🔴' end || ' ' || count(*) || ' 筆，' || min(c.charge_on) || ' 到 ' || max(c.charge_on) || '，每月 1 號、每筆 260，每月費用同一天'  as "③ YouTube 過去的扣款",
  (select case when b.next_on = date '2027-01-01' and b.anchor_day = 1 then '✅' else '🔴' end || ' 下次 ' || b.next_on || '，之後每月 ' || b.anchor_day || ' 號'
     from public.subscriptions b where b.name = 'YouTube Music Premium')  as "④ YouTube 下次扣款"
  from public.sub_charges c
  join public.subscriptions b on b.id = c.sub_id and b.name = 'YouTube Music Premium'
  join public.fin_entries e on e.id = c.entry_id and e.deleted_at is null
 where c.deleted_at is null;
