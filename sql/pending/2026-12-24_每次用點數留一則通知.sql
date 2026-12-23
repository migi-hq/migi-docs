-- 點數錢包第 3 批之二：每次用點數留一則 App 通知；大額確認不做，600 點那一格拿掉（2026-12-24 使用者）
-- 📄 docs/07-營運商業/點數錢包後台規劃.md 第九節
--
--   什麼時候通知   結帳用了點數、總部扣點。儲值、贈點、補點、儲值單作廢不通知
--   寫什麼         「用了 150 點 · MAYU 高雄自由店，剩 640 點」；「總部扣了 30 點（操作錯誤更正），剩 610 點」
--   只在 App 的鈴鐺，不傳 LINE（_push_enqueue 的白名單沒有它）
--   🔴 掛在 wallet_txns 的觸發器，不改結帳函式：之後多一條結帳路徑也不用另外接
--   🔴 通知寫不進去不可以擋結帳：記一筆 app_events 的 wallet_error（後台「健康檢查」看得到）
--
--   拿掉   orgs.wallet_confirm_limit（600 點客人確認，決定不做）、admin_wallet_set_limits_tx（舊頁面用的，已經沒有人叫）
--   ⚠ 後台舊頁面還開著也不會壞：多送的那一格會被忽略

alter table public.app_notifications drop constraint if exists app_notifications_type_check;
alter table public.app_notifications add constraint app_notifications_type_check check (type = any (array[
  'settle', 'buddy_req', 'buddy_ok', 'table_req', 'table_ok', 'system', 'table_expired', 'team_req', 'team_ok', 'team_out',
  'friendly_ok', 'friendly_invite', 'friendly_out', 'daily_report', 'point_spend']));

create or replace function public._wallet_spend_notify()
returns trigger language plpgsql security definer set search_path to 'public' as $function$
declare
  v_kind  text := public._wallet_txn_kind(new.type::text, new.counter_account, new.ref_table);
  v_store text;
  v_why   text;
  v_left  bigint;
begin
  if v_kind <> 'spend' and coalesce(new.ref_table, '') <> 'wallet_adjustments' then return null; end if;
  -- 剩多少用流水加總：這一刻 wallets.balance 還沒扣（結帳是先寫流水再改餘額）
  select coalesce(sum(amount), 0) into v_left from wallet_txns where member_id = new.member_id and status = 'completed';
  if v_kind = 'spend' then
    select name into v_store from stores where id = new.store_id;
  else
    v_why := split_part(coalesce(new.note, ''), '：', 1);   -- 只給原因，不把後台寫的說明給客人看
  end if;
  insert into app_notifications (org_id, member_id, type, ref_id, payload)
  values (new.org_id, new.member_id, 'point_spend', new.id, jsonb_build_object(
    'points', -new.amount, 'balance', v_left,
    'text', case when v_kind = 'spend' then '用了 ' else '總部扣了 ' end || to_char(-new.amount, 'FM999,999,999') || ' 點'
      || case when v_store is not null then ' · ' || v_store when v_why not in ('', '其他') then '（' || v_why || '）' else '' end
      || '，剩 ' || to_char(v_left, 'FM999,999,990') || ' 點'));
  return null;
exception when others then
  begin
    insert into app_events (org_id, store_id, event, props)
    values (new.org_id, new.store_id, 'wallet_error', jsonb_build_object('kind', '扣點通知', 'message', left(sqlerrm, 300), 'txn_id', new.id));
  exception when others then null;
  end;
  return null;
end $function$;

drop trigger if exists trg_wallet_txn_notify on public.wallet_txns;
create trigger trg_wallet_txn_notify after insert on public.wallet_txns
  for each row when (new.amount < 0 and new.status = 'completed') execute function public._wallet_spend_notify();

-- ── 拿掉 600 點確認 ─────────────────────────────────────────────
drop function if exists public.admin_wallet_set_limits_tx(bigint, bigint);

create or replace function public.admin_wallet_save_limits_tx(p_data jsonb)
returns jsonb language plpgsql security definer set search_path to 'public' as $function$
declare
  k text;
  v numeric;
