-- 費用多一格「備註」，名稱後面的括號搬過去（2026-12-23 使用者：「後面括弧可以新增一個備註地方嗎？不然很長」）
--   ① fin_entries 多一欄 memo（最多 200 字；note 照舊是名稱）
--   ② 登記與修改（admin_fin_save_entry_tx）多收 p_memo：沒送 ⇒ 不動，空白 ⇒ 清掉。簽名變了 ⇒ 重建並補授權；舊版畫面照樣叫得動
--   ③ 清單（admin_fin_range_tx）、匯出給會計師（_fin_export_core）多回 memo；每月固定帶到下個月時備註一起帶
--   ④ 財產登記維修順便記的費用：找誰修有在付款對象名單上 ⇒ 填付款對象；沒有 ⇒ 寫進備註。名稱不再接「（廠商）」
--   ⑤ 搬舊資料：名稱最後面、而且整個名稱只有這一組括號的（例「MAYU 紙杯 1,000 個（含運費 210）」）⇒ 括號裡的字搬到備註。
--      品項名稱本身有括號的（櫻花、公務機、紫南宮）不動；開店投資不動
-- 任何一處對不上就整份中止，什麼都不改；重跑也會中止。金額、日期、筆數都不變。
alter table public.fin_entries add column memo text check (char_length(memo) <= 200);
comment on column public.fin_entries.memo is '備註（2026-12-23）：補充說明，例「含運費 210」「實發 19,020＋預支 3,000」。名稱在 note';

do $$
declare
  v text; r record; v_n int; v_c0 int; v_s0 bigint; v_c1 int; v_s1 bigint; v_want int;
