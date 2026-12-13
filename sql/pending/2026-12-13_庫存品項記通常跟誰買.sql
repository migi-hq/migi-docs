/* ============================================================
   庫存品項記「通常跟誰買」（2026-12-13 使用者：「通常會顯示 供應商嗎?」「或是歷史進貨紀錄或價格」）

   inv_items.supplier_id     空的＝還沒指定；偶爾跟別家買照樣開單，不會改掉它
   admin_inv_item_supplier_tx 在庫存總覽的卡片上選（只有總部與老闆）
   admin_inv_receipt_post_tx  還沒指定的，第一次入庫時自動記成那一家（同 Square：開過單就把品項跟供應商連起來）
   admin_inv_overview_tx      多回 supplier_id、supplier
   最後照使用者在單價表填的，把現有品項一次填好（鑰匙圈沒填過，留空）
   ============================================================ */
alter table public.inv_items add column if not exists supplier_id uuid references public.inv_suppliers(id);
comment on column public.inv_items.supplier_id is '通常跟誰買；還沒指定的第一次入庫時自動記。實際每次跟誰買看進貨單';

create or replace function public.admin_inv_item_supplier_tx(p_item uuid, p_supplier uuid)
returns jsonb language plpgsql security definer set search_path = public as $f$
begin
  if not public.can('finance.write') then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部可以設定跟誰買');
  end if;
  if p_supplier is not null and not exists (select 1 from inv_suppliers where id = p_supplier and org_id = public.current_org_id()) then
    return jsonb_build_object('ok', false, 'reason', 'bad_supplier', 'message', '找不到這個供應商');
  end if;
  update inv_items set supplier_id = p_supplier, updated_at = now(), updated_by_staff_id = (select staff_id from public.current_staff())
   where id = p_item and org_id = public.current_org_id();
  if not found then
    return jsonb_build_object('ok', false, 'reason', 'not_found', 'message', '找不到這個品項');
  end if;
  return jsonb_build_object('ok', true);
end $f$;
revoke execute on function public.admin_inv_item_supplier_tx(uuid, uuid) from public, anon;
grant execute on function public.admin_inv_item_supplier_tx(uuid, uuid) to authenticated;

create function pg_temp._rep(d text, o text, n text) returns text language plpgsql as $p$
declare c int;
begin
  o := replace(o, chr(13), ''); n := replace(n, chr(13), '');   -- 從 Windows 貼過來換行會多一個 CR
  c := (length(d) - length(replace(d, o, ''))) / length(o);
  if c <> 1 then raise exception '對不上（% 處）：%', c, left(o, 90); end if;
  return replace(d, o, n);
end $p$;
do $$
declare d text;
begin
  d := replace(pg_get_functiondef('public.admin_inv_overview_tx(uuid)'::regprocedure), chr(13), '');
  execute pg_temp._rep(d, $q$'active', i.is_active, 'is_stock', i.is_stock,$q$,
    $q$'active', i.is_active, 'is_stock', i.is_stock, 'supplier_id', i.supplier_id, 'supplier', (select p.name from inv_suppliers p where p.id = i.supplier_id),$q$);

  d := replace(pg_get_functiondef('public.admin_inv_receipt_post_tx(uuid,uuid,date,text,text,jsonb,uuid,text,bigint)'::regprocedure), chr(13), '');
  d := pg_temp._rep(d, $q$where pl.item_id = it.id and pr.status = 'posted' and pr.received_on > p_date);$q$, $q$where pl.item_id = it.id and pr.status = 'posted' and pr.received_on > p_date);
      update inv_items set supplier_id = p_supplier where id = it.id and supplier_id is null and p_supplier is not null;$q$);
  d := pg_temp._rep(d, $q$where pl.item_id = v_item and pr.status = 'posted' and pr.received_on > p_date);$q$, $q$where pl.item_id = v_item and pr.status = 'posted' and pr.received_on > p_date);
        update inv_items set supplier_id = p_supplier where id = v_item and supplier_id is null and p_supplier is not null;$q$);
  execute d;
end $$;

