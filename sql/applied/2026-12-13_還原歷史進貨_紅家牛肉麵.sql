/* ============================================================
   還原歷史進貨・第一批：紅家牛肉麵 59 次，2024/08/27～2026/12/04，共 100,800
   （2026-12-13 使用者給的實際進貨紀錄；來源：docs/07-營運商業/歷史進貨還原_已確認的答案.md）

   做三件事：
   ① 進貨單多一個記號 is_history（補登的歷史進貨）。有這個記號的單：
      · 🔴 不動庫存（兩年前的麵早就賣掉了；現在有多少以盤點為準），作廢時也不會扣庫存
      · 不算「開始用進貨單」的那一天（_fin_receipt_from），不然 2024 年以後的進貨費用會全部不能補登、不能改
      · 開進貨單帶出「上次買的」時，不帶歷史單裡的試吃與散裝（不然每次選紅家都跳出義大利麵）
   ② 開 59 張進貨單，日期＝實際進貨那天，每張照原本的做法記一筆每月費用「紅家牛肉麵：…」
   ③ 原本匯入的 46 筆「牛肉麵」「刀削麵」費用（90,170）標成刪除，換成新的這 59 筆
      （多 10,630 ＝ 漏記的 6 次 9,730 ＋ 2025/02/16 少記 900）

   🔴 舊費用數量或金額對不上 ⇒ 整份中止、什麼都不會改。重跑也一樣會中止。
   ============================================================ */
alter table public.inv_receipts add column if not exists is_history boolean not null default false;
comment on column public.inv_receipts.is_history is '補登的歷史進貨：記了每月費用與進價，但沒有動庫存（作廢也不扣），不算開始用進貨單的日期';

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
  -- 開始用進貨單的那一天：歷史單不算
  d := replace(pg_get_functiondef('public._fin_receipt_from(uuid)'::regprocedure), chr(13), '');
  execute pg_temp._rep(d, $q$status = 'posted'$q$, $q$status = 'posted' and not is_history$q$);
  -- 作廢：歷史單沒加過庫存，所以也不扣
  d := replace(pg_get_functiondef('public.admin_inv_receipt_void_tx(uuid,text)'::regprocedure), chr(13), '');
  execute pg_temp._rep(d, $q$where receipt_id = p_id and kind = 'item' order by line_no loop$q$, $q$where receipt_id = p_id and kind = 'item' and not r.is_history order by line_no loop$q$);
  -- 帶出上次買的：歷史單裡沒有對到品項的（試吃、散裝）不帶
  d := replace(pg_get_functiondef('public.admin_inv_recall_tx(uuid,uuid)'::regprocedure), chr(13), '');
  execute pg_temp._rep(d, $q$and (l.item_id is null or i.is_active)$q$, $q$and (l.item_id is null or i.is_active) and (l.item_id is not null or not r.is_history)$q$);
end $$;

