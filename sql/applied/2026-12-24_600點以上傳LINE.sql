-- 一次用 600 點以上，再傳一則 LINE 給客人（2026-12-24 使用者；接在「每次用點數留一則通知」後面）
-- 📄 docs/07-營運商業/點數錢包後台規劃.md 第九節
--
--   每次用點數仍然在 App 鈴鐺留一則；一次到門檻（含）才多傳一張 LINE 卡片，總部扣點也算
--   卡片照信用卡刷卡通知：扣幾點、門市、時間、單號、還剩，「若您沒有這筆消費，請盡快聯絡門市。」＋ 撥電話的按鈕
--   門檻 orgs.wallet_line_limit（預設 600，null ＝ 都不傳），後台「錢包查詢 › ⋯ › 門檻設定」改
--   ⚠ 每則吃官方帳號 1 則額度。寄送程式 line-push 不用改、不用重新部署
--   改到   _push_enqueue、_push_messages（多一種，其他三種照舊）、admin_wallet_save_limits_tx、admin_wallets_tx（多一個數字）

alter table public.orgs add column if not exists wallet_line_limit bigint default 600;
alter table public.orgs drop constraint if exists orgs_wallet_line_limit_chk;
alter table public.orgs add constraint orgs_wallet_line_limit_chk check (wallet_line_limit is null or wallet_line_limit > 0);
comment on column public.orgs.wallet_line_limit is '一次用（或被總部扣）幾點以上，除了 App 通知再傳一則 LINE；null ＝ 都不傳';

-- 排進寄件匣：原本三種照舊，用點數的看門檻
create or replace function public._push_enqueue()
returns trigger language plpgsql security definer set search_path to 'public' as $function$
declare v_n int;
begin
  insert into notification_deliveries (org_id, notification_id, channel)
  select nr.org_id, nr.id, 'line'
    from new_rows nr
   where nr.type in ('table_ok', 'settle', 'daily_report')   -- 🔴 白名單：要推哪一種通知就加在這裡（每一種都吃免費則數）
      or (nr.type = 'point_spend' and exists (                -- 🆕 2026-12-24 用點數：一次到門檻才推
            select 1 from orgs o where o.id = nr.org_id and (nr.payload ->> 'points')::bigint >= o.wallet_line_limit))
  on conflict (notification_id, channel) do nothing;
  get diagnostics v_n = row_count;
  if v_n > 0 then
    perform _push_kick();
  end if;
  return null;
end $function$;

-- 用點數的 LINE 卡片（樣式照成桌、牌局結束那兩張）
create or replace function public._push_point_flex(p_notif uuid)
returns jsonb language plpgsql stable security definer set search_path to 'public' as $function$
declare
  n app_notifications%rowtype;
  x record;
  v_name text;
  v_rows jsonb;
  v_spend boolean;
  v_ask text;
  v_bubble jsonb;
