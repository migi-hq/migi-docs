-- ============================================================
-- 2026-12-11 店長進貨上限與超收核准（使用者：「多少費用以上才要用採購單」→「世界級企業會怎麼做」→「參考台灣物價水平，比照世界級大企業」→「做」）
--
-- 起因：店長可以不開採購單、直接開一張 2 萬元的進貨單入庫 —— 5,000 的核准門檻只擋得到「有開採購單的人」。
-- 照「採購到付款」的做法補三件事（只管店長；老闆、總部不受限）：
--   ① 沒掛採購單的進貨單，單筆上限 orgs.inv_direct_limit（預設 1,500）
--      ＝ 國外零用金單筆 50～100 美元，照台灣物價（購買力平價約 13.5）換算約 1,350，取整數；
--        自由店兩年半自己去買的 264 筆裡 255 筆（97%）在 1,500 以下
--   ② 採購單核准門檻 5,000 → 8,000（orgs.inv_po_approval_limit）
--      ＝ 例行補貨不該每次都要老闆簽：5,000 兩年半要核准 46 次（44 次是可樂機原料例行叫貨），8,000 只有 4 次
--   ③ 從採購單收貨：累計收貨金額比預估多 orgs.inv_po_tolerance_pct（預設 10）% 以上、而且超過核准門檻 ⇒ 擋下，
--      店長按「送老闆核准」（admin_inv_po_raise_tx：預估改成實際金額、採購單回到「等老闆核准」），核准後再入庫
--
-- 資料：inv_pos 多 est_total（開單時拿去比門檻的預估：沒填金額的品項用平均成本估）、raise_note、raised_by_staff_id、raised_at
-- 函式：
--   admin_inv_receipt_post_tx   插兩道擋牆（簽名不變）
--   admin_inv_po_save_tx        存 est_total（簽名不變）
--   admin_inv_po_approve_tx     核准後重算狀態（收過一部分的回到「部分到貨」）
--   admin_inv_po_tx             多回 est_total、raise_note、raised_by
--   admin_inv_overview_tx       多回 direct_limit、po_tolerance
--   admin_inv_set_po_limit_tx   改簽名：(p_amount, p_direct default null, p_tolerance default null) —— 舊前端只送 p_amount 照樣叫得動
--   admin_inv_po_raise_tx       🆕
-- 大的函式（入庫、開採購單、總覽、採購單明細）用「撈線上版、換一行」的方式改：
--   12-11 比對過這幾支線上版與 sql/applied/2026-12-09_進銷存_品項供應商進貨單採購單.sql 逐字相同（md5）；
--   找不到要換的那一行（或找到不只一處）就整份失敗、什麼都不留。可以重跑（已經改過的會跳過）。
-- 線上 12-11 查過：採購單 0 張、進貨單 0 張 ⇒ 沒有舊資料要補。
-- ============================================================

-- ── 欄位 ─────────────────────────────────────────────────────
alter table public.orgs add column if not exists inv_direct_limit bigint not null default 1500 check (inv_direct_limit >= 0);
alter table public.orgs add column if not exists inv_po_tolerance_pct integer not null default 10 check (inv_po_tolerance_pct between 0 and 100);
alter table public.orgs alter column inv_po_approval_limit set default 8000;
update public.orgs set inv_po_approval_limit = 8000 where inv_po_approval_limit = 5000;
comment on column public.orgs.inv_po_approval_limit is '店長開的採購單，預估超過這個金額要老闆核准（2026-12-11 從 5,000 改 8,000）';
comment on column public.orgs.inv_direct_limit      is '店長沒掛採購單的進貨單，單筆上限（超過要先開採購單）';
comment on column public.orgs.inv_po_tolerance_pct  is '店長從採購單收貨，累計金額可以比預估多幾 %；超過而且過了核准門檻要老闆核准';

alter table public.inv_pos add column if not exists est_total bigint not null default 0 check (est_total >= 0);
alter table public.inv_pos add column if not exists raise_note text check (char_length(raise_note) <= 200);
alter table public.inv_pos add column if not exists raised_by_staff_id uuid references public.staff(id);
alter table public.inv_pos add column if not exists raised_at timestamptz;
comment on column public.inv_pos.est_total  is '拿去比核准門檻的預估金額：開單時算（沒填金額的品項用平均成本估），店長申請調高時改成實際金額';
comment on column public.inv_pos.raise_note is '店長申請調高預估的原因（收貨金額超過預估太多時）';
update public.inv_pos set est_total = total where est_total = 0 and total > 0;