create temp table _nd (d date, zha int, jiao int, beef int, pork int, p int, t int);
insert into _nd values
('2024-08-27', 2, 2, 2, 2, 80, 480),
  ('2024-09-07', 3, 3, 3, 2, 80, 640),
  ('2024-09-11', 10, 10, 5, 5, 80, 1600),
  ('2024-09-25', 10, 10, 10, 0, 80, 1600),
  ('2024-10-04', 10, 10, 5, 5, 80, 1600),
  ('2024-10-16', 0, 10, 5, 0, 80, 800),
  ('2024-10-30', 10, 10, 5, 5, 80, 1600),
  ('2024-11-06', 0, 0, 10, 10, 80, 1540),
  ('2024-11-20', 10, 10, 0, 0, 80, 800),
  ('2024-12-05', 10, 5, 10, 0, 80, 1400),
  ('2024-12-13', 10, 10, 0, 0, 80, 800),
  ('2024-12-29', 10, 5, 10, 0, 80, 1400),
  ('2025-01-15', 20, 20, 4, 0, 80, 1920),
  ('2025-01-31', 20, 20, 9, 0, 80, 2340),
  ('2025-02-04', 10, 10, 5, 0, 80, 1200),
  ('2025-02-16', 20, 20, 20, 0, 80, 3200),
  ('2025-03-09', 20, 20, 5, 0, 80, 2000),
  ('2025-03-27', 20, 0, 5, 0, 80, 1200),
  ('2025-04-10', 5, 10, 5, 0, 80, 1000),
  ('2025-04-30', 5, 10, 5, 0, 80, 1000),
  ('2025-05-14', 10, 10, 0, 0, 80, 800),
  ('2025-05-22', 10, 10, 5, 0, 80, 1200),
  ('2025-06-03', 10, 10, 5, 0, 80, 1200),
  ('2025-06-17', 10, 10, 5, 0, 80, 1200),
  ('2025-06-20', 10, 10, 0, 0, 80, 800),
  ('2025-06-30', 10, 10, 0, 0, 80, 800),
  ('2025-07-08', 25, 25, 0, 0, 80, 2000),
  ('2025-07-26', 10, 25, 5, 0, 80, 1800),
  ('2025-07-31', 5, 5, 5, 0, 80, 800),
  ('2025-08-11', 25, 25, 0, 0, 80, 2000),
  ('2025-08-20', 25, 25, 5, 0, 80, 2400),
  ('2025-09-11', 25, 25, 0, 0, 80, 2000),
  ('2025-09-18', 0, 0, 10, 0, 90, 900),
  ('2025-09-26', 20, 10, 0, 0, 90, 1200),
  ('2025-10-12', 25, 25, 0, 0, 90, 2000),
  ('2025-10-31', 25, 25, 0, 0, 90, 2000),
  ('2025-11-14', 25, 25, 5, 0, 90, 2450),
  ('2025-12-08', 25, 25, 0, 0, 90, 2000),
  ('2026-01-08', 25, 25, 0, 0, 90, 2000),
  ('2026-02-07', 25, 25, 5, 0, 90, 2450),
  ('2026-03-03', 25, 25, 5, 0, 90, 2450),
  ('2026-03-23', 25, 25, 5, 0, 90, 2450),
  ('2026-04-11', 25, 25, 5, 0, 90, 2450),
  ('2026-04-16', 25, 25, 5, 0, 90, 2450),
  ('2026-05-05', 25, 25, 5, 0, 90, 2450),
  ('2026-05-18', 25, 25, 0, 0, 90, 2000),
  ('2026-06-05', 25, 25, 0, 0, 90, 2000),
  ('2026-06-22', 25, 25, 5, 0, 90, 2450),
  ('2026-07-07', 25, 25, 0, 0, 90, 2000),
  ('2026-07-29', 25, 25, 0, 0, 90, 2000),
  ('2026-08-12', 25, 25, 0, 0, 90, 2000),
  ('2026-08-26', 25, 25, 0, 0, 90, 2000),
  ('2026-09-08', 25, 25, 0, 0, 90, 2000),
  ('2026-09-11', 15, 0, 0, 0, 90, 1080),
  ('2026-10-03', 25, 25, 5, 0, 90, 2450),
  ('2026-10-26', 25, 25, 0, 0, 90, 2000),
  ('2026-11-05', 25, 25, 0, 0, 90, 2000),
  ('2026-11-14', 25, 25, 5, 0, 90, 2450),
  ('2026-12-04', 25, 25, 0, 0, 90, 2000);

do $$
declare
  v_store uuid := '22222222-2222-2222-2222-222222222222';   -- MAYU 高雄自由店
  v_org   uuid := (select org_id from stores where id = v_store);
  v_code  text := (select code from stores where id = v_store);
  v_sup   uuid := (select id from inv_suppliers where name = '紅家牛肉麵');
  v_owner uuid := (select id from staff where role = 'owner' and auth_uid is not null and deleted_at is null limit 1);
  i_zha uuid := (select id from inv_items where name = '炸醬乾麵');  i_jiao uuid := (select id from inv_items where name = '椒麻乾麵');
  i_beef uuid := (select id from inv_items where name = '刀削牛肉麵'); i_pork uuid := (select id from inv_items where name = '刀削豬肉麵');
  v_n int; v_sum bigint; n record; x record;
  v_id uuid; v_no text; v_line int; v_goods bigint; v_cum bigint; v_share bigint; v_other bigint; v_entry uuid; v_free int;
