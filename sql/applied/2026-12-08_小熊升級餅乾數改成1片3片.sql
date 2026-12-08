/* ============================================================
   小熊升級要的餅乾數：Lv1→2 只要 1 片、Lv2→3 只要 3 片（2026-12-08 使用者）
   ------------------------------------------------------------
   原本：每一級都要 100 成長值（小熊餅乾一片 +10 ⇒ 每級 10 片），寫死在 feed_bear_tx 的 while 迴圈裡。
   現在：升一級要多少成長值只有一份 —— _bear_need(等級)
       Lv1 → 2    10（＝ 1 片餅乾）
       Lv2 → 3    30（＝ 3 片餅乾）
       Lv3 以上   100（＝ 10 片，維持原本）
   · 其他點心照舊：珍珠奶茶 +15、焦糖布丁 +25、提拉米蘇 +50（多出來的成長值帶到下一級）
   · member_app_state.bear.grow 的意思不變：這一級已經累積的成長值（原本剛好等於百分比，現在 Lv1、Lv2 不是）
     ⇒ 會員資料 get_my_profile_tx 的 app_state 多回一個 need（這一級要多少），前端用 grow ÷ need 畫進度條
   · 已經餵過的 9 位：把吃下去的成長值照新規則重新算一次等級（餅乾不會白吃）
       Lv1 10 → Lv2 0　　Lv1 20 → Lv2 10　　Lv1 30 → Lv2 20　　Lv1 90 → Lv3 50
       Lv2 20 → Lv3 80　Lv2 40 → Lv4 0
   ⚠ 簽名都沒變（create or replace），授權不會掉
   ============================================================ */

create or replace function public._bear_need(p_lv int)
returns int
language sql
immutable
set search_path to 'public'
as $$
  /* 小熊從這一級升到下一級要多少成長值 —— 全系統只有這一份（餵食、會員資料都讀它） */
  select case when coalesce(p_lv, 1) <= 1 then 10
              when p_lv = 2 then 30
              else 100 end
$$;
revoke execute on function public._bear_need(int) from public;
revoke execute on function public._bear_need(int) from anon, authenticated;

create or replace function public.feed_bear_tx(p_kind text, p_qty integer default 1, p_idem_key text default null::text)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_me    uuid := public.current_member_id();
  v_org   uuid;
  v_per   int;
  v_eat   jsonb;
  v_bear  jsonb;
  v_lv    int;
  v_grow  int;
  v_up    int := 0;
begin
  if v_me is null then raise exception '未登入或登入已過期，請重新開啟 App' using errcode = '28000'; end if;

  /* 每一種點心給多少成長值 —— 全系統只有這一份（前端點心櫃那幾個數字只是顯示） */
  v_per := case p_kind when 'cookie' then 10 when 'milktea' then 15 when 'pudding' then 25 when 'tiramisu' then 50 end;
  if v_per is null or coalesce(p_qty, 0) < 1 or p_qty > 99 then
    return jsonb_build_object('ok', false, 'reason', 'bad_args', 'message', '這個點心不能餵');
  end if;

  select org_id into v_org from members where id = v_me;

  /* 先把這隻小熊的那一列鎖住，連點兩下「全部餵」才不會兩個請求各加一次 */
  insert into member_app_state (member_id, org_id, bear, titles, updated_at)
  values (v_me, v_org, jsonb_build_object('lv', 1, 'grow', 0), '[]'::jsonb, now())
  on conflict (member_id) do nothing;
  perform 1 from member_app_state where member_id = v_me for update;

  /* 扣點心：沿用 consume_snack_tx（帳本、點心不夠、冪等鍵都在那裡） */
  v_eat := public.consume_snack_tx(v_org, v_me, p_kind, p_qty, null, p_idem_key);
  if not coalesce((v_eat ->> 'ok')::boolean, false) then
    return v_eat || jsonb_build_object('ok', false);
  end if;

  select bear into v_bear from member_app_state where member_id = v_me;
  v_lv   := greatest(1, coalesce((v_bear ->> 'lv')::int, 1));
  v_grow := greatest(0, coalesce((v_bear ->> 'grow')::int, 0));

  /* 同一把冪等鍵重送（網路重試）：點心沒有再扣 ⇒ 成長值也不能再加，回現在的樣子就好 */
  if coalesce((v_eat ->> 'spent')::boolean, false) then
    v_grow := v_grow + v_per * p_qty;
    /* 每一級要多少看 _bear_need（2026-12-08 起 Lv1 10、Lv2 30、之後 100） */
    while v_grow >= public._bear_need(v_lv) loop
      v_grow := v_grow - public._bear_need(v_lv); v_lv := v_lv + 1; v_up := v_up + 1;
    end loop;
    update member_app_state
       set bear = coalesce(bear, '{}'::jsonb) || jsonb_build_object('lv', v_lv, 'grow', v_grow),
           updated_at = now()
     where member_id = v_me;
  end if;

  return jsonb_build_object('ok', true,
    'spent', coalesce((v_eat ->> 'spent')::boolean, false),
    'added', case when coalesce((v_eat ->> 'spent')::boolean, false) then v_per * p_qty else 0 end,
    'lv', v_lv, 'grow', v_grow, 'need', public._bear_need(v_lv), 'lv_up', v_up,
    'kind', p_kind, 'total', coalesce((v_eat ->> 'total')::int, 0));