begin
  select * into n from app_notifications where id = p_notif;
  if n.id is null or n.type <> 'point_spend' then return null; end if;
  select w.created_at, w.note, w.ref_table, s.name as store, regexp_replace(coalesce(s.phone, ''), '\D', '', 'g') as tel, o.order_no into x
    from wallet_txns w
    left join stores s on s.id = w.store_id
    left join orders o on o.id = w.ref_id and w.ref_table = 'orders'
   where w.id = n.ref_id;
  if not found then return null; end if;
  select display_name into v_name from members where id = n.member_id;
  v_spend := coalesce(x.ref_table, '') <> 'wallet_adjustments';

  -- 照信用卡刷卡通知的寫法（2026-12-24 使用者）
  v_ask := case when v_spend then '若您沒有這筆消費，請盡快聯絡門市。' else '若您對這筆扣點有疑問，請盡快聯絡門市。' end;

  select jsonb_agg(jsonb_build_object('type', 'box', 'layout', 'baseline', 'spacing', 'md', 'contents', jsonb_build_array(
           jsonb_build_object('type', 'text', 'text', k, 'size', 'sm', 'color', '#8B8582', 'flex', 2),
           jsonb_build_object('type', 'text', 'text', v, 'size', 'sm', 'color', '#2E2B2C', 'wrap', true, 'flex', 7)))
         order by o)
    into v_rows
    from (values (1, '門市', x.store),
                 (2, '原因', case when not v_spend then nullif(split_part(coalesce(x.note, ''), '：', 1), '') end),
                 (3, '時間', to_char(x.created_at at time zone 'Asia/Taipei', 'YYYY/MM/DD HH24:MI')),
                 (4, '單號', x.order_no),
                 (5, '還剩', to_char((n.payload ->> 'balance')::bigint, 'FM999,999,990') || ' 點')) t(o, k, v)
   where v is not null;

  v_bubble := jsonb_build_object(
      'type', 'bubble', 'size', 'kilo',
      'header', jsonb_build_object('type', 'box', 'layout', 'vertical', 'backgroundColor', '#FAD6DC', 'paddingAll', '14px',
        'contents', jsonb_build_array(
          jsonb_build_object('type', 'text', 'text', 'MIGI 咪吉麻將', 'size', 'lg', 'weight', 'bold', 'color', '#2E2B2C', 'align', 'center'))),
      'body', jsonb_build_object('type', 'box', 'layout', 'vertical', 'paddingAll', '18px',
        'contents', jsonb_build_array(
          jsonb_build_object('type', 'text', 'text', coalesce(v_name || '，', '') || case when v_spend then '您剛剛用了點數' else '總部調整了您的點數' end,
                             'size', 'sm', 'color', '#2E2B2C', 'wrap', true),
          jsonb_build_object('type', 'text', 'text', case when v_spend then '這次用了' else '這次扣了' end, 'size', 'xs', 'color', '#8B8582', 'margin', 'lg'),
          jsonb_build_object('type', 'text', 'text', to_char((n.payload ->> 'points')::bigint, 'FM999,999,999') || ' 點', 'size', 'xxl', 'weight', 'bold',
                             'color', '#2E2B2C', 'margin', 'xs'),
          jsonb_build_object('type', 'separator', 'margin', 'lg', 'color', '#DED9D5'),
          jsonb_build_object('type', 'box', 'layout', 'vertical', 'spacing', 'sm', 'margin', 'lg', 'contents', coalesce(v_rows, '[]'::jsonb)),
          jsonb_build_object('type', 'separator', 'margin', 'lg', 'color', '#DED9D5'),
          jsonb_build_object('type', 'text', 'text', v_ask, 'size', 'sm', 'weight', 'bold', 'color', '#2E2B2C', 'wrap', true, 'margin', 'lg'))));

  -- 門市有電話才有這顆，按了直接撥
  if x.tel ~ '^0[0-9]{8,9}$' then
    v_bubble := v_bubble || jsonb_build_object('footer', jsonb_build_object('type', 'box', 'layout', 'vertical',
      'paddingTop', '0px', 'paddingStart', '12px', 'paddingEnd', '12px', 'paddingBottom', '12px',
      'contents', jsonb_build_array(
        jsonb_build_object('type', 'box', 'layout', 'vertical', 'backgroundColor', '#2E2B2C', 'cornerRadius', 'md', 'paddingAll', '9px',
          'action', jsonb_build_object('type', 'uri', 'label', '撥電話給門市', 'uri', 'tel:' || x.tel),
          'contents', jsonb_build_array(
            jsonb_build_object('type', 'text', 'text',
              '聯絡門市 ' || case when length(x.tel) = 10 and x.tel like '09%' then substr(x.tel, 1, 4) || '-' || substr(x.tel, 5, 3) || '-' || substr(x.tel, 8) else x.tel end,
              'size', 'sm', 'weight', 'bold', 'color', '#FFFFFF', 'align', 'center'))))));
  end if;

  return jsonb_build_object(
    'type', 'flex',
    -- 手機跳出來的通知與聊天列表只看得到這一句
    'altText', left(coalesce(v_name || '，', '') || case when v_spend then '您剛剛' else '' end || (n.payload ->> 'text') || '。' || v_ask, 400),
    'contents', v_bubble);
