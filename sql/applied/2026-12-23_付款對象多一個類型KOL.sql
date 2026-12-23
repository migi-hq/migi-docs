-- 付款對象多一個類型「KOL」（2026-12-23 使用者）：名稱就寫「伯夷」「高雄點」，不在名字前面加 KOL
--
-- ① inv_suppliers.payee_kind 多一個值 kol；存檔的函式也認得它（只換一處清單，簽名與權限不變）
-- ② 「KOL 伯夷」改名「伯夷」、類型改 KOL；「高雄點」類型從其他改 KOL。費用那幾筆跟著顯示新名字，金額不變
--
-- 🔴 有一項對不上 ⇒ 整份中止，什麼都不會改。重跑也會中止。

do $patch$
declare
  v_oid oid; v_def text; v_n int; v_org uuid;
  v_old text := $q$not in ('goods', 'landlord', 'utility', 'telecom', 'software', 'franchise', 'other')$q$;
  v_new text := $q$not in ('goods', 'landlord', 'utility', 'telecom', 'software', 'franchise', 'kol', 'other')$q$;
begin
  alter table public.inv_suppliers drop constraint inv_suppliers_payee_kind_check;
  alter table public.inv_suppliers add constraint inv_suppliers_payee_kind_check
    check (payee_kind in ('goods', 'landlord', 'utility', 'telecom', 'software', 'franchise', 'kol', 'other'));
  comment on column public.inv_suppliers.payee_kind is '付款對象的類型：goods 進貨（只有這一種會出現在採購單、進貨單）／landlord 房東／utility 水電／telecom 電信／software 軟體服務／franchise 加盟總部／kol KOL／other 其他';

  select p.oid into strict v_oid from pg_proc p where p.pronamespace = 'public'::regnamespace and p.prokind = 'f' and p.proname = 'admin_inv_supplier_save_tx';
  v_def := pg_get_functiondef(v_oid);
  v_n := (length(v_def) - length(replace(v_def, v_old, ''))) / length(v_old);
  if v_n <> 1 then raise exception '存檔的函式對到 % 處（應該是 1），整份不做', v_n; end if;
  execute replace(v_def, v_old, v_new);

  select org_id into strict v_org from stores where id = '22222222-2222-2222-2222-222222222222';
  if exists (select 1 from inv_suppliers where org_id = v_org and name = '伯夷') then raise exception '名單上已經有「伯夷」'; end if;
  update inv_suppliers set name = replace(name, 'KOL ', ''), payee_kind = 'kol', updated_at = now()
   where org_id = v_org and name in ('KOL 伯夷', '高雄點') and payee_kind = 'other';
  get diagnostics v_n = row_count;
  if v_n <> 2 then raise exception 'KOL 對到 % 位（應該是 2），整份不做', v_n; end if;
end $patch$;

-- 驗證（單一 SELECT）
with q as (select s.name, count(e.id) n, coalesce(sum(e.amount), 0) a from inv_suppliers s left join fin_entries e on e.supplier_id = s.id and e.deleted_at is null and e.kind = 'expense'
            where s.payee_kind = 'kol' group by 1)
select '① KOL' as 檢查, case when count(*) = 2 and sum(n) = 3 and sum(a) = 10050 and count(*) filter (where name in ('伯夷', '高雄點')) = 2 then '✅ ' else '🔴 ' end
       || string_agg(name || ' ' || n || ' 筆 ' || a || ' 元', '、' order by a desc) as 結果 from q
union all
select '② 存檔認得 KOL、權限沒變', case when count(*) = 1 and bool_and(pg_get_functiondef(oid) ~ '''kol''') and bool_and(has_function_privilege('authenticated', oid, 'execute'))
         and not bool_or(has_function_privilege('anon', oid, 'execute')) then '✅' else '🔴' end
  from pg_proc where pronamespace = 'public'::regnamespace and proname = 'admin_inv_supplier_save_tx'
union all
select '③ 名單', case when count(*) = 39 and not exists (select 1 from inv_suppliers where name like 'KOL %') then '✅ ' else '🔴 ' end || count(*) || ' 家' from inv_suppliers;
