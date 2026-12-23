-- 財產卡整理（2026-12-23 使用者：「整理一下備註與說明，白話一點」「品牌、供應商、型號沒補上的」）
--   ① 財產卡的說明、備註、處分原因，還有開店投資付款的備註，改成一般人會講的話；「哪一台換哪一台」這種經過放備註，不放規格
--   ② 「智慧型手機（公務機）」改名「公務手機」（跟付款那一筆同名）
--   ③ 開店投資的每一筆付款回傳付款對象；財產卡的供應商改成從它底下的付款帶出來，不再另外手打
--      新函式 _fin_asset_supplier(財產)：底下付款的付款對象，金額大的排前面，好幾家用「、」接；前端叫不到
-- 金額、日期、折舊都不動。每一筆都對「改之前的內容」，對不上就整份中止；重跑也會中止。

create or replace function public._fin_asset_supplier(p_asset uuid)
returns text language sql stable security definer set search_path to 'public' as $function$
  select string_agg(x.name, '、' order by x.amt desc, x.name)
    from (select s.name, sum(e.amount) as amt
            from fin_entries e join inv_suppliers s on s.id = e.supplier_id
           where e.asset_id = p_asset and e.deleted_at is null
           group by s.name) x;
$function$;
revoke execute on function public._fin_asset_supplier(uuid) from public, anon, authenticated;

do $$
declare
  v_org uuid := (select org_id from fin_assets where code = 'S01-EQ-001' and deleted_at is null);
  v text; a text; v_n int; v_s0 bigint; v_s1 bigint;
begin
  select sum(amount) into v_s0 from fin_entries where deleted_at is null and kind = 'capex';
  if exists (select 1 from fin_assets where supplier is not null and deleted_at is null) then
    raise exception '有財產卡手打過供應商，先不要改成自動帶，整份不做';
  end if;

  -- ③ 三支函式
  v := replace(pg_get_functiondef('public.admin_fin_month_tx(uuid,date)'::regprocedure), E'\r', '');
  a := $x$'amount', e.amount, 'note', e.note, 'memo', e.memo)$x$;
  if (length(v) - length(replace(v, a, ''))) <> length(a) then raise exception '開店投資清單那支對不上，整份不做'; end if;
  execute replace(v, a, $x$'amount', e.amount, 'note', e.note, 'memo', e.memo,
                                                   'supplier', (select s.name from inv_suppliers s where s.id = e.supplier_id))$x$);

  v := replace(pg_get_functiondef('public.admin_fin_assets_tx(uuid)'::regprocedure), E'\r', '');
  a := $x$'supplier', a.supplier,$x$;
  if (length(v) - length(replace(v, a, ''))) <> length(a) then raise exception '財產清冊那支對不上（供應商），整份不做'; end if;
  v := replace(v, a, $x$'supplier', public._fin_asset_supplier(a.id),$x$);
  a := $x$'amount', e.amount, 'code', e.category_code)$x$;
  if (length(v) - length(replace(v, a, ''))) <> length(a) then raise exception '財產清冊那支對不上（付款），整份不做'; end if;
  execute replace(v, a, $x$'amount', e.amount, 'code', e.category_code,
                                                                     'supplier', (select s.name from inv_suppliers s where s.id = e.supplier_id))$x$);

  v := replace(pg_get_functiondef('public.staff_scan_asset_tx(text)'::regprocedure), E'\r', '');
  a := $x$'supplier', a.supplier,$x$;
  if (length(v) - length(replace(v, a, ''))) <> length(a) then raise exception '掃標籤那支對不上，整份不做'; end if;
  execute replace(v, a, $x$'supplier', public._fin_asset_supplier(a.id),$x$);

  -- ①② 財產卡
  with x(code, o_name, o_spec, o_note, o_disp, n_name, n_spec, n_note, n_disp) as (values
    ('S01-LV-014', '智慧型手機（公務機）', null, null, null,
                   '公務手機', null, null, null),
    ('S01-FF-001', '麻將椅', null, '原本 60 張，2025/08/11 報廢 3 張（S01-FF-002），補購 3 張（S01-LV-035）', null,
                   '麻將椅', null, '一開始買 60 張，壞掉 3 張後剩 57 張；另外補買了 3 張', null),
    ('S01-FF-002', '麻將椅', null, '從 S01-FF-001 的 60 張拆出來', '損壞報廢，由 S01-LV-035 汰換',
                   '麻將椅', null, '一開始買的 60 張裡，壞掉的 3 張', '壞掉，已經補買 3 張'),
    ('S01-LV-035', '麻將椅', null, '補購，汰換報廢的 3 張（S01-FF-002）', null,
                   '麻將椅', null, '補買的 3 張，用來換掉壞掉的', null),
    ('S01-LV-022', '大型垃圾桶', '分 3 張單據購入', null, null,
                   '大型垃圾桶', null, '3 個，分 3 張單買的', null),
    ('S01-LV-027', '會員卡讀卡機', '汰換故障的原讀卡機（S01-LV-030）', null, null,
                   '會員卡讀卡機', null, '第一台壞了，買這台換掉', null),
    ('S01-LV-030', '會員卡讀卡機', null, null, '故障，2024/08/12 由 S01-LV-027 汰換（實際故障日不確定，以換新那台的購買日記）',
                   '會員卡讀卡機', null, '第一台，已經壞掉換新', '壞掉換新；不確定哪一天壞的，先記買新那台的日期'),
    ('S01-LV-028', '氣炸鍋', '與 S01-LV-018 同款；故障報廢（時間不確定），由 S01-LV-029 汰換', null, '故障報廢，時間不確定',
                   '氣炸鍋', null, '同時買了兩台一樣的，這台壞了，已經換新', '壞掉，不確定哪一天壞的'),
    ('S01-LV-029', '氣炸鍋', '汰換故障的 S01-LV-028', null, null,
                   '氣炸鍋', null, '前一台壞了，買這台換掉', null),
    ('S01-TI-001', '室內裝修工程', '商業空間設計（分 5 期付款），設計公司整體規劃施工', null, null,
                   '室內裝修工程', '整間店的裝潢，設計公司規劃和施工', '分 5 次付款', null),
    ('S01-TI-002', '網路光纖佈線', '3 樓至 9 樓；弱電公司施工', null, null,
                   '網路光纖佈線', '從 3 樓拉到 9 樓，弱電公司施工', null, null))
  update fin_assets f
     set name = x.n_name, spec = x.n_spec, note = x.n_note, disposal_note = x.n_disp, updated_at = now()
    from x
   where f.org_id = v_org and f.code = x.code and f.deleted_at is null and f.name = x.o_name
     and f.spec is not distinct from x.o_spec and f.note is not distinct from x.o_note and f.disposal_note is not distinct from x.o_disp;
  get diagnostics v_n = row_count;
  if v_n <> 11 then raise exception '財產卡對到 % 張（應該是 11），整份不做', v_n; end if;

  -- ① 付款備註
  with x(code, amount, o_memo, n_memo) as (values
    ('S01-FF-001', 148200, '原單 60 張 156,000，拆出報廢的 3 張', '一開始買 60 張共 156,000，這是還在用的 57 張'),
    ('S01-FF-001', 774,    '原單 815，照張數拆', '60 張的運費共 815，這是 57 張的份'),
    ('S01-FF-002', 7800,   '原單 60 張 156,000，照張數拆', '一開始買 60 張共 156,000，這是壞掉的 3 張'),
    ('S01-FF-002', 41,     '原單 815，照張數拆', '60 張的運費共 815，這是 3 張的份'),
    ('S01-LV-011', 6574,   '與讀卡機同一張單據 8,835，讀卡機以汰換價 2,261 推估拆出', '跟讀卡機一起買，共 8,835；這是扣掉讀卡機 2,261 之後的錢'),
    ('S01-LV-030', 2261,   '與消費機同一張單據 8,835，以汰換價 2,261 推估拆出', '跟消費機一起買，共 8,835；單價不確定，先用後來換新的價錢 2,261 估'),
    ('S01-LV-006', 1172,   '監視器、坐墊樣品、會員卡、刷卡機同一張運費單', '監視器、坐墊樣品、會員卡、刷卡機一起寄的運費'),
    ('S01-LV-003', 3511,   '與坐墊同一張運費單', '跟坐墊一起寄的運費'),
    ('S01-LV-019', 6031,   '含運費 2,137，與香氛精油同一張運費單', '含運費 2,137，跟香氛精油一起寄'),
    ('S01-EQ-001', 220750, '總價 342,000，扣除政府補助 121,250', '總價 342,000，政府補助了 121,250，這是自己付的錢'),
    ('S01-TI-003', 25000,  '含台電申請規費', '含跟台電申請的費用'))
  update fin_entries e
     set memo = x.n_memo, updated_at = now()
    from x join fin_assets f on f.org_id = v_org and f.code = x.code and f.deleted_at is null
   where e.asset_id = f.id and e.deleted_at is null and e.kind = 'capex' and e.amount = x.amount and e.memo = x.o_memo;
  get diagnostics v_n = row_count;
  if v_n <> 11 then raise exception '付款備註對到 % 筆（應該是 11），整份不做', v_n; end if;

  select sum(amount) into v_s1 from fin_entries where deleted_at is null and kind = 'capex';
  if v_s0 <> v_s1 then raise exception '開店投資金額變了，整份不做'; end if;