end $function$;

-- 挑哪一張卡片：多一種，其他照舊
create or replace function public._push_messages(p_notif uuid)
returns jsonb language plpgsql stable security definer set search_path to 'public' as $function$
declare
  v_default text := 'card';          -- 🔴 2026-10-05 使用者選卡片版。要換就改這裡：'text'／'card'／'both'
  v_type text;
  v_style text;
  v_text text; v_flex jsonb;
begin
  select type, coalesce(nullif(payload ->> 'style', ''), v_default)
    into v_type, v_style
    from app_notifications where id = p_notif;

  -- 2026-11-03 日報、2026-12-24 用點數：只有卡片
  if v_type in ('daily_report', 'point_spend') then
    v_flex := case v_type when 'daily_report' then _push_daily_flex(p_notif) else _push_point_flex(p_notif) end;
    return case when v_flex is null then null else jsonb_build_array(v_flex) end;
  end if;

  if v_type = 'settle' then
    v_text := _push_settle_text(p_notif);
    if v_text is null then return null; end if;
    v_flex := _push_settle_flex(p_notif);
  else
    v_text := _push_text(p_notif);
    if v_text is null then return null; end if;
    v_flex := _push_flex(p_notif);
  end if;

  return case v_style
    when 'card' then jsonb_build_array(v_flex)
    when 'both' then jsonb_build_array(jsonb_build_object('type', 'text', 'text', v_text), v_flex)
    else jsonb_build_array(jsonb_build_object('type', 'text', 'text', v_text))
  end;
end $function$;

create or replace function public.admin_wallet_save_limits_tx(p_data jsonb)
returns jsonb language plpgsql security definer set search_path to 'public' as $function$
declare
  k text;
  v numeric;
begin
  if not public.can('wallet.write') then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部可以改門檻');
  end if;
  foreach k in array array['adjust', 'line', 'topup_max', 'balance_max'] loop
    if p_data ? k and jsonb_typeof(p_data -> k) <> 'null' then
      if jsonb_typeof(p_data -> k) <> 'number' then
        return jsonb_build_object('ok', false, 'reason', 'bad_amount', 'message', '要填整數');
      end if;
      v := (p_data ->> k)::numeric;
      if v <> trunc(v) or v < 0 or v > 10000000 then
        return jsonb_build_object('ok', false, 'reason', 'bad_amount', 'message', '要填 0 到 10,000,000 之間的整數');
      end if;
      if k = 'line' and v = 0 then
        return jsonb_build_object('ok', false, 'reason', 'bad_amount', 'message', '傳 LINE 的點數要 1 以上，不想傳就勾「不設」');
      end if;
      if k in ('topup_max', 'balance_max') and v = 0 then
        return jsonb_build_object('ok', false, 'reason', 'bad_amount', 'message', '上限不能是 0，不想設就勾「不設」');
      end if;
    end if;
  end loop;
  update orgs set
    wallet_adjust_limit  = case when p_data ? 'adjust'      then (p_data ->> 'adjust')::bigint      else wallet_adjust_limit end,
    wallet_line_limit    = case when p_data ? 'line'        then (p_data ->> 'line')::bigint        else wallet_line_limit end,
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
    'line_limit', (select wallet_line_limit from orgs where id = v_org),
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

-- ── 行為測試：真的結帳看有沒有排 LINE；做完整段回滾（排進去的也一起回滾，不會真的送出）──────────
do $$
declare
  v_own uuid; v_org uuid; v_m uuid; v_s uuid; v_sn text; v_tel text; v_p uuid; v_price bigint;
  v_msg text := ''; v_j jsonb; v_n bigint; v_t text; v_nid uuid; ok boolean;
