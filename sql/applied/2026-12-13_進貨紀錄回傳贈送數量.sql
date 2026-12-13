/* 進價紀錄與「依供應商」多回 free_qty：畫面才寫得出「25 包 × $40　贈 1 包」
   （2026-12-13 使用者：「要讓採購人員一看就知道單價多少，一看就知道有搭贈」）。只多一個鍵，其他不變。 */
do $$
declare
  d text := replace(pg_get_functiondef('public.admin_inv_buys_tx(uuid,date,date,uuid)'::regprocedure), chr(13), '');
  o text := 'i.unit, l.qty, l.amount, r.created_at as ord';
begin
  if (length(d) - length(replace(d, o, ''))) / length(o) <> 1 then raise exception '對不上：%', o; end if;
  execute replace(d, o, 'i.unit, l.qty, l.free_qty, l.amount, r.created_at as ord');
end $$;

do $$
declare j jsonb;
begin
  perform set_config('request.jwt.claims', jsonb_build_object('sub', (select auth_uid from staff where role = 'owner' and auth_uid is not null and deleted_at is null limit 1), 'role', 'authenticated')::text, true);
  j := public.admin_inv_buys_tx('22222222-2222-2222-2222-222222222222', null, null, (select id from inv_items where name = '炸醬乾麵'));
  perform set_config('request.jwt.claims', '', true);
  perform set_config('migi.a', (j->'rows'->0->>'date') || '　' || trim_scale((j->'rows'->0->>'qty')::numeric) || ' 包、贈 ' || (j->'rows'->0->>'free_qty') || '、共 ' || jsonb_array_length(j->'rows') || ' 次', true);
end $$;
select * from (values
  (1, '炸醬乾麵最近一次', current_setting('migi.a', true), current_setting('migi.a', true) like '2026-12-04　26 包、贈 1、共 % 次'),
  (2, '登入才叫得動、只有一個版本', null, (select count(*) = 1 and bool_and(has_function_privilege('authenticated', oid, 'execute') and not has_function_privilege('anon', oid, 'execute')) from pg_proc where proname = 'admin_inv_buys_tx'))
) v(序, 檢查, 實際, 通過);