-- ── 換一行的小工具（只活在這一次執行裡）────────────────────────
create or replace function pg_temp.migi_patch(p_fn text, p_marker text, p_old text, p_new text)
returns void language plpgsql as $f$
declare
  v_def text := pg_get_functiondef(p_fn::regproc);
  v_n   int;
begin
  if position(p_marker in v_def) > 0 then
    return;   -- 已經改過了
  end if;
  v_n := (length(v_def) - length(replace(v_def, p_old, ''))) / length(p_old);
  if v_n <> 1 then
    raise exception '改不了 %：要換的那一行找到 % 處（應該剛好 1 處）：%', p_fn, v_n, left(p_old, 60);
  end if;
  execute replace(v_def, p_old, p_new);
end $f$;

do $do$
begin
  -- 入庫 ①：多四個變數
  perform pg_temp.migi_patch('public.admin_inv_receipt_post_tx', 'v_direct  bigint;',
    $t$  v_entries int := 0;$t$,
    $t$  v_entries int := 0;
  v_limit   bigint;
  v_direct  bigint;
  v_tol     int;
  v_got     bigint;$t$);

  -- 入庫 ②：兩道擋牆，放在全部檢查完、還沒寫任何東西之前
  perform pg_temp.migi_patch('public.admin_inv_receipt_post_tx', '''need_po''',
    $t$  v_no := public.next_doc_no(v_org, p_store, 'receipt');$t$,
    $t$  -- 🆕 2026-12-11 店長的兩道擋牆（老闆、總部不受限）
  if not public.can('finance.write') then
    select inv_po_approval_limit, inv_direct_limit, inv_po_tolerance_pct into v_limit, v_direct, v_tol from orgs where id = v_org;
    if p_po is null then
      -- 自己去買的小東西可以直接開進貨單；超過上限就是「跟廠商叫貨」的規模，要先有採購單
      if v_total > v_direct then
        return jsonb_build_object('ok', false, 'reason', 'need_po', 'limit', v_direct, 'total', v_total,
          'message', '沒有採購單的進貨，單筆上限 ' || to_char(v_direct, 'FM999,999,999') || ' 元（這張 ' || to_char(v_total, 'FM999,999,999')
                     || ' 元）。請先開採購單，再從採購單收貨');
      end if;
    else
      -- 這張採購單累計收了多少（含這一張）：比預估多太多、而且過了核准門檻 ⇒ 要老闆再核准一次
      v_got := v_total + coalesce((select sum(total) from inv_receipts where po_id = p_po and status = 'posted'), 0);
      if v_got > v_limit and v_got > v_po.est_total * (1 + v_tol / 100.0) then
        return jsonb_build_object('ok', false, 'reason', 'over_po', 'got', v_got, 'est', v_po.est_total, 'limit', v_limit,
          'message', '採購單 ' || v_po.doc_no || ' 預估 ' || to_char(v_po.est_total, 'FM999,999,990') || ' 元，這次收完累計 '
                     || to_char(v_got, 'FM999,999,999') || ' 元，要老闆核准。請按「送老闆核准」，核准後再入庫');
      end if;
    end if;
  end if;

  v_no := public.next_doc_no(v_org, p_store, 'receipt');$t$);

  -- 開採購單：把比門檻用的預估存下來
  perform pg_temp.migi_patch('public.admin_inv_po_save_tx', 'note, total, est_total, status',
    $t$note, total, status, created_by_staff_id,$t$,
    $t$note, total, est_total, status, created_by_staff_id,$t$);
  perform pg_temp.migi_patch('public.admin_inv_po_save_tx', 'v_total, round(v_est), v_status',
    $t$v_total, v_status, v_staff,$t$,
    $t$v_total, round(v_est), v_status, v_staff,$t$);

  -- 總覽：多回兩個門檻
  perform pg_temp.migi_patch('public.admin_inv_overview_tx', '''direct_limit''',
    $t$    'po_limit', (select inv_po_approval_limit from orgs where id = v_org),$t$,
    $t$    'po_limit', (select inv_po_approval_limit from orgs where id = v_org),
    'direct_limit', (select inv_direct_limit from orgs where id = v_org),
    'po_tolerance', (select inv_po_tolerance_pct from orgs where id = v_org),$t$);

  -- 採購單明細：多回預估與申請調高的原因
  perform pg_temp.migi_patch('public.admin_inv_po_tx', '''est_total''',
    $t$'end_reason', o.end_reason, 'created_at', o.created_at),$t$,
    $t$'end_reason', o.end_reason, 'created_at', o.created_at,
                             'est_total', o.est_total, 'raise_note', o.raise_note,
                             'raised_by', (select name from staff where id = o.raised_by_staff_id), 'raised_at', o.raised_at),$t$);
end $do$;

