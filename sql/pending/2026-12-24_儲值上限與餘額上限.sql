-- 點數錢包第 3 批之一：單筆儲值上限、錢包餘額上限（2026-12-24；📄 docs/07-營運商業/點數錢包後台規劃.md 第八節）
--
--   orgs.wallet_topup_max    一次最多儲值多少錢（預設 10,000）
--   orgs.wallet_balance_max  儲值之後錢包最多可以有幾點，含贈點（預設 10,000）
--   兩個都可以是 null ＝ 不設上限，在後台「錢包查詢 › ⋯ › 門檻設定」改。
--
--   🔴 擋在 topup_orders 的觸發器，不改 topup_tx：櫃檯儲值、結帳時一起儲值、之後的 App 儲值都是同一個地方擋。
--      POS 會原樣顯示那句中文，不用改 POS。
--   只擋儲值。後台人工補點不擋（那是總部寫了原因、超過門檻還要核准的動作）；已經超過上限的人照樣能消費。
--
--   admin_wallet_save_limits_tx(jsonb)  四個數字一起存；只改有給的那幾個，給 null ＝ 不設
--     （原本的 admin_wallet_set_limits_tx 留著給還沒更新的舊頁面用，下一批拿掉）
--   admin_wallets_tx()                  多回兩個上限（其餘照舊）

alter table public.orgs add column if not exists wallet_topup_max bigint default 10000;
alter table public.orgs add column if not exists wallet_balance_max bigint default 10000;
alter table public.orgs drop constraint if exists orgs_wallet_topup_max_chk;
alter table public.orgs add constraint orgs_wallet_topup_max_chk check (wallet_topup_max is null or wallet_topup_max > 0);
alter table public.orgs drop constraint if exists orgs_wallet_balance_max_chk;
alter table public.orgs add constraint orgs_wallet_balance_max_chk check (wallet_balance_max is null or wallet_balance_max > 0);
comment on column public.orgs.wallet_topup_max is '一次最多儲值多少錢；null ＝ 不設上限';
comment on column public.orgs.wallet_balance_max is '儲值之後錢包最多可以有幾點（含贈點）；null ＝ 不設上限。只擋儲值，不擋後台補點';

create or replace function public._topup_check_caps()
returns trigger language plpgsql security definer set search_path to 'public' as $function$
declare
  v_one bigint;
  v_all bigint;
  v_bal bigint;
begin
  select wallet_topup_max, wallet_balance_max into v_one, v_all from orgs where id = new.org_id;
  if v_one is not null and new.amount_twd > v_one then
    raise exception '一次最多儲值 % 元', to_char(v_one, 'FM999,999,999');
  end if;
  if v_all is not null then
    select coalesce(balance, 0) into v_bal from wallets where member_id = new.member_id;
    v_bal := coalesce(v_bal, 0);
    if v_bal + new.points + coalesce(new.bonus_points, 0) > v_all then
      raise exception '錢包最多放 % 點。這位客人現在有 % 點，加上這次的 % 點會超過', to_char(v_all, 'FM999,999,999'),
        to_char(v_bal, 'FM999,999,990'), to_char(new.points + coalesce(new.bonus_points, 0), 'FM999,999,999');
    end if;
  end if;
  return new;
end $function$;
-- 名字排在 trg_topup_no 前面：擋下的那一張不會用掉單號
drop trigger if exists trg_topup_caps on public.topup_orders;
create trigger trg_topup_caps before insert on public.topup_orders
  for each row when (new.status = 'paid') execute function public._topup_check_caps();

create or replace function public.admin_wallet_save_limits_tx(p_data jsonb)
returns jsonb language plpgsql security definer set search_path to 'public' as $function$
declare
  k text;
  v numeric;
begin
  if not public.can('wallet.write') then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部可以改門檻');
  end if;
  foreach k in array array['adjust', 'confirm', 'topup_max', 'balance_max'] loop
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
    wallet_confirm_limit = case when p_data ? 'confirm'     then (p_data ->> 'confirm')::bigint     else wallet_confirm_limit end,
    wallet_topup_max     = case when p_data ? 'topup_max'   then (p_data ->> 'topup_max')::bigint   else wallet_topup_max end,
    wallet_balance_max   = case when p_data ? 'balance_max' then (p_data ->> 'balance_max')::bigint else wallet_balance_max end
   where id = public.current_org_id();
  return jsonb_build_object('ok', true);
