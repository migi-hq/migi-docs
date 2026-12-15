-- ============================================================
-- 2026-12-15 叫貨內容加「採購人、手機」，單號移到最上面
--
-- 使用者：「傳給廠商訊息（不管群組或是複製）加上採購人跟聯絡手機」，個人手機。
-- 使用者從十種排版選「② 單號移到最上面」：單號跟門市、日期都是「哪一張單」放一起；最下面只留採購人，有問題時人和電話就在眼前。
--   【叫貨】門市／日期 鐘點／單號（／客戶編號）→ 空行 → ・品名 × 數量 → 空行 → 希望到貨、備註 → 空行 → 採購人／手機
--   採購人 ＝ 開這張採購單的人（staff.name，真實姓名）
--   手機   ＝ 他自己的（店員登入用的那個會員帳號的手機）；沒有的話（例：總部 Email 帳號）改帶門市電話，兩個都沒有就只寫姓名
-- 只改 _inv_po_order_text 一支（傳到群組、複製給廠商都用它），後台畫面不用更新。
-- 舊的採購單也會帶（內容是按下去那一刻才組的）。
-- ============================================================
create or replace function public._inv_po_order_text(p_id uuid)
returns text language plpgsql stable security definer set search_path to 'public' as $function$
declare
  o      inv_pos%rowtype;
  v      text;
  v_cust text;
  v_tail text := '';
  v_who  text;
  v_tel  text;
  l      record;
  q      numeric;
  t      text;
  nl     constant text := chr(10);
begin
  select * into o from inv_pos where id = p_id;
  if not found then return null; end if;
  v := '【叫貨】' || coalesce((select name from stores where id = o.store_id), '') || nl
       || extract(month from o.ordered_on)::int || '/' || extract(day from o.ordered_on)::int
       || case when o.ordered_hour is null then '' else ' ' || lpad(o.ordered_hour::text, 2, '0') || ':00' end
       || nl || '單號 ' || o.doc_no;
  -- 客戶編號：廠商給這間店的，對方靠它查
  v_cust := nullif(btrim(coalesce((select customer_nos ->> o.store_id::text from inv_suppliers where id = o.supplier_id), '')), '');
  if v_cust is not null then v := v || nl || '客戶編號 ' || v_cust; end if;
  v := v || nl;                                  -- 空一行再開始列明細
  for l in
    select pl.item_id, pl.qty, pl.buy_qty, pl.free_qty, pl.note, i.name, i.unit, i.buy_unit, i.buy_ratio
      from inv_po_lines pl left join inv_items i on i.id = pl.item_id
     where pl.po_id = o.id order by pl.line_no
  loop
    if l.item_id is null then
      t := nullif(btrim(coalesce(l.note, '')), '');
    else
      q := l.qty - coalesce(l.free_qty, 0);   -- 寫給廠商的是買的數量，送的另外括號寫
      -- 當初用整箱打的、而且剛好整箱 ⇒ 寫幾箱；不然寫幾個
      if coalesce(l.buy_qty, 0) <> 0 and coalesce(l.buy_ratio, 0) > 0 and mod(q, l.buy_ratio) = 0 then
        t := l.name || ' × ' || public._inv_po_qty(q / l.buy_ratio) || ' ' || coalesce(l.buy_unit, '');
      else
        t := l.name || ' × ' || public._inv_po_qty(q) || ' ' || coalesce(l.unit, '');
      end if;
      t := rtrim(t);
      if coalesce(l.free_qty, 0) > 0 then
        t := t || '（送 ' || public._inv_po_qty(l.free_qty) || ' ' || coalesce(l.unit, '') || '）';
      end if;
    end if;
    if t is not null then v := v || nl || '・' || t; end if;
  end loop;
  if o.expected_on is not null then
    v_tail := v_tail || nl || '希望 ' || extract(month from o.expected_on)::int || '/' || extract(day from o.expected_on)::int
              || case when o.expected_hour is null then '' else ' ' || lpad(o.expected_hour::text, 2, '0') || ':00' end || ' 到貨';
  end if;
  if nullif(btrim(coalesce(o.note, '')), '') is not null then v_tail := v_tail || nl || btrim(o.note); end if;
  if v_tail <> '' then v := v || nl || v_tail; end if;

  -- 採購人：開單的人與他自己的手機；沒有手機就帶門市電話
  select nullif(btrim(coalesce(s.name, '')), ''), nullif(btrim(coalesce(m.phone, '')), '') into v_who, v_tel
    from staff s left join members m on m.id = s.member_id and m.deleted_at is null
   where s.id = o.created_by_staff_id;
  v_tel := coalesce(v_tel, nullif(btrim(coalesce((select phone from stores where id = o.store_id), '')), ''));
  if v_tel ~ '^09[0-9]{8}$' then v_tel := substr(v_tel, 1, 4) || '-' || substr(v_tel, 5, 3) || '-' || substr(v_tel, 8, 3); end if;
  if v_who is not null then v := v || nl || nl || '採購人 ' || v_who || coalesce(nl || v_tel, ''); end if;
  return v;
end $function$;

-- 驗證（手機中間遮起來，貼結果給別人看也沒關係；真的傳出去的是完整號碼）
select
  case when (select count(*) from pg_proc where pronamespace = 'public'::regnamespace and proname = '_inv_po_order_text') = 1
        and not has_function_privilege('anon', 'public._inv_po_order_text(uuid)', 'execute')
        and not has_function_privilege('authenticated', 'public._inv_po_order_text(uuid)', 'execute')
       then '✅' else '🔴' end || ' 只有一個版本，外面叫不到'  as "① 函式",
  case when (select count(*) from inv_pos where public._inv_po_order_text(id) ~ '\n單號 PO-\S+\n.*\n\n採購人 \S+\n09[0-9]{2}-[0-9]{3}-[0-9]{3}$') = (select count(*) from inv_pos)
       then '✅' else '🔴' end || ' 每一張都是單號在上面、採購人與手機在最下面'  as "② 採購人",
  (select regexp_replace(public._inv_po_order_text(id), '(09)[0-9]{2}-[0-9]{3}', '\1**-***') from inv_pos order by created_at desc limit 1)  as "③ 最新那張的叫貨內容";