end $function$;

/* get_my_profile_tx：app_state 多回 need。只改那一行，其餘原封不動；改不到就整份不提交 */
do $$
declare
  v_def text := pg_get_functiondef('public.get_my_profile_tx'::regproc);
  v_new text;
begin
  v_new := replace(v_def,
    $a$'app_state', coalesce(s.bear, '{}'::jsonb),$a$,
    $b$'app_state', coalesce(s.bear, '{}'::jsonb) || jsonb_build_object('need', public._bear_need(coalesce((s.bear ->> 'lv')::int, 1))),$b$);
  if v_new = v_def then
    raise exception 'get_my_profile_tx 找不到 app_state 那一行，整份不提交';
  end if;
  execute v_new;
end $$;

/* 已經餵過的人：吃下去的成長值照新規則重算等級（舊規則每級 100） */
do $$
declare
  r record;
  v_tot int;
  v_lv  int;
begin
  for r in select member_id, greatest(1, coalesce((bear ->> 'lv')::int, 1)) as lv, greatest(0, coalesce((bear ->> 'grow')::int, 0)) as grow
             from member_app_state
            where bear ? 'lv'
              and (coalesce((bear ->> 'lv')::int, 1) > 1 or coalesce((bear ->> 'grow')::int, 0) > 0)
            for update
  loop
    v_tot := (r.lv - 1) * 100 + r.grow;
    v_lv  := 1;
    while v_tot >= public._bear_need(v_lv) loop
      v_tot := v_tot - public._bear_need(v_lv); v_lv := v_lv + 1;
    end loop;
    update member_app_state
       set bear = bear || jsonb_build_object('lv', v_lv, 'grow', v_tot), updated_at = now()
     where member_id = r.member_id;
  end loop;
end $$;

/* ── 驗證（單一 SELECT）── */
select concat_ws(E'\n',
  case when public._bear_need(1) = 10 and public._bear_need(2) = 30 and public._bear_need(3) = 100 and public._bear_need(25) = 100
       then '✅ ① 每級需求 10／30／100／100' else '🔴 ① 每級需求不對' end,
  case when pg_get_functiondef('public.feed_bear_tx'::regproc) ~ 'while v_grow >= public\._bear_need\(v_lv\)'
       then '✅ ② 餵食改讀 _bear_need' else '🔴 ② 餵食沒有讀 _bear_need' end,
  case when pg_get_functiondef('public.get_my_profile_tx'::regproc) ~ '''need'', public\._bear_need'
       then '✅ ③ 會員資料回傳 need' else '🔴 ③ 會員資料沒有 need' end,
  case when has_function_privilege('authenticated', 'public.feed_bear_tx(text,integer,text)', 'execute')
        and has_function_privilege('authenticated', 'public.get_my_profile_tx'::regproc, 'execute')
        and not has_function_privilege('anon', 'public._bear_need(int)', 'execute')
       then '✅ ④ 授權：餵食、會員資料照舊叫得動，_bear_need 前端叫不到' else '🔴 ④ 授權不對' end,
  (select case when count(*) = 0 then '✅ ⑤ 沒有人的成長值超過這一級的需求'
               else '🔴 ⑤ ' || count(*) || ' 位成長值超過需求' end
     from member_app_state
    where bear ? 'lv' and coalesce((bear ->> 'grow')::int, 0) >= public._bear_need(coalesce((bear ->> 'lv')::int, 1))),
  (select '📋 ⑥ 現在的分布：' || string_agg('Lv' || lv || ' ' || grow || '/' || public._bear_need(lv) || ' ×' || n, '　' order by lv, grow)
     from (select coalesce((bear ->> 'lv')::int, 1) lv, coalesce((bear ->> 'grow')::int, 0) grow, count(*) n
             from member_app_state where bear ? 'lv' group by 1, 2) d)
) as "驗證";