end $$;

-- 驗證（單一 SELECT）
select '① 說明、備註、處分原因沒有編號，也沒有「汰換、購入、拆出、單據」' as 檢查,
       case when (select count(*) from fin_assets where deleted_at is null and concat_ws(' ', spec, note, disposal_note) ~ 'S01-|汰換|購入|補購|拆出|單據|至 9 樓')
               + (select count(*) from fin_entries where deleted_at is null and kind = 'capex' and memo ~ '汰換|推估|拆出|單據|原單|規費') = 0 then '✅' else '🔴' end as 結果
union all
select '② 公務手機改名好了', case when count(*) = 1 then '✅' else '🔴' end from fin_assets where deleted_at is null and name = '公務手機' and brand_model = 'iPhone'
union all
select '③ 三支函式都改成帶出付款對象，登入的人叫得動', case when count(*) = 3 and bool_and(has_function_privilege('authenticated', p.oid, 'execute')
         and (pg_get_functiondef(p.oid) like '%_fin_asset_supplier%' or pg_get_functiondef(p.oid) like '%s.id = e.supplier_id)%')) then '✅' else '🔴 ' || count(*) end
  from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('admin_fin_month_tx', 'admin_fin_assets_tx', 'staff_scan_asset_tx')
union all
select '④ 新函式前端叫不到', case when count(*) = 1 and bool_and(not has_function_privilege('authenticated', p.oid, 'execute') and not has_function_privilege('anon', p.oid, 'execute')) then '✅' else '🔴' end
  from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = '_fin_asset_supplier'
union all
select '⑤ 開店投資金額沒變', case when sum(amount) = 3637744 then '✅ $3,637,744' else '🔴 ' || sum(amount) end from fin_entries where deleted_at is null and kind = 'capex';