begin
  if v_sup is null or i_zha is null or i_jiao is null or i_beef is null or i_pork is null then raise exception '找不到紅家或四種麵的品項'; end if;
  -- 舊的費用：要剛好 46 筆、90,170，才換掉
  update fin_entries set deleted_at = now(), updated_at = now(), updated_by_staff_id = v_owner
   where store_id = v_store and kind = 'expense' and source = 'import' and deleted_at is null and note in ('牛肉麵', '刀削麵');
  get diagnostics v_n = row_count;
  select coalesce(sum(amount), 0) into v_sum from fin_entries
   where store_id = v_store and source = 'import' and note in ('牛肉麵', '刀削麵') and deleted_at = now();
  if v_n <> 46 or v_sum <> 90170 then raise exception '舊的費用對不上：% 筆 %（應該是 46 筆 90170）', v_n, v_sum; end if;

  for n in select * from _nd order by d loop
    v_other := case n.d when date '2024-11-06' then -60 else 0 end;   -- 優惠 60
    select 'PR-' || v_code || '-' || to_char(n.d, 'YYMMDD') || '-' || lpad((count(*) + 1)::text, 4, '0') into v_no
      from inv_receipts where doc_no like 'PR-' || v_code || '-' || to_char(n.d, 'YYMMDD') || '-%';
    insert into inv_receipts (org_id, store_id, doc_no, supplier_id, received_on, total, other, tax_mode, tax, is_history, created_by_staff_id)
    values (v_org, v_store, v_no, v_sup, n.d, n.t, v_other, 'exempt', 0, true, v_owner) returning id into v_id;
    v_line := 0; v_cum := 0; v_goods := n.t - v_other;
    for x in
      select * from (values
        (1, i_zha, n.zha, 40, null::text), (2, i_jiao, n.jiao, 40, null), (3, i_beef, n.beef, n.p, null), (4, i_pork, n.pork, n.p, null)) v(o, item, q, price, note)
       where q > 0
      union all select 10, null, 1, 20, '散裝麵' where n.d = date '2025-01-31'
      union all select * from (values (11, null::uuid, 1, 200, '義大利麵 2 包（試吃）'), (12, null, 1, 100, '味噌拉麵 1 包（試吃）'), (13, null, 1, 100, '豚骨拉麵 1 包（試吃）'),
                                      (14, null, 1, 40, '香辣乾麵 1 包（試吃）'), (15, null, 1, 40, '肉燥乾麵 1 包（試吃）')) w where n.d = date '2026-09-11'
      order by 1
    loop
      v_line := v_line + 1;
      v_share := round(v_other * (v_cum + x.q * x.price)::numeric / v_goods) - round(v_other * v_cum::numeric / v_goods);
      v_cum := v_cum + x.q * x.price;
      v_free := case when x.o in (1, 2) then x.q / 25 else 0 end;   -- 乾麵滿 25 包送 1
      insert into inv_receipt_lines (org_id, receipt_id, line_no, kind, item_id, qty, amount, category_code, note, other, free_qty)
      values (v_org, v_id, v_line, case when x.item is null then 'expense' else 'item' end, x.item, case when x.item is not null then x.q + v_free end,
              x.q * x.price, 'cogs_food', x.note, v_share, v_free);
    end loop;
    if v_cum <> v_goods then raise exception '% 明細 % 跟合計 % 對不上', n.d, v_cum, v_goods; end if;
    insert into fin_entries (org_id, store_id, entry_date, kind, category_code, amount, note, source, receipt_id, voucher, created_by_staff_id, updated_by_staff_id)
    select v_org, v_store, n.d, 'expense', 'cogs_food', n.t,
           left('紅家牛肉麵：' || string_agg(coalesce(i.name, l.note), '、' order by l.line_no), 200), 'receipt', v_id, 'receipt', v_owner, v_owner
      from inv_receipt_lines l left join inv_items i on i.id = l.item_id where l.receipt_id = v_id
    returning id into v_entry;
    update inv_receipt_lines set fin_entry_id = v_entry where receipt_id = v_id;
  end loop;