end $function$;
grant execute on function public.admin_wallet_save_limits_tx(jsonb) to authenticated;

-- 錢包清單：多回兩個上限，其餘照 12-23 那一版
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
    'confirm_limit', (select wallet_confirm_limit from orgs where id = v_org),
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

-- ── 行為測試：真的儲值看擋不擋；做完整段回滾 ─────────────────────────────
do $$
declare
  v_own uuid; v_org uuid; v_m uuid; v_s uuid;
  v_msg text := ''; v_j jsonb; v_b bigint; v_n bigint; v_err text; ok boolean;
begin
  ok := (public.admin_wallet_save_limits_tx('{"adjust":1}'::jsonb) ->> 'reason') = 'forbidden';
  v_msg := v_msg || case when ok then '✅' else '🔴' end || ' ⓐ 沒登入的人不能改' || E'\n';

  select auth_uid, org_id into v_own, v_org from staff where role = 'owner' and auth_uid is not null and deleted_at is null limit 1;
  select m.id into v_m from members m join wallets w on w.member_id = m.id where m.org_id = v_org and m.is_test and m.deleted_at is null order by w.balance desc limit 1;
  select id into v_s from stores where org_id = v_org and code = 'S01';
  if v_own is null or v_m is null or v_s is null then
    v_msg := v_msg || '⚪ 找不到執行長身分、測試帳號或自由店，後面測不了';
  else
    perform set_config('request.jwt.claims', jsonb_build_object('sub', v_own, 'role', 'authenticated')::text, true);
    begin
      -- ⓑ 只改有給的那幾個；0 與負的擋下；清單讀得到
      v_j := public.admin_wallet_save_limits_tx('{"topup_max":8000,"balance_max":9000}'::jsonb);
      ok := (v_j ->> 'ok')::boolean;
      ok := ok and (select wallet_topup_max = 8000 and wallet_balance_max = 9000 and wallet_adjust_limit = 1000 and wallet_confirm_limit = 600 from orgs where id = v_org);
      v_j := public.admin_wallets_tx();
      ok := ok and (v_j ->> 'topup_max')::bigint = 8000 and (v_j ->> 'balance_max')::bigint = 9000 and (v_j ->> 'limit')::bigint = 1000;
      ok := ok and (public.admin_wallet_save_limits_tx('{"topup_max":0}'::jsonb) ->> 'reason') = 'bad_amount'
               and (public.admin_wallet_save_limits_tx('{"adjust":-1}'::jsonb) ->> 'reason') = 'bad_amount';
      v_msg := v_msg || case when ok then '✅' else '🔴' end || ' ⓑ 只改有給的兩個、另外兩個不動；0 與負的擋下；錢包清單讀得到' || E'\n';

      -- ⓒ 單筆超過上限：擋下，儲值單與餘額都沒動
      update wallets set balance = 0 where member_id = v_m;
      select count(*) into v_n from topup_orders;
      v_err := '（沒有擋）';
      begin
        perform public.topup_tx(v_m, v_s, 8001, 8001, 'cash', 'captest-1');
      exception when others then v_err := sqlerrm;
      end;
      ok := v_err like '一次最多儲值 8,000 元%';
      ok := ok and (select count(*) from topup_orders) = v_n and (select balance from wallets where member_id = v_m) = 0;
      v_msg := v_msg || case when ok then '✅' else '🔴' end || ' ⓒ 儲值 8,001 擋下：「' || v_err || '」' || E'\n';

      -- ⓓ 剛好等於單筆上限：可以儲
      v_j := public.topup_tx(v_m, v_s, 8000, 8000, 'cash', 'captest-2');
      select balance into v_b from wallets where member_id = v_m;
      ok := v_b >= 8000 and v_b <= 9000;
      v_msg := v_msg || case when ok then '✅' else '🔴' end || ' ⓓ 儲值剛好 8,000 可以，餘額 ' || v_b || '（含贈點）' || E'\n';

      -- ⓔ 餘額會超過上限：擋下
      v_err := '（沒有擋）';
      begin
        perform public.topup_tx(v_m, v_s, 1000, 1000, 'cash', 'captest-3');
      exception when others then v_err := sqlerrm;
      end;
      ok := v_err like '錢包最多放 9,000 點%';
      ok := ok and (select balance from wallets where member_id = v_m) = v_b;
      v_msg := v_msg || case when ok then '✅' else '🔴' end || ' ⓔ 再儲 1,000 擋下：「' || v_err || '」' || E'\n';

      -- ⓕ 同一筆重送（冪等）不會被上限誤擋
      v_j := public.topup_tx(v_m, v_s, 8000, 8000, 'cash', 'captest-2');
      ok := (v_j ->> 'idempotent')::boolean;
      v_msg := v_msg || case when ok then '✅' else '🔴' end || ' ⓕ 同一筆重送照樣回上次的結果' || E'\n';

      -- ⓖ 後台補點不受餘額上限影響
      v_j := public.admin_wallet_adjust_tx(v_m, 'add', 'bonus', 900, 'comp', '行為測試');
      ok := (v_j ->> 'status') = 'posted';
      v_msg := v_msg || case when ok then '✅' else '🔴' end || ' ⓖ 後台補點不受餘額上限影響' || E'\n';

      -- ⓗ 不設上限：都放行
      v_j := public.admin_wallet_save_limits_tx('{"topup_max":null,"balance_max":null}'::jsonb);
      ok := (select wallet_topup_max is null and wallet_balance_max is null from orgs where id = v_org);
      v_j := public.topup_tx(v_m, v_s, 50000, 50000, 'cash', 'captest-4');
      ok := ok and (v_j ->> 'topup_id') is not null;
      v_msg := v_msg || case when ok then '✅' else '🔴' end || ' ⓗ 不設上限時儲 50,000 也放行' || E'\n';
      raise exception 'migi_rollback|%', v_msg;
    exception when others then
      if sqlerrm not like 'migi_rollback|%' then v_msg := v_msg || '🔴 測到一半出錯：' || sqlerrm; end if;
    end;
    perform set_config('request.jwt.claims', '', true);
  end if;
  perform set_config('migi.wallet_caps', v_msg, true);