begin
  if not public.can('wallet.write') then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部可以改門檻');
  end if;
  foreach k in array array['adjust', 'topup_max', 'balance_max'] loop
    if p_data ? k and jsonb_typeof(p_data -> k) <> 'null' then
      if jsonb_typeof(p_data -> k) <> 'number' then
        return jsonb_build_object('ok', false, 'reason', 'bad_amount', 'message', '要填整數');
      end if;
      v := (p_data ->> k)::numeric;
      if v <> trunc(v) or v < 0 or v > 10000000 then
        return jsonb_build_object('ok', false, 'reason', 'bad_amount', 'message', '要填 0 到 10,000,000 之間的整數');
      end if;
      if k in ('topup_max', 'balance_max') and v = 0 then
        return jsonb_build_object('ok', false, 'reason', 'bad_amount', 'message', '上限不能是 0，不想設就勾「不設」');
      end if;
    end if;
  end loop;
  update orgs set
    wallet_adjust_limit  = case when p_data ? 'adjust'      then (p_data ->> 'adjust')::bigint      else wallet_adjust_limit end,
    wallet_topup_max     = case when p_data ? 'topup_max'   then (p_data ->> 'topup_max')::bigint   else wallet_topup_max end,
    wallet_balance_max   = case when p_data ? 'balance_max' then (p_data ->> 'balance_max')::bigint else wallet_balance_max end
   where id = public.current_org_id();
  return jsonb_build_object('ok', true);
end $function$;
grant execute on function public.admin_wallet_save_limits_tx(jsonb) to authenticated;

create or replace function public.admin_wallets_tx()
returns jsonb language plpgsql stable security definer set search_path to 'public' as $function$
declare
  v_org   uuid := public.current_org_id();
  v_today date := (now() at time zone 'Asia/Taipei')::date;
  v_m0    date := date_trunc('month', (now() at time zone 'Asia/Taipei')::date)::date;
  v_rows  jsonb;
  v_sum   jsonb;
begin
  if not public.can('wallet.read') then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部可以查看會員的錢包');
  end if;

  with t as (
    select member_id, sum(amount) total, sum(bonus_amount) bonus, max(created_at) last_at
      from wallet_txns where org_id = v_org and status = 'completed' group by member_id),
  r as (
    select m.id member_id, m.display_name name, m.phone, m.is_test, w.balance,
           coalesce(t.bonus, 0) bonus, w.balance - coalesce(t.bonus, 0) principal,
           t.last_at, (w.balance <> coalesce(t.total, 0)) mismatch,
           exists (select 1 from wallet_freezes f where f.member_id = m.id and f.unfrozen_at is null) frozen
      from wallets w join members m on m.id = w.member_id
      left join t on t.member_id = w.member_id
     where w.org_id = v_org and m.deleted_at is null)
  select coalesce(jsonb_agg(jsonb_build_object(
           'member_id', member_id, 'name', name, 'phone', phone, 'is_test', is_test,
           'balance', balance, 'bonus', bonus, 'principal', principal, 'mismatch', mismatch, 'frozen', frozen,
           'last_at', to_char(last_at at time zone 'Asia/Taipei', 'YYYY-MM-DD HH24:MI'))), '[]'::jsonb),
         jsonb_build_object(
           'principal', coalesce(sum(principal) filter (where not is_test), 0),
           'bonus', coalesce(sum(bonus) filter (where not is_test), 0),
           'mismatch', count(*) filter (where mismatch and not is_test))
    into v_rows, v_sum from r;

  return jsonb_build_object('ok', true, 'today', v_today, 'rows', v_rows,
    'limit', (select wallet_adjust_limit from orgs where id = v_org),
    'topup_max', (select wallet_topup_max from orgs where id = v_org),
    'balance_max', (select wallet_balance_max from orgs where id = v_org),
    'sum', v_sum
      || jsonb_build_object('pending', (select count(*) from wallet_adjustments where org_id = v_org and status = 'pending'))
      || (select jsonb_build_object('month_topup', coalesce(sum(o.amount_twd), 0), 'month_topup_n', count(*))
            from topup_orders o join members m on m.id = o.member_id
           where o.org_id = v_org and o.status = 'paid' and not m.is_test
             and (o.created_at at time zone 'Asia/Taipei')::date >= v_m0)
      || (select jsonb_build_object('month_spend', coalesce(-sum(x.amount), 0), 'month_spend_bonus', coalesce(-sum(x.bonus_amount), 0))
            from wallet_txns x join members m on m.id = x.member_id
           where x.org_id = v_org and x.status = 'completed' and not m.is_test
             and public._wallet_txn_kind(x.type::text, x.counter_account, x.ref_table) = 'spend'
             and (x.created_at at time zone 'Asia/Taipei')::date >= v_m0));
end $function$;

alter table public.orgs drop column if exists wallet_confirm_limit;