end $$;

-- 作廢一張歷史單試試（子交易裡做、做完退回）：費用要不見、庫存不能動
do $$
declare
  v_owner uuid := (select auth_uid from staff where role = 'owner' and auth_uid is not null and deleted_at is null limit 1);
  v_id uuid := (select id from inv_receipts where is_history and received_on = '2026-10-03');
  j jsonb; m0 bigint := (select count(*) from inv_moves); a text := '⚪ 沒跑到';
begin
  begin
    perform set_config('request.jwt.claims', jsonb_build_object('sub', v_owner, 'role', 'authenticated')::text, true);
    j := public.admin_inv_receipt_void_tx(v_id, '測試');
    a := coalesce(j->>'message', 'ok') || '、庫存異動多 ' || ((select count(*) from inv_moves) - m0) || ' 筆、費用剩 ' || (select count(*) from fin_entries where receipt_id = v_id and deleted_at is null);
    j := public.admin_inv_recall_tx('22222222-2222-2222-2222-222222222222', (select id from inv_suppliers where name = '紅家牛肉麵'));
    a := a || '、帶出上次 ' || jsonb_array_length(j->'lines') || ' 樣';
    raise exception 'migi_rollback';
  exception when others then if sqlerrm <> 'migi_rollback' then a := '🔴 ' || sqlerrm; end if;
  end;
  perform set_config('request.jwt.claims', '', true);
  perform set_config('migi.a', a, true);
end $$;

with h as (select * from inv_receipts where is_history and supplier_id = (select id from inv_suppliers where name = '紅家牛肉麵')),
     l as (select l.*, i.name from inv_receipt_lines l left join inv_items i on i.id = l.item_id where receipt_id in (select id from h)),
     e as (select * from fin_entries where receipt_id in (select id from h) and deleted_at is null)
select * from (values
  (1, '進貨單張數與總金額', (select count(*) || ' 張 ' || sum(total) from h), (select count(*) = 59 and sum(total) = 100800 from h)),
  (2, '每張單＝明細＝每月費用', (select count(*) || ' 張不合' from h where total <> (select sum(amount + other) from l where receipt_id = h.id) or total is distinct from (select sum(amount) from e where receipt_id = h.id and entry_date = h.received_on)),
      not exists (select 1 from h where total <> (select sum(amount + other) from l where receipt_id = h.id) or total is distinct from (select sum(amount) from e where receipt_id = h.id and entry_date = h.received_on))),
  (3, '四種麵的包數（含送的）', (select string_agg(name || ' ' || q, '、' order by name) from (select name, trim_scale(sum(qty)) q from l where name is not null group by name) z),
      (select bool_and(case name when '炸醬乾麵' then b = 1015 when '椒麻乾麵' then b = 995 when '刀削牛肉麵' then b = 213 when '刀削豬肉麵' then b = 29 end) from (select name, sum(qty - free_qty) b from l where name is not null group by name) z)),
  (4, '舊費用換掉了', (select count(*) || ' 筆還在' from fin_entries where source = 'import' and note in ('牛肉麵', '刀削麵') and deleted_at is null),
      not exists (select 1 from fin_entries where source = 'import' and note in ('牛肉麵', '刀削麵') and deleted_at is null)),
  (5, '庫存沒被動到', (select count(*) || ' 筆異動' from inv_moves where ref_id in (select id from h)), not exists (select 1 from inv_moves where ref_id in (select id from h))),
  (6, '作廢不扣庫存、帶出上次只有品項', current_setting('migi.a', true), current_setting('migi.a', true) = 'ok、庫存異動多 0 筆、費用剩 0、帶出上次 3 樣'),
  (7, '開始用進貨單的日期沒變', public._fin_receipt_from('22222222-2222-2222-2222-222222222222')::text, public._fin_receipt_from('22222222-2222-2222-2222-222222222222') = '2026-12-11')
) v(序, 檢查, 實際, 通過);