end $$;

-- 驗證（單一 SELECT）
select '① 新函式：登入的人叫得動、沒登入的叫不動；擋上限的那支前端叫不動' as 檢查,
       case when has_function_privilege('authenticated', 'public.admin_wallet_save_limits_tx(jsonb)', 'execute')
             and not has_function_privilege('anon', 'public.admin_wallet_save_limits_tx(jsonb)', 'execute')
             and not has_function_privilege('authenticated', 'public._topup_check_caps()', 'execute')
             and has_function_privilege('authenticated', 'public.admin_wallets_tx()', 'execute') then '✅' else '🔴' end as 結果
union all
select '② 儲值單上有擋上限的觸發器',
       case when exists (select 1 from pg_trigger where tgrelid = 'public.topup_orders'::regclass and tgname = 'trg_topup_caps') then '✅' else '🔴' end
union all
select '③ 四個數字：核准 ' || coalesce(wallet_adjust_limit::text, '不設') || '、客人確認 ' || coalesce(wallet_confirm_limit::text, '不設')
       || '、單筆儲值 ' || coalesce(wallet_topup_max::text, '不設') || '、餘額 ' || coalesce(wallet_balance_max::text, '不設'),
       case when wallet_topup_max = 10000 and wallet_balance_max = 10000 then '✅' else '🔴' end
  from orgs
union all
select '④ 測試沒有留下東西：儲值單 ' || (select count(*) from topup_orders) || ' 張、流水 ' || (select count(*) from wallet_txns) || ' 筆、調整單 ' || (select count(*) from wallet_adjustments) || ' 張',
       case when not exists (select 1 from topup_orders where idempotency_key like 'captest-%') and not exists (select 1 from wallet_adjustments where note = '行為測試') then '✅' else '🔴' end
union all
select '⑤ 行為測試' || E'\n' || coalesce(nullif(current_setting('migi.wallet_caps', true), ''), '🔴 沒有測試訊息'), '看左邊每一格';