update public.inv_items i set supplier_id = s.id
  from (values
    ('紅家牛肉麵', array['炸醬乾麵', '椒麻乾麵', '刀削牛肉麵', '刀削豬肉麵']),
    ('友利水餃', array['水餃']),
    ('馬芬厚片', array['厚片']),
    ('合懋', array['薯條', '雞塊', '雞米花', '起司條', '薯餅', '鍋燒意麵', '鍋燒粉', '醬油', '番茄醬', '沙茶醬', '辣椒醬', '胡椒粉', '沙拉油', '醋']),
    ('宵賈宵旺', array['豬肉片', '長蟹肉棒', '蝦卵', '小貢丸']),
    ('尚青', array['雞蛋', '青江菜']),
    ('全聯', array['零食']),
    ('太古可口可樂', array['二氧化碳7.5公斤桶裝', '可口可樂ZERO汽水糖漿袋10L', '可口可樂汽水糖漿袋20L', '雪碧汽水糖漿袋10L', '飛想茶檸檬紅茶糖漿袋10L', '美粒果清果汁柳橙糖漿袋10L', '美粒果清果汁蘋果糖漿袋10L'])
  ) v(sup, names) join public.inv_suppliers s on s.name = v.sup
 where i.name = any(v.names) and i.supplier_id is null;

-- 測試（子交易裡做、做完退回）
do $$
declare
  v_owner uuid := (select auth_uid from staff where role = 'owner' and auth_uid is not null and deleted_at is null limit 1);
  v_store uuid := '22222222-2222-2222-2222-222222222222';
  v_today date := (now() at time zone 'Asia/Taipei')::date;
  s1 uuid := (select id from inv_suppliers where name = '全聯'); s2 uuid := (select id from inv_suppliers where name = '合懋');
  k uuid := (select id from inv_items where name = '鑰匙圈'); w uuid := (select id from inv_items where name = '薯條');
  j jsonb; a text := '⚪ 沒跑到'; b text := '⚪ 沒跑到';
begin
  begin
    perform set_config('request.jwt.claims', jsonb_build_object('sub', v_owner, 'role', 'authenticated')::text, true);
    j := public.admin_inv_receipt_post_tx(v_store, s1, v_today, null, null, jsonb_build_array(jsonb_build_object('kind','item','item_id',k,'qty',1,'amount',10), jsonb_build_object('kind','item','item_id',w,'qty',1,'amount',10)), null, 'incl');
    a := coalesce(j->>'message', 'ok') || '、鑰匙圈 ' || (select s.name from inv_items i join inv_suppliers s on s.id = i.supplier_id where i.id = k)
         || '、薯條 ' || (select s.name from inv_items i join inv_suppliers s on s.id = i.supplier_id where i.id = w);
    j := public.admin_inv_item_supplier_tx(k, s2);
    b := coalesce(j->>'message', 'ok') || '、' || (select x->>'supplier' from jsonb_array_elements(public.admin_inv_overview_tx(v_store)->'items') x where x->>'id' = k::text);
    j := public.admin_inv_item_supplier_tx(k, gen_random_uuid());
    b := b || '、亂選 ' || coalesce(j->>'reason', '🔴 沒擋');
    raise exception 'migi_rollback';
  exception when others then if sqlerrm <> 'migi_rollback' then a := '🔴 ' || sqlerrm; end if;
  end;
  perform set_config('request.jwt.claims', '', true);
  perform set_config('migi.a', a, true); perform set_config('migi.b', b, true);
end $$;

select * from (values
  (1, '品項都填好了（只剩鑰匙圈）', (select string_agg(name, '、') from public.inv_items where supplier_id is null), (select coalesce(string_agg(name, '、'), '') = '鑰匙圈' from public.inv_items where supplier_id is null)),
  (2, '入庫自動記、已經有的不改', current_setting('migi.a', true), current_setting('migi.a', true) = 'ok、鑰匙圈 全聯、薯條 合懋'),
  (3, '手動改、清單看得到、亂選擋下', current_setting('migi.b', true), current_setting('migi.b', true) = 'ok、合懋、亂選 bad_supplier'),
  (4, '沒登入叫不動', null, (select bool_and(not has_function_privilege('anon', oid, 'execute') and has_function_privilege('authenticated', oid, 'execute')) from pg_proc where proname in ('admin_inv_item_supplier_tx', 'admin_inv_receipt_post_tx', 'admin_inv_overview_tx')))
) v(序, 檢查, 實際, 通過);
