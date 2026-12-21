/* ============================================================
   行為測試：作廢的訂單記在作廢那天（每月損益 _fin_pnl_core）
   2026-12-22 · 在 Supabase Dashboard 跑（要寫入，唯讀 MCP 跑不了）
   ⚠ 整段在交易裡做完就 raise 'migi_rollback' 回滾：上線日、訂單、庫存一筆都不會留下
     （CLAUDE.md 硬規則 1.8：這份是「故意不要提交」的那一種，所以可以 raise）

   ⓐ 上個月以前付款、今天作廢：付款那個月不變，這個月少那張單的金額      ← 這一份要修的事
   ⓑ 各營收類別也一起扣（不是只扣總數）
   ⓒ 上線日之前付款的單，今天作廢：這個月不扣（沒算進去過，就沒有東西要扣）
   ⓓ 正對照：舊寫法（只算 paid）下，付款那個月會少 —— 證明 ⓐ 真的測到了東西
   ============================================================ */
do $$
declare
  v_msg text := '';
  v_org uuid; v_store uuid; v_id uuid; v_pay bigint; v_pm date; v_cm date;
  v_id2 uuid; v_store2 uuid; v_paid2 timestamptz;
  r0 jsonb; r1 jsonb; r2 jsonb; r3 jsonb;
  a0 bigint; a1 bigint; c0 bigint; c1 bigint; t0 jsonb; t1 jsonb; old_before bigint; old_after bigint;
begin
  begin
    v_cm := date_trunc('month', public._biz_date(now()))::date;

    -- 樣本：真客人、已付款、付款在這個月以前的一張單
    select o.id, o.org_id, o.store_id, o.payable, date_trunc('month', public._biz_date(o.paid_at))::date
      into v_id, v_org, v_store, v_pay, v_pm
      from orders o join members mb on mb.id = o.member_id
     where o.status = 'paid' and o.deleted_at is null and not mb.is_test and o.paid_at is not null and o.payable > 0
       and public._biz_date(o.paid_at) < v_cm
     order by o.paid_at desc limit 1;
    if v_id is null then raise exception '找不到樣本：沒有這個月以前付款的真客人訂單'; end if;

    update orgs set live_from = timestamptz '2000-01-01' where id = v_org;   -- 交易內暫時設早，讓訂單算進營收

    r0 := public._fin_pnl_core(v_org, v_store);
    a0 := (select (x->>'rev_total')::bigint from jsonb_array_elements(r0) x where (x->>'month')::date = v_pm);
    c0 := coalesce((select (x->>'rev_total')::bigint from jsonb_array_elements(r0) x where (x->>'month')::date = v_cm), 0);
    t0 := (select x->'rev' from jsonb_array_elements(r0) x where (x->>'month')::date = v_cm);

    old_before := (select coalesce(sum(o.payable), 0) from orders o join members mb on mb.id = o.member_id
                   where o.store_id = v_store and o.status = 'paid' and o.deleted_at is null and not mb.is_test
                     and date_trunc('month', public._biz_date(o.paid_at))::date = v_pm);   -- 舊寫法（只算 paid）下付款那個月的總額

    update orders set status = 'void' where id = v_id;   -- 觸發器 _audit_void 會寫 voided_at = now()

    r1 := public._fin_pnl_core(v_org, v_store);
    a1 := (select (x->>'rev_total')::bigint from jsonb_array_elements(r1) x where (x->>'month')::date = v_pm);
    c1 := coalesce((select (x->>'rev_total')::bigint from jsonb_array_elements(r1) x where (x->>'month')::date = v_cm), 0);
    t1 := (select x->'rev' from jsonb_array_elements(r1) x where (x->>'month')::date = v_cm);

    v_msg := v_msg || case when a1 = a0 then '✅' else '🔴' end
      || format(' ⓐ 付款那個月（%s）不變：%s → %s', to_char(v_pm, 'YYYY-MM'), a0, a1) || E'\n'
      || case when c1 = c0 - v_pay then '✅' else '🔴' end
      || format(' ⓐ 這個月（%s）少 %s：%s → %s', to_char(v_cm, 'YYYY-MM'), v_pay, c0, c1) || E'\n';

    -- ⓑ 各營收類別加起來的變動 ＝ 那張單品項金額加總的負數
    v_msg := v_msg || case when
        (select coalesce(sum(v::bigint), 0) from jsonb_each_text(coalesce(t1, '{}')) e(k, v))
      - (select coalesce(sum(v::bigint), 0) from jsonb_each_text(coalesce(t0, '{}')) e(k, v))
      = -(select coalesce(sum(line_total), 0) from order_items where order_id = v_id)
      then '✅' else '🔴' end || ' ⓑ 各營收類別也一起扣' || E'\n';

    -- ⓓ 正對照：舊寫法只算 paid ⇒ 付款那個月會少這張單
    old_after := (select coalesce(sum(o.payable), 0) from orders o join members mb on mb.id = o.member_id
                   where o.store_id = v_store and o.status = 'paid' and o.deleted_at is null and not mb.is_test
                     and date_trunc('month', public._biz_date(o.paid_at))::date = v_pm);
    v_msg := v_msg || case when old_before - old_after = v_pay then '✅' else '🔴' end
      || format(' ⓓ 正對照：舊寫法下付款那個月會少 %s（%s → %s）', v_pay, old_before, old_after) || E'\n';

    -- ⓒ 上線日之前付款的另一張單：把上線日設在它付款之後，再作廢 ⇒ 這個月不扣
    select o.id, o.store_id, o.paid_at into v_id2, v_store2, v_paid2
      from orders o join members mb on mb.id = o.member_id
     where o.org_id = v_org and o.status = 'paid' and o.deleted_at is null and not mb.is_test and o.paid_at is not null
       and o.payable > 0 and o.id <> v_id and public._biz_date(o.paid_at) < v_cm
     order by o.paid_at desc limit 1;
    if v_id2 is null then
      v_msg := v_msg || '⚪ ⓒ 找不到第二張樣本，這一格測不了' || E'\n';
    else
      update orgs set live_from = v_paid2 + interval '1 second' where id = v_org;
      r2 := public._fin_pnl_core(v_org, v_store2);
      update orders set status = 'void' where id = v_id2;
      r3 := public._fin_pnl_core(v_org, v_store2);
      v_msg := v_msg || case when
          coalesce((select (x->>'rev_total')::bigint from jsonb_array_elements(r3) x where (x->>'month')::date = v_cm), 0)
        = coalesce((select (x->>'rev_total')::bigint from jsonb_array_elements(r2) x where (x->>'month')::date = v_cm), 0)
        then '✅' else '🔴' end || ' ⓒ 上線日之前付款的單作廢，這個月不扣' || E'\n';
    end if;

    raise exception 'migi_rollback';
  exception when others then
    if sqlerrm <> 'migi_rollback' then v_msg := v_msg || '🔴 中途出錯：' || sqlerrm || E'\n'; end if;
    perform set_config('migi.void_test', v_msg, true);
  end;
end $$;

select coalesce(nullif(current_setting('migi.void_test', true), ''), '🔴 沒有測試訊息') as "行為測試（已回滾）";