-- ── 行為測試：真的結帳看有沒有通知；做完整段回滾 ─────────────────────────────
do $$
declare
  v_own uuid; v_org uuid; v_m uuid; v_s uuid; v_sn text; v_p uuid; v_price bigint;
  v_msg text := ''; v_j jsonb; v_n bigint; v_t text; v_left bigint; ok boolean;
begin
  select auth_uid, org_id into v_own, v_org from staff where role = 'owner' and auth_uid is not null and deleted_at is null limit 1;
  select m.id into v_m from members m join wallets w on w.member_id = m.id
   where m.org_id = v_org and m.is_test and m.deleted_at is null
     and not exists (select 1 from wallet_freezes f where f.member_id = m.id and f.unfrozen_at is null)
   order by w.balance desc limit 1;
  select id, name into v_s, v_sn from stores where org_id = v_org and code = 'S01';
  select id, unit_price into v_p, v_price from products
   where org_id = v_org and revenue_type = 'fnb' and is_active and deleted_at is null and unit_price between 40 and 90 order by unit_price, name limit 1;
  if v_own is null or v_m is null or v_s is null or v_p is null then
    v_msg := '⚪ 找不到執行長身分、測試帳號、自由店或餐飲商品，行為測不了';
  else
    perform set_config('request.jwt.claims', jsonb_build_object('sub', v_own, 'role', 'authenticated')::text, true);
    begin
      -- ⓐ 補點不通知
      v_j := public.admin_wallet_adjust_tx(v_m, 'add', 'bonus', 900, 'comp', '行為測試');
      select count(*) into v_n from app_notifications where type = 'point_spend';
      ok := (v_j ->> 'status') = 'posted' and v_n = 0;
      v_msg := v_msg || case when ok then '✅' else '🔴' end || ' ⓐ 補點不通知' || E'\n';

      -- ⓑ 用點數結帳：剛好一則，內容、剩多少、未讀都對，而且沒有排 LINE
      v_j := public.pos_quick_checkout_tx(p_member_id => v_m, p_store_id => v_s,
        p_items => jsonb_build_array(jsonb_build_object('product_id', v_p, 'qty', 1)),
        p_points_used => v_price, p_idempotency_key => 'notifytest-1');
      select coalesce(sum(amount), 0) into v_left from wallet_txns where member_id = v_m and status = 'completed';
      select count(*), max(payload ->> 'text') into v_n, v_t from app_notifications where type = 'point_spend' and member_id = v_m and read_at is null;
      ok := v_n = 1 and v_t = '用了 ' || v_price || ' 點 · ' || v_sn || '，剩 ' || to_char(v_left, 'FM999,999,990') || ' 點';
      ok := ok and not exists (select 1 from notification_deliveries d join app_notifications n on n.id = d.notification_id where n.type = 'point_spend');
      v_msg := v_msg || case when ok then '✅' else '🔴' end || ' ⓑ 用點數結帳留一則、不傳 LINE：「' || coalesce(v_t, '（沒有）') || '」' || E'\n';

      -- ⓒ 同一筆重送不會再通知；全部付現金不通知
      v_j := public.pos_quick_checkout_tx(p_member_id => v_m, p_store_id => v_s,
        p_items => jsonb_build_array(jsonb_build_object('product_id', v_p, 'qty', 1)),
        p_points_used => v_price, p_idempotency_key => 'notifytest-1');
      v_j := public.pos_quick_checkout_tx(p_member_id => v_m, p_store_id => v_s,
        p_items => jsonb_build_array(jsonb_build_object('product_id', v_p, 'qty', 1)), p_points_used => 0,
        p_payments => jsonb_build_array(jsonb_build_object('method', 'cash', 'amount', v_price, 'cash_received', v_price, 'change_given', 0)),
        p_idempotency_key => 'notifytest-2');
      select count(*) into v_n from app_notifications where type = 'point_spend';
      ok := (v_j ->> 'ok')::boolean and v_n = 1;
      v_msg := v_msg || case when ok then '✅' else '🔴' end || ' ⓒ 重送同一筆、付現金都不會多一則' || E'\n';

      -- ⓓ 總部扣點：有通知，只給原因、不給後台寫的說明
      v_j := public.admin_wallet_adjust_tx(v_m, 'deduct', 'bonus', 30, 'fix', '內部說明不可以給客人看');
      select payload ->> 'text' into v_t from app_notifications where type = 'point_spend' and ref_id =
        (select txn_id from wallet_adjustments where org_id = v_org and note = '內部說明不可以給客人看');
      ok := v_t like '總部扣了 30 點（操作錯誤更正），剩 % 點' and v_t not like '%內部說明%';
      v_msg := v_msg || case when ok then '✅' else '🔴' end || ' ⓓ 總部扣點：「' || coalesce(v_t, '（沒有）') || '」' || E'\n';

      -- ⓔ 通知寫不進去時，結帳照樣成功、留一筆錯誤紀錄
      create function pg_temp.notify_boom() returns trigger language plpgsql as 'begin raise exception ''測試：故意寫不進去''; end';
      create trigger zz_notify_boom before insert on public.app_notifications for each row when (new.type = 'point_spend') execute function pg_temp.notify_boom();
      v_j := public.pos_quick_checkout_tx(p_member_id => v_m, p_store_id => v_s,
        p_items => jsonb_build_array(jsonb_build_object('product_id', v_p, 'qty', 1)),
        p_points_used => v_price, p_idempotency_key => 'notifytest-3');
      ok := (v_j ->> 'ok')::boolean
        and exists (select 1 from wallet_txns where idempotency_key = 'notifytest-3:order:spend')
        and exists (select 1 from app_events where event = 'wallet_error' and props ->> 'message' like '%故意寫不進去%');
      v_msg := v_msg || case when ok then '✅' else '🔴' end || ' ⓔ 通知寫不進去，結帳照樣成功、留下錯誤紀錄' || E'\n';

      -- ⓕ 門檻設定：三個照樣能改，舊頁面多送的那一格被忽略
      v_j := public.admin_wallet_save_limits_tx('{"adjust":1200,"confirm":700,"topup_max":8000}'::jsonb);
      ok := (v_j ->> 'ok')::boolean and (select wallet_adjust_limit = 1200 and wallet_topup_max = 8000 from orgs where id = v_org);
      v_j := public.admin_wallets_tx();
      ok := ok and (v_j ->> 'limit')::bigint = 1200 and (v_j ->> 'topup_max')::bigint = 8000 and not (v_j ? 'confirm_limit');
      v_msg := v_msg || case when ok then '✅' else '🔴' end || ' ⓕ 其他三個門檻照樣能改，600 點那一格沒有了' || E'\n';
      raise exception 'migi_rollback|%', v_msg;
    exception when others then
      if sqlerrm not like 'migi_rollback|%' then v_msg := v_msg || '🔴 測到一半出錯：' || sqlerrm; end if;
    end;
    perform set_config('request.jwt.claims', '', true);
  end if;
  perform set_config('migi.wallet_notify', v_msg, true);
