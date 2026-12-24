-- 會員 App「點數紀錄」頁寫出哪些贈點、哪天到期（2026-12-24 使用者：「期限就寫在點數頁就好」）
--
--   畫面：餘額正下方一行寫最快到期的，點了看全部（12-25 定）。
--   get_wallet_tx 多回 bonus_expiring：[{on, points}]，同一天到期的加在一起，近的在前。
--   沒有設期限、已經用完、已經過期的不列；都沒有 ⇒ 空陣列，畫面不出現那一行。
--   只多一個欄位，舊版 App 不受影響。

do $$
declare d text := pg_get_functiondef('public.get_wallet_tx(uuid,integer)'::regprocedure); k text := '''coupons'',      v_coupons,';
begin
  if d not like '%bonus_expiring%' then
    if (length(d) - length(replace(d, k, ''))) / length(k) <> 1 then raise exception '要換的那一句不是剛好出現一次'; end if;
    execute replace(d, k, k || '
    -- 2026-12-25：有期限的贈點，照到期日加總（wallet_bonus_lots）
    ''bonus_expiring'', coalesce((select jsonb_agg(jsonb_build_object(''on'', x.expires_on, ''points'', x.pts) order by x.expires_on)
       from (select l.expires_on, sum(l.remaining) as pts from wallet_bonus_lots l
              where l.member_id = p_member_id and l.remaining > 0 and l.expires_on >= (now() at time zone ''Asia/Taipei'')::date
              group by l.expires_on) x), ''[]''::jsonb),');
  end if;
end $$;

-- ── 行為測試：借測試帳號造三批贈點，看完整段回滾 ───────────────────────
do $$
declare v_m uuid; v_line text; v_org uuid; v_t date := (now() at time zone 'Asia/Taipei')::date; v_txn uuid; v_j jsonb; v_before jsonb; v_msg text := ''; ok boolean;
begin
  select m.id, m.line_user_id, m.org_id into v_m, v_line, v_org from members m join wallets w on w.member_id = m.id
   where m.is_test and m.line_user_id is not null and m.deleted_at is null order by m.created_at limit 1;
  if v_m is null then v_msg := '⚪ 找不到綁了登入身分的測試帳號，測不了';
  else
    ok := false;
    begin perform public.get_wallet_tx(v_m); exception when others then ok := sqlstate = '28000'; end;
    v_msg := v_msg || case when ok then '✅' else '🔴' end || ' ⓞ 沒登入的人看不到' || E'\n';
    perform set_config('request.jwt.claims', jsonb_build_object('sub', gen_random_uuid(), 'role', 'authenticated', 'app_metadata', jsonb_build_object('line_user_id', v_line))::text, true);
    begin
      delete from wallet_bonus_uses u using wallet_bonus_lots l where l.id = u.lot_id and l.member_id = v_m;
      delete from wallet_bonus_lots where member_id = v_m;
      v_before := public.get_wallet_tx(v_m);
      ok := v_before -> 'bonus_expiring' = '[]'::jsonb and v_before ? 'balance' and v_before ? 'coupons' and v_before ? 'next_tier_gap';
      v_msg := v_msg || case when ok then '✅' else '🔴' end || ' ⓐ 沒有期限的贈點 ⇒ 不寫，其他欄位都還在' || E'\n';

      for i in 1..5 loop
        insert into wallet_txns (org_id, member_id, type, amount, status, counter_account, idempotency_key, note)
        values (v_org, v_m, 'adjust', 100, 'completed', 'promo_expense', 'expshow-' || i, '測試') returning id into v_txn;
        update wallet_bonus_lots set expires_on = case i when 1 then v_t + 60 when 2 then v_t + 10 when 3 then v_t + 10 when 4 then null else v_t - 1 end,
               granted_on = v_t - 30 where txn_id = v_txn;
      end loop;
      v_j := public.get_wallet_tx(v_m) -> 'bonus_expiring';
      ok := v_j = jsonb_build_array(jsonb_build_object('on', v_t + 10, 'points', 200), jsonb_build_object('on', v_t + 60, 'points', 100));
      v_msg := v_msg || case when ok then '✅' else '🔴 ' || coalesce(v_j::text, '') end || ' ⓑ 同一天的加在一起、近的在前；沒期限的與已經過期的不列' || E'\n';

      update wallet_bonus_lots set remaining = 0 where txn_id = (select id from wallet_txns where idempotency_key = 'expshow-1');
      ok := public.get_wallet_tx(v_m) -> 'bonus_expiring' = jsonb_build_array(jsonb_build_object('on', v_t + 10, 'points', 200));
      v_msg := v_msg || case when ok then '✅' else '🔴' end || ' ⓒ 已經用完的那一批不再列' || E'\n';
      raise exception 'migi_rollback';
    exception when others then
      if sqlerrm <> 'migi_rollback' then v_msg := v_msg || '🔴 測到一半出錯：' || sqlerrm; end if;
    end;
    perform set_config('request.jwt.claims', '', true);
  end if;
  perform set_config('migi.expshow', v_msg, true);
end $$;

-- 驗證（單一 SELECT）
select '① 錢包資料多回贈點到期日，只有一個版本' as 檢查,
       case when (select count(*) from pg_proc where pronamespace = 'public'::regnamespace and proname = 'get_wallet_tx') = 1
             and pg_get_functiondef('public.get_wallet_tx(uuid,integer)'::regprocedure) like '%bonus_expiring%' then '✅' else '🔴' end as 結果
union all
select '② 登入的人叫得動', case when has_function_privilege('authenticated', 'public.get_wallet_tx(uuid,integer)', 'execute') then '✅' else '🔴' end
union all
select '③ 測試資料都回滾了', case when (select count(*) from public.wallet_txns where idempotency_key like 'expshow-%') = 0 then '✅' else '🔴' end
union all
select '④ 行為測試' || E'\n' || coalesce(nullif(current_setting('migi.expshow', true), ''), '🔴 沒有訊息'),
       case when current_setting('migi.expshow', true) like '%ⓒ%' and current_setting('migi.expshow', true) not like '%🔴%' then '✅' else '🔴' end;
