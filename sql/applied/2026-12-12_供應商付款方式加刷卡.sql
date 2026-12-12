-- 2026-12-12 供應商付款方式加「刷卡」（使用者）
--
-- · pay_methods 多一個值 card；現金、匯款、刷卡可以複選
-- · 改兩個地方：資料表的約束、admin_inv_supplier_save_tx 裡兩處檢查（簽名與授權不變）
-- · 行為測試在子交易裡跑，跑完退掉

alter table public.inv_suppliers drop constraint if exists inv_suppliers_pay_methods_check;
alter table public.inv_suppliers add constraint inv_suppliers_pay_methods_check check (pay_methods <@ array['cash', 'transfer', 'card']::text[]);

do $migi$
declare
  v text := pg_get_functiondef('public.admin_inv_supplier_save_tx(uuid, jsonb)'::regprocedure);
  a text := $a$'cash', 'transfer')$a$;
begin
  if v !~ $q$'transfer', 'card'$q$ then
    if (length(v) - length(replace(v, a, ''))) / length(a) <> 2 then raise exception 'supplier_save 對不上，沒有改'; end if;
    execute replace(v, a, $b$'cash', 'transfer', 'card')$b$);
  end if;
end $migi$;

do $t$
declare
  v_uid uuid := (select auth_uid from staff where role in ('owner', 'hq') and auth_uid is not null and deleted_at is null order by role desc limit 1);
  v_id  uuid;
  r     jsonb;
  v_msg text := '';
begin
  begin
    perform set_config('request.jwt.claims', json_build_object('sub', v_uid, 'role', 'authenticated')::text, true);
    r := public.admin_inv_supplier_save_tx(null, jsonb_build_object('name', '刷卡測試行', 'pay_methods', jsonb_build_array('card', 'cash')));
    v_id := (r->>'id')::uuid;
    v_msg := case when (select pay_methods = array['card', 'cash'] from inv_suppliers where id = v_id) then '✅' else '🔴 ' || r::text end || ' 刷卡＋現金存得進去';
    r := public.admin_inv_supplier_save_tx(v_id, jsonb_build_object('name', '刷卡測試行', 'pay_methods', jsonb_build_array('cash', 'transfer')));
    v_msg := v_msg || '　' || case when (r->>'ok')::boolean then '✅' else '🔴 ' || r::text end || ' 原本的現金、匯款照舊';
    r := public.admin_inv_supplier_save_tx(v_id, jsonb_build_object('name', '刷卡測試行', 'pay_methods', jsonb_build_array('xx')));
    v_msg := v_msg || '　' || case when r->>'reason' = 'bad_pay_method' then '✅' else '🔴 ' || r::text end || ' 不認得的照樣擋';
    raise exception 'migi_rollback';
  exception when others then
    if sqlerrm <> 'migi_rollback' then v_msg := v_msg || '　🔴 ' || sqlerrm; end if;
  end;
  perform set_config('migi.t', v_msg, true);
end $t$;

select '① 約束與函式都收刷卡' as "檢查",
       case when (select pg_get_constraintdef(oid) ~ 'card' from pg_constraint where conname = 'inv_suppliers_pay_methods_check')
             and (select count(*) = 1 and bool_and(prosrc ~ $q$'transfer', 'card'$q$) from pg_proc where pronamespace = 'public'::regnamespace and proname = 'admin_inv_supplier_save_tx') then '✅' else '🔴' end as "結果"
union all
select '② 行為', coalesce(nullif(current_setting('migi.t', true), ''), '🔴 沒有訊息')
union all
select '③ 測試資料沒有留下', case when not exists (select 1 from inv_suppliers where name = '刷卡測試行') then '✅' else '🔴' end
order by 1;