end $$;

-- 驗證（單一 SELECT）
select '① 扣點流水上有通知的觸發器，前端叫不動那支函式' as 檢查,
       case when exists (select 1 from pg_trigger where tgrelid = 'public.wallet_txns'::regclass and tgname = 'trg_wallet_txn_notify' and tgenabled = 'O')
             and not has_function_privilege('authenticated', 'public._wallet_spend_notify()', 'execute')
             and not has_function_privilege('anon', 'public._wallet_spend_notify()', 'execute') then '✅' else '🔴' end as 結果
union all
select '② 原本 14 種通知都還在，多了用點數這一種',
       case when (select count(*) from regexp_matches(pg_get_constraintdef((select oid from pg_constraint where conname = 'app_notifications_type_check')), '''[a-z_]+''::text', 'g')) = 15 then '✅' else '🔴' end
union all
select '③ 600 點的欄位與舊函式都拿掉了，門檻與錢包清單登入的人叫得動',
       case when not exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'orgs' and column_name = 'wallet_confirm_limit')
             and to_regprocedure('public.admin_wallet_set_limits_tx(bigint,bigint)') is null
             and has_function_privilege('authenticated', 'public.admin_wallet_save_limits_tx(jsonb)', 'execute')
             and has_function_privilege('authenticated', 'public.admin_wallets_tx()', 'execute')
             and not has_function_privilege('anon', 'public.admin_wallet_save_limits_tx(jsonb)', 'execute') then '✅' else '🔴' end
union all
select '④ 測試沒有留下東西：用點數的通知 ' || (select count(*) from app_notifications where type = 'point_spend') || ' 則、流水 ' || (select count(*) from wallet_txns) || ' 筆、調整單 ' || (select count(*) from wallet_adjustments) || ' 張',
       case when not exists (select 1 from orders where idempotency_key like 'notifytest-%') and not exists (select 1 from wallet_adjustments where note like '%內部說明%')
             and not exists (select 1 from pg_trigger where tgname = 'zz_notify_boom') then '✅' else '🔴' end
union all
select '⑤ 行為測試' || E'\n' || coalesce(nullif(current_setting('migi.wallet_notify', true), ''), '🔴 沒有測試訊息'), '看左邊每一格';