begin
  -- 每一列：哪一支、原文、改成；原文一定要剛好出現一次
  create temp table _e (fn text, o int, a text, b text) on commit drop;
  insert into _e values
    ('public.admin_fin_save_entry_tx(uuid,uuid,date,text,bigint,text,boolean,uuid,text)', 1, 'p_supplier text DEFAULT NULL::text)', 'p_supplier text DEFAULT NULL::text, p_memo text DEFAULT NULL::text)'),
    ('public.admin_fin_save_entry_tx(uuid,uuid,date,text,bigint,text,boolean,uuid,text)', 2, '  v_fixed boolean;', E'  v_memo  text := nullif(left(btrim(coalesce(p_memo, '''')), 200), '''');\n  v_fixed boolean;'),
    ('public.admin_fin_save_entry_tx(uuid,uuid,date,text,bigint,text,boolean,uuid,text)', 3, 'updated_by_staff_id, supplier_id)', 'updated_by_staff_id, supplier_id, memo)'),
    ('public.admin_fin_save_entry_tx(uuid,uuid,date,text,bigint,text,boolean,uuid,text)', 4, 'v_staff, v_staff, public._fin_supplier_id(v_org, p_supplier))', 'v_staff, v_staff, public._fin_supplier_id(v_org, p_supplier), v_memo)'),
    ('public.admin_fin_save_entry_tx(uuid,uuid,date,text,bigint,text,boolean,uuid,text)', 5, 'amount = p_amount, note = v_note,', 'amount = p_amount, note = v_note, memo = case when p_memo is null then memo else v_memo end,'),
    ('public.admin_fin_range_tx(uuid,date,date)', 1, '''note'', e.note, ''fixed''', '''note'', e.note, ''memo'', e.memo, ''fixed'''),
    ('public._fin_export_core(uuid,uuid,date,date)', 1, '''note'', e.note, ''voucher''', '''note'', e.note, ''memo'', e.memo, ''voucher'''),
    ('public._fin_carry(uuid,date)', 1, 'is_fixed, from_entry_id, source, supplier_id)', 'is_fixed, from_entry_id, source, supplier_id, memo)'),
    ('public._fin_carry(uuid,date)', 2, '''carried'', r.supplier_id)', '''carried'', r.supplier_id, r.memo)'),
    ('public.admin_fin_asset_repair_tx(uuid,date,text,text,bigint,boolean,uuid)', 1, 'amount, note, source, created_by_staff_id, updated_by_staff_id)', 'amount, note, source, created_by_staff_id, updated_by_staff_id, supplier_id, memo)'),
    ('public.admin_fin_asset_repair_tx(uuid,date,text,text,bigint,boolean,uuid)', 2, ' || coalesce(''（'' || v_ven || ''）'', ''''), 200), ''manual'', v_staff, v_staff)',
     E', 200), ''manual'', v_staff, v_staff,\n            public._fin_supplier_id(v_org, v_ven), case when public._fin_supplier_id(v_org, v_ven) is null then v_ven end)'),
    ('public.admin_fin_asset_repair_tx(uuid,date,text,text,bigint,boolean,uuid)', 3, '名稱寫「財產名稱維修：內容（廠商）」', '名稱寫「財產名稱維修：內容」，廠商在付款對象名單上就填付款對象、不在就寫備註');

  for r in select distinct fn from _e loop
    v := replace(pg_get_functiondef(r.fn::regprocedure), E'\r', '');
    for v_n in select o from _e where fn = r.fn order by o loop
      select (length(v) - length(replace(v, e.a, ''))) / length(e.a), replace(v, e.a, e.b) into v_c0, v from _e e where e.fn = r.fn and e.o = v_n;
      if v_c0 <> 1 then raise exception '% 第 % 處對到 % 次，整份不做', r.fn, v_n, v_c0; end if;
    end loop;
    if r.fn like '%save_entry_tx%' then execute 'drop function ' || r.fn; end if;   -- 多一個參數 ⇒ 要先拿掉舊的，不然會變成兩個版本
    execute v;
  end loop;
  revoke execute on function public.admin_fin_save_entry_tx(uuid,uuid,date,text,bigint,text,boolean,uuid,text,text) from public, anon;
  grant  execute on function public.admin_fin_save_entry_tx(uuid,uuid,date,text,bigint,text,boolean,uuid,text,text) to authenticated;

  -- 搬舊資料
  select count(*), sum(amount) into v_c0, v_s0 from fin_entries where deleted_at is null and kind = 'expense';
  select count(*) into v_want from fin_entries where deleted_at is null and kind = 'expense' and note ~ '^[^（）]+（[^（）]+）$';
  update fin_entries
     set memo = substring(note from '（([^（）]+)）$'), note = btrim(substring(note from '^([^（）]+)（'))
   where deleted_at is null and kind = 'expense' and note ~ '^[^（）]+（[^（）]+）$';
  get diagnostics v_n = row_count;
  if v_n <> v_want or v_n < 300 then raise exception '搬到 % 筆（應該是 %），整份不做', v_n, v_want; end if;
  select count(*), sum(amount) into v_c1, v_s1 from fin_entries where deleted_at is null and kind = 'expense';
  if v_c0 <> v_c1 or v_s0 <> v_s1 then raise exception '筆數或金額變了，整份不做'; end if;
end $$;

-- 驗證（單一 SELECT）
with e as (select * from fin_entries where deleted_at is null and kind = 'expense')
select '① 有備註的費用（預期 317 上下）' as 檢查, count(*) || ' 筆' as 結果 from e where memo is not null
union all
select '② 名稱最後面沒有單獨一組括號了', case when count(*) = 0 then '✅' else '🔴 ' || count(*) end from e where note ~ '^[^（）]+（[^（）]+）$'
union all
select '③ 名稱沒有變成空白的', case when count(*) = 0 then '✅' else '🔴 ' || count(*) end from e where memo is not null and btrim(coalesce(note, '')) = ''
union all
select '④ 登記那支：一個版本、收得到備註、登入的人叫得動、沒登入叫不到',
       case when count(*) = 1 and bool_and(pg_get_function_identity_arguments(p.oid) like '%p_memo text' and has_function_privilege('authenticated', p.oid, 'execute') and not has_function_privilege('anon', p.oid, 'execute')) then '✅' else '🔴' end
  from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = 'admin_fin_save_entry_tx'
union all
select '⑤ 清單、匯出、固定帶入、登記維修都有備註', case when count(*) = 4 then '✅' else '🔴 ' || count(*) end
  from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('admin_fin_range_tx', '_fin_export_core', '_fin_carry', 'admin_fin_asset_repair_tx') and pg_get_functiondef(p.oid) like '%memo%'
union all
select '⑥ 匯出真的跑得動', case when jsonb_array_length(public._fin_export_core('11111111-1111-1111-1111-111111111111', '22222222-2222-2222-2222-222222222222', date '2026-03-01', date '2026-03-31') -> 'entries') > 0 then '✅' else '🔴' end
union all
(select '⑦ 舉例', note || '　｜　' || memo from e where memo is not null and note like 'MAYU 紙杯%' order by entry_date desc limit 1)
union all
(select '⑦ 舉例', note || '　｜　' || memo from e where memo is not null and note like '%薪資%' order by entry_date desc limit 1);