-- ── 核准：核准後重算狀態 ─────────────────────────────────────
--   店長申請調高預估的採購單可能已經收過一部分 ⇒ 核准後要回到「部分到貨」，不是「已叫貨」
create or replace function public.admin_inv_po_approve_tx(p_id uuid)
returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare
  v_org   uuid := public.current_org_id();
  v_staff uuid := (select staff_id from public.current_staff());
  v_no    text;
begin
  if not public.can('finance.write') then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有老闆與總部可以核准採購單');
  end if;
  update inv_pos set status = 'sent', approved_by_staff_id = v_staff, approved_at = now()
   where id = p_id and org_id = v_org and status = 'pending'
  returning doc_no into v_no;
  if v_no is null then
    return jsonb_build_object('ok', false, 'reason', 'not_pending', 'message', '這張採購單不是等核准的狀態，請重新整理');
  end if;
  perform public._inv_po_refresh(p_id);
  return jsonb_build_object('ok', true, 'doc_no', v_no, 'status', (select status from inv_pos where id = p_id));
end $$;

-- ── 🆕 送老闆核准：收貨金額超過預估太多時，店長把預估調高到實際金額 ──────────
--   調高後超過核准門檻 ⇒ 採購單回到「等老闆核准」（這段時間不能收貨）；沒超過門檻 ⇒ 直接改、狀態不變
--   老闆、總部自己調 ⇒ 直接改（他們收貨本來就不受限，這支只是讓預估跟實際一致）
create or replace function public.admin_inv_po_raise_tx(p_id uuid, p_amount bigint, p_reason text)
returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare
  v_org    uuid := public.current_org_id();
  v_staff  uuid := (select staff_id from public.current_staff());
  v_limit  bigint := (select inv_po_approval_limit from orgs where id = public.current_org_id());
  o        inv_pos%rowtype;
  v_status text;
begin
  if char_length(btrim(coalesce(p_reason, ''))) = 0 then
    return jsonb_build_object('ok', false, 'reason', 'need_reason', 'message', '請寫原因（例：廠商漲價、多送一箱）');
  end if;
  select * into o from inv_pos where id = p_id and org_id = v_org for update;
  if not found then
    return jsonb_build_object('ok', false, 'reason', 'not_found', 'message', '找不到這張採購單');
  end if;
  if not public._inv_can(o.store_id) then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部與這間店的店長可以改採購單');
  end if;
  if o.status not in ('sent', 'partial') then
    return jsonb_build_object('ok', false, 'reason', 'bad_status', 'message', '只有已叫貨、部分到貨的採購單可以送核准');
  end if;
  if p_amount is null or p_amount <= o.est_total then
    return jsonb_build_object('ok', false, 'reason', 'no_need', 'message', '新的金額要比原本的預估（' || to_char(o.est_total, 'FM999,999,990') || ' 元）高');
  end if;
  v_status := case when not public.can('finance.write') and p_amount > v_limit then 'pending' else o.status end;
  update inv_pos
     set est_total = p_amount, raise_note = left(btrim(p_reason), 200), raised_by_staff_id = v_staff, raised_at = now(),
         status = v_status,
         approved_by_staff_id = case when v_status = 'pending' then null else approved_by_staff_id end,
         approved_at = case when v_status = 'pending' then null else approved_at end
   where id = p_id;
  return jsonb_build_object('ok', true, 'doc_no', o.doc_no, 'status', v_status, 'est_total', p_amount, 'limit', v_limit);
end $$;
revoke execute on function public.admin_inv_po_raise_tx(uuid, bigint, text) from public, anon;
grant  execute on function public.admin_inv_po_raise_tx(uuid, bigint, text) to authenticated;

-- ── 門檻設定：三個數字（改簽名 ⇒ 先 DROP，結尾補 GRANT）─────────────────
--   沒給的（null）不改。舊前端只送 p_amount 照樣叫得動
drop function if exists public.admin_inv_set_po_limit_tx(bigint);
create or replace function public.admin_inv_set_po_limit_tx(p_amount bigint, p_direct bigint default null, p_tolerance integer default null)
returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare
  v_org uuid := public.current_org_id();
