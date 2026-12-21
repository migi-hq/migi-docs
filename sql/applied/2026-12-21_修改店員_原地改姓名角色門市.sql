-- ============================================================================
-- 2026-12-21  修改店員：原地改姓名、角色、門市（admin_update_staff_tx）
-- ----------------------------------------------------------------------------
-- 起因：店員管理改成「清單＋右邊卡片」（使用者：以進銷存為範本統一後台 UI），
--      點一位店員要能改他的姓名、角色、門市。
--
-- 🔴 為什麼不用 grant_staff_tx：它用「同一位會員＋同一間店」找那一列，
--    換門市時找不到 ⇒ 多建一列新的（新的 staff_id），舊的那列還留著。
--    結果是同一個人有兩個店員身分，而他過去的操作紀錄（開桌、收桌、進貨…）
--    掛在舊的 staff_id 上，跟新身分斷開。這支是原地改那一列，staff_id 不變。
--
-- 擋牆：
--   · 總部權限（跟 grant_staff_tx、revoke_staff_tx 同一個權限碼）
--   · 姓名必填、角色只能是四種之一、門市要是這個機構還在的門市（空的 ＝ 不限門市）
--   · 不能改自己的角色 —— 執行長把自己改成店員，下一秒就進不了後台、也沒人救得回來
--   · 同一位會員在同一間店只能有一列（uq_staff_member_store 也會擋，這裡先講人話）
-- 操作者從登入身分取，記在 updated_by。
-- ============================================================================

create or replace function public.admin_update_staff_tx(
  p_staff_id uuid, p_store_id uuid, p_role text, p_name text)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $$
declare
  v_me   uuid;
  v_org  uuid;
  v_mem  uuid;
  v_role text;
  v_name text;
begin
  if not public.can('staff.write') then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部可以修改店員');
  end if;
  select staff_id into v_me from public.current_staff();

  v_name := nullif(trim(coalesce(p_name, '')), '');
  if v_name is null then
    return jsonb_build_object('ok', false, 'reason', 'name_required', 'message', '請填店員的真實姓名');
  end if;
  if p_role is null or p_role not in ('floor', 'manager', 'hq', 'owner') then
    return jsonb_build_object('ok', false, 'reason', 'invalid_role', 'message', '角色只能是店員、店長、總部或執行長');
  end if;

  select s.org_id, s.member_id, s.role into v_org, v_mem, v_role
    from staff s
   where s.id = p_staff_id and s.deleted_at is null and s.org_id = public.current_org_id();
  if v_org is null then
    return jsonb_build_object('ok', false, 'reason', 'not_found', 'message', '找不到這位店員，或他已經被移除');
  end if;

  if p_staff_id = v_me and p_role <> v_role then
    return jsonb_build_object('ok', false, 'reason', 'self_role', 'message', '不能改自己的角色，請另一位總部或執行長幫你改');
  end if;

  if p_store_id is not null and not exists (
       select 1 from stores st where st.id = p_store_id and st.org_id = v_org and st.deleted_at is null) then
    return jsonb_build_object('ok', false, 'reason', 'store_not_found', 'message', '找不到這間門市');
  end if;

  if v_mem is not null and exists (
       select 1 from staff s
        where s.member_id = v_mem and s.id <> p_staff_id and s.deleted_at is null
          and s.store_id is not distinct from p_store_id) then
    return jsonb_build_object('ok', false, 'reason', 'duplicate', 'message', '他在這間門市已經有一個店員身分');
  end if;

  update staff
     set name = v_name, role = p_role, store_id = p_store_id,
         updated_at = now(), updated_by = v_me
   where id = p_staff_id;

  return jsonb_build_object('ok', true, 'staff_id', p_staff_id, 'name', v_name, 'role', p_role, 'store_id', p_store_id);
end $$;

revoke execute on function public.admin_update_staff_tx(uuid, uuid, text, text) from public;
revoke execute on function public.admin_update_staff_tx(uuid, uuid, text, text) from anon;
grant  execute on function public.admin_update_staff_tx(uuid, uuid, text, text) to authenticated;

-- ── 驗證（單一 SELECT，不寫入、不 raise） ────────────────────────────────
with f as (
  select p.oid, p.prosecdef, p.proacl, pg_get_functiondef(p.oid) as d
    from pg_proc p
   where p.pronamespace = 'public'::regnamespace and p.proname = 'admin_update_staff_tx'
)
select concat_ws(E'\n',
  case when (select count(*) from f) = 1 then '✅ ① 函式在，只有一個版本' else '🔴 ① 版本數 ' || (select count(*) from f) end,
  case when (select prosecdef from f) then '✅ ② SECURITY DEFINER' else '🔴 ② 不是 DEFINER' end,
  case when (select d ~ 'if not public\.can\(''staff\.write''\)' from f) then '✅ ③ 開頭有總部權限檢查' else '🔴 ③ 沒有權限檢查' end,
  case when (select exists (select 1 from aclexplode((select proacl from f)) a
                             where a.grantee = 'authenticated'::regrole::oid and a.privilege_type = 'EXECUTE'))
       then '✅ ④ 登入的人叫得動（後台要用）' else '🔴 ④ authenticated 沒有執行權' end,
  case when (select not exists (select 1 from aclexplode((select proacl from f)) a
                                 where a.grantee in (0, 'anon'::regrole::oid) and a.privilege_type = 'EXECUTE'))
       then '✅ ⑤ 沒登入的人叫不動（PUBLIC 與 anon 都沒有）' else '🔴 ⑤ anon 或 PUBLIC 還有執行權' end,
  case when (select d ~ 'updated_by\s*=\s*v_me' from f) then '✅ ⑥ 操作者從登入身分取，記在 updated_by' else '🔴 ⑥ 沒有記操作者' end
) as "驗證";