begin
  select auth_uid, org_id into v_own, v_org from staff where role = 'owner' and auth_uid is not null and deleted_at is null limit 1;
  select m.id into v_m from members m join wallets w on w.member_id = m.id
   where m.org_id = v_org and m.is_test and m.deleted_at is null
     and not exists (select 1 from wallet_freezes f where f.member_id = m.id and f.unfrozen_at is null)
   order by w.balance desc limit 1;
  select id, name, regexp_replace(coalesce(phone, ''), '\D', '', 'g') into v_s, v_sn, v_tel from stores where org_id = v_org and code = 'S01';
  select id, unit_price into v_p, v_price from products
   where org_id = v_org and revenue_type = 'fnb' and is_active and deleted_at is null and unit_price between 40 and 90 order by unit_price, name limit 1;
  if v_own is null or v_m is null or v_s is null or v_p is null then
    v_msg := '⚪ 找不到執行長身分、測試帳號、自由店或餐飲商品，行為測不了';
  else
    perform set_config('request.jwt.claims', jsonb_build_object('sub', v_own, 'role', 'authenticated')::text, true);
    begin
      v_j := public.admin_wallet_adjust_tx(v_m, 'add', 'bonus', 900, 'comp', '行為測試');

      -- ⓐ 剛好到門檻：App 一則、LINE 排一則
      update orgs set wallet_line_limit = v_price where id = v_org;
      v_j := public.pos_quick_checkout_tx(p_member_id => v_m, p_store_id => v_s,
        p_items => jsonb_build_array(jsonb_build_object('product_id', v_p, 'qty', 1)), p_points_used => v_price, p_idempotency_key => 'linetest-1');
      select n.id into v_nid from app_notifications n join wallet_txns w on w.id = n.ref_id where w.idempotency_key = 'linetest-1:order:spend';
      ok := v_nid is not null and exists (select 1 from notification_deliveries where notification_id = v_nid and status = 'pending');
      v_msg := v_msg || case when ok then '✅' else '🔴' end || ' ⓐ 剛好到門檻：排一則 LINE' || E'\n';

      -- ⓑ 卡片內容：點數、門市、單號、那句話、撥電話；手機跳出來的那句
      v_j := public._push_messages(v_nid);
      v_t := v_j #>> '{0,altText}';
      ok := jsonb_array_length(v_j) = 1 and v_j #>> '{0,contents,body,contents,2,text}' = v_price || ' 點'
        and v_j::text like '%' || v_sn || '%' and v_j::text like '%單號%' and v_j::text like '%若您沒有這筆消費，請盡快聯絡門市。%'
        and v_j #>> '{0,contents,footer,contents,0,action,uri}' = 'tel:' || v_tel
        and v_t like '%您剛剛用了 ' || v_price || ' 點%請盡快聯絡門市。';
      v_msg := v_msg || case when ok then '✅' else '🔴' end || ' ⓑ 卡片內容對：「' || coalesce(v_t, '（沒有）') || '」' || E'\n';

      -- ⓒ 差 1 點、設成不傳：App 照樣留、LINE 都不排
      update orgs set wallet_line_limit = v_price + 1 where id = v_org;
      v_j := public.pos_quick_checkout_tx(p_member_id => v_m, p_store_id => v_s,
        p_items => jsonb_build_array(jsonb_build_object('product_id', v_p, 'qty', 1)), p_points_used => v_price, p_idempotency_key => 'linetest-2');
      update orgs set wallet_line_limit = null where id = v_org;
      v_j := public.pos_quick_checkout_tx(p_member_id => v_m, p_store_id => v_s,
        p_items => jsonb_build_array(jsonb_build_object('product_id', v_p, 'qty', 1)), p_points_used => v_price, p_idempotency_key => 'linetest-3');
      select count(*) into v_n from app_notifications n join wallet_txns w on w.id = n.ref_id where w.idempotency_key like 'linetest-%';
      ok := v_n = 3 and (select count(*) from notification_deliveries d join app_notifications n on n.id = d.notification_id join wallet_txns w on w.id = n.ref_id
                          where w.idempotency_key like 'linetest-%') = 1;
      v_msg := v_msg || case when ok then '✅' else '🔴' end || ' ⓒ 差 1 點、設成不傳：App 照樣留一則，LINE 都不傳' || E'\n';

      -- ⓓ 總部扣點到門檻：卡片寫原因，不寫後台的說明
      update orgs set wallet_line_limit = 30 where id = v_org;
      v_j := public.admin_wallet_adjust_tx(v_m, 'deduct', 'bonus', 30, 'fix', '內部說明不可以給客人看');
      select n.id into v_nid from app_notifications n join wallet_adjustments a on a.txn_id = n.ref_id where a.note = '內部說明不可以給客人看';
      v_j := public._push_messages(v_nid);
      ok := exists (select 1 from notification_deliveries where notification_id = v_nid)
        and v_j::text like '%操作錯誤更正%' and v_j::text not like '%內部說明%' and v_j::text like '%若您對這筆扣點有疑問%';
      v_msg := v_msg || case when coalesce(ok, false) then '✅' else '🔴' end || ' ⓓ 總部扣點：「' || coalesce(v_j #>> '{0,altText}', '（沒有）') || '」' || E'\n';

      -- ⓔ 門檻設定：這一格能改、不能填 0、可以設成不傳，其他三格不動
      v_j := public.admin_wallet_save_limits_tx('{"line":900}'::jsonb);
      ok := (v_j ->> 'ok')::boolean and (select wallet_line_limit = 900 and wallet_adjust_limit = 1000 and wallet_topup_max = 10000 from orgs where id = v_org);
      ok := ok and (public.admin_wallet_save_limits_tx('{"line":0}'::jsonb) ->> 'reason') = 'bad_amount';
      v_j := public.admin_wallets_tx();
      ok := ok and (v_j ->> 'line_limit')::bigint = 900;
      v_j := public.admin_wallet_save_limits_tx('{"line":null}'::jsonb);
      ok := ok and (select wallet_line_limit is null from orgs where id = v_org);
      v_msg := v_msg || case when ok then '✅' else '🔴' end || ' ⓔ 門檻能改、不能填 0、可以設成不傳，其他三格不動' || E'\n';
      raise exception 'migi_rollback|%', v_msg;
    exception when others then
      if sqlerrm not like 'migi_rollback|%' then v_msg := v_msg || '🔴 測到一半出錯：' || sqlerrm; end if;
    end;
    perform set_config('request.jwt.claims', '', true);
  end if;
  perform set_config('migi.wallet_line', v_msg, true);
end $$;

-- 驗證（單一 SELECT）
select '① 傳 LINE 的門檻：' || coalesce(wallet_line_limit::text, '不設') || ' 點' as 檢查,
       case when wallet_line_limit = 600 then '✅' else '🔴' end as 結果 from orgs
union all
select '② 成桌、牌局結束、日報照舊會傳；卡片函式前端叫不動',
       case when pg_get_functiondef('public._push_enqueue()'::regprocedure) like '%''table_ok'', ''settle'', ''daily_report''%'
             and pg_get_functiondef('public._push_messages(uuid)'::regprocedure) like '%_push_settle_flex%'
             and not has_function_privilege('authenticated', 'public._push_point_flex(uuid)', 'execute')
             and not has_function_privilege('anon', 'public._push_point_flex(uuid)', 'execute') then '✅' else '🔴' end
union all
select '③ 門檻與錢包清單：登入的人叫得動，沒登入的叫不動',
       case when has_function_privilege('authenticated', 'public.admin_wallet_save_limits_tx(jsonb)', 'execute')
             and has_function_privilege('authenticated', 'public.admin_wallets_tx()', 'execute')
             and not has_function_privilege('anon', 'public.admin_wallet_save_limits_tx(jsonb)', 'execute') then '✅' else '🔴' end
union all
select '④ 測試沒有留下東西：用點數的通知 ' || (select count(*) from app_notifications where type = 'point_spend') || ' 則、流水 ' || (select count(*) from wallet_txns) || ' 筆',
       case when not exists (select 1 from orders where idempotency_key like 'linetest-%') and not exists (select 1 from wallet_adjustments where note like '%內部說明%') then '✅' else '🔴' end
union all
select '⑤ 行為測試' || E'\n' || coalesce(nullif(current_setting('migi.wallet_line', true), ''), '🔴 沒有測試訊息'), '看左邊每一格';