begin
  if not public.can('finance.write') then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有老闆與總部可以改門檻');
  end if;
  if p_amount is not null and p_amount < 0 then
    return jsonb_build_object('ok', false, 'reason', 'bad_amount', 'message', '核准門檻要是 0 以上的整數（0 ＝ 店長開的每一張都要核准）');
  end if;
  if p_direct is not null and p_direct < 0 then
    return jsonb_build_object('ok', false, 'reason', 'bad_direct', 'message', '進貨上限要是 0 以上的整數（0 ＝ 店長每一張進貨單都要有採購單）');
  end if;
  if p_tolerance is not null and p_tolerance not between 0 and 100 then
    return jsonb_build_object('ok', false, 'reason', 'bad_tolerance', 'message', '可以多收的比例要在 0 到 100 之間');
  end if;
  update orgs set inv_po_approval_limit = coalesce(p_amount, inv_po_approval_limit),
                  inv_direct_limit      = coalesce(p_direct, inv_direct_limit),
                  inv_po_tolerance_pct  = coalesce(p_tolerance, inv_po_tolerance_pct)
   where id = v_org;
  return (select jsonb_build_object('ok', true, 'limit', inv_po_approval_limit, 'direct_limit', inv_direct_limit, 'po_tolerance', inv_po_tolerance_pct)
            from orgs where id = v_org);
end $$;
revoke execute on function public.admin_inv_set_po_limit_tx(bigint, bigint, integer) from public, anon;
grant  execute on function public.admin_inv_set_po_limit_tx(bigint, bigint, integer) to authenticated;

-- ============================================================
-- 驗證（單一 SELECT；行為另外跑 sql/checks/2026-12-11_驗店長進貨上限與超收核准.sql）
-- ============================================================
select
  (select case when inv_po_approval_limit = 8000 and inv_direct_limit = 1500 and inv_po_tolerance_pct = 10 then '✅'
               else '⚪ ' || inv_po_approval_limit || ' / ' || inv_direct_limit || ' / ' || inv_po_tolerance_pct end
     from orgs order by created_at limit 1) as "① 三個門檻 8,000／1,500／10%",
  (select case when count(*) = 4 then '✅' else '🔴 ' || count(*) end from information_schema.columns
    where table_schema = 'public' and table_name = 'inv_pos'
      and column_name in ('est_total', 'raise_note', 'raised_by_staff_id', 'raised_at')) as "② 採購單四個新欄位",
  (select case when d ~ '''need_po''' and d ~ '''over_po''' and d ~ 'v_direct  bigint' then '✅' else '🔴' end
     from (select pg_get_functiondef('public.admin_inv_receipt_post_tx'::regproc) d) x) as "③ 入庫有兩道擋牆",
  (select case when d ~ 'note, total, est_total, status' and d ~ 'v_total, round\(v_est\), v_status' then '✅' else '🔴' end
     from (select pg_get_functiondef('public.admin_inv_po_save_tx'::regproc) d) x) as "④ 開採購單存預估",
  (select case when d ~ 'perform public\._inv_po_refresh\(p_id\)' then '✅' else '🔴' end
     from (select pg_get_functiondef('public.admin_inv_po_approve_tx'::regproc) d) x) as "⑤ 核准後重算狀態",
  (select case when pg_get_functiondef('public.admin_inv_overview_tx'::regproc) ~ '''po_tolerance'''
                and pg_get_functiondef('public.admin_inv_po_tx'::regproc) ~ '''raise_note''' then '✅' else '🔴' end) as "⑥ 總覽與明細多回新欄位",
  (select case when count(*) = 7 and count(*) filter (where n = 1) = 7 then '✅' else '🔴 ' || coalesce(string_agg(proname || '×' || n, '、'), '一支都沒有') end
     from (select proname, count(*) n from pg_proc where pronamespace = 'public'::regnamespace
            and proname in ('admin_inv_receipt_post_tx', 'admin_inv_po_save_tx', 'admin_inv_po_approve_tx', 'admin_inv_po_tx',
                            'admin_inv_overview_tx', 'admin_inv_set_po_limit_tx', 'admin_inv_po_raise_tx') group by proname) x) as "⑦ 七支各一個版本",
  (select case when bool_and(has_function_privilege('authenticated', p.oid, 'execute'))
                and not bool_or(has_function_privilege('anon', p.oid, 'execute')) then '✅' else '🔴' end
     from pg_proc p where p.pronamespace = 'public'::regnamespace
      and p.proname in ('admin_inv_receipt_post_tx', 'admin_inv_po_save_tx', 'admin_inv_po_approve_tx', 'admin_inv_po_tx',
                        'admin_inv_overview_tx', 'admin_inv_set_po_limit_tx', 'admin_inv_po_raise_tx')) as "⑧ 登入的人叫得動、沒登入的叫不動",
  (select case when pg_get_function_identity_arguments('public.admin_inv_set_po_limit_tx'::regproc) = 'p_amount bigint, p_direct bigint, p_tolerance integer'
               then '✅' else '🔴 ' || pg_get_function_identity_arguments('public.admin_inv_set_po_limit_tx'::regproc) end) as "⑨ 門檻設定收三個數字";
