/* ============================================================
   2026-12-04 費用與開店投資的細項改用正式名稱，並加一句「說明」
   使用者：「改成參考台灣大企業的正式名稱，不要自己想」「寫成專有名詞有可能不知道這是啥，該怎麼解決？」

   名稱的來源（不是自己取的）：
   · 財政部《營利事業所得稅結算申報書》（111 年度）損益及稅額計算表，營業費用第 10～32 欄：
     薪資支出、租金支出、文具用品、旅費、運費、郵電費、修繕費、廣告費、水電瓦斯費、保險費、交際費、
     捐贈、稅捐、呆帳損失、折舊、各項耗竭及攤提、外銷損失、伙食費、職工福利、研究發展費、佣金支出、訓練費、其他費用
     同一份申報書的明細表另有：權利金、勞務費、耗材費用；營業成本是「本期進貨」
   · 開店投資照經濟部會計科目（fin_accounts 已有的：租賃權益改良、機（器）具及設備、生財器具、存出保證金、
     未完工程及預付購置設備款、開辦費、特許權）；雜項購置照《營利事業所得稅查核準則》
   規則：細項名稱 ＝ 申報書上的科目名稱；同一科目底下有好幾個細項時寫成「科目－子目」（台灣企業會計系統常見寫法）

   看不懂專有名詞怎麼辦：每個細項多一欄 description（白話＋例子），
   登記卡點了細項就顯示、管理分類看得到也改得了 —— 同 QuickBooks、Xero 會計科目的「說明」欄，不是備註
   （備註記「這一筆」買了什麼，說明講「這一類」放什麼）

   ⚠ 只改給人看的名稱與說明；代碼（code）、會計科目（account）、已登記的資料都不動
   ⚠ admin_fin_category_save_tx 多一個參數 ⇒ DROP 重建、補 GRANT（硬規則 2、2.7）。
     新參數預設 null ＝「說明不變」，舊版前端照樣能存，不會把說明清掉
   ============================================================ */

-- ① 說明欄
alter table public.fin_categories add column if not exists description text;
comment on column public.fin_categories.description is
  '給人看的白話說明與例子（2026-12-04）。名稱用正式科目名稱，看不懂的人看這一句';

-- ② 正式名稱 ＋ 說明（大類不動）
update public.fin_categories c
   set label = v.label, description = v.descr, updated_at = now()
  from (values
    -- 銷貨成本（申報書：本期進貨）
    ('cogs_drink',     '進貨－飲料',              '可樂機原料、飲料原料'),
    ('cogs_food',      '進貨－餐點',              '料理包、水餃、厚片、炸物、雞蛋、青菜、醬料'),
    ('cogs_snack',     '進貨－零食',              '賣給客人的零食、餅乾'),
    ('cogs_merch',     '進貨－周邊商品',          '要賣給客人的周邊，例如鑰匙圈'),
    -- 人事
    ('pay_salary',     '薪資支出－正職',          '正職員工的月薪'),
    ('pay_hourly',     '薪資支出－兼職',          '兼職、工讀生的時薪'),
    ('pay_bonus',      '薪資支出－獎金',          '績效獎金、年終獎金'),
    ('pay_pension',    '薪資支出－退休金',        '公司幫員工提撥的勞退 6%'),
    ('pay_insurance',  '保險費－勞健保',          '勞保、健保公司負擔的部分'),
    ('pay_meal',       '伙食費',                  '員工餐、員工伙食津貼'),
    ('pay_welfare',    '職工福利',                '尾牙、員工聚餐、節日禮盒、員工活動'),
    ('pay_training',   '訓練費',                  '員工上課、考證照、教育訓練'),
    -- 營運
    ('ops_power',      '水電瓦斯費－電費',        '台電電費'),
    ('ops_water_gas',  '水電瓦斯費－水費及瓦斯',  '自來水費、瓦斯費'),
    ('ops_net',        '郵電費－網路及電話',      '網路月租、公務手機月租'),
    ('ops_sms',        '郵電費－簡訊',            '註冊驗證碼簡訊、LINE 推播加購'),
    ('ops_card_fee',   '其他費用－手續費',        '刷卡、行動支付被收的手續費'),
    ('ops_software',   '其他費用－軟體使用費',    'YouTube、WorkDo、POS 等系統的月費或年費'),
    ('ops_tiles',      '雜項購置－牌具',          '麻將牌、牌尺、骰子、籌碼卡、坐墊（單價低、會耗損汰換的）'),
    ('ops_supplies',   '其他費用－營業耗材',      '紙杯、吸管、衛生紙、擦手紙、免洗餐具、小廚具、電池'),
    ('ops_clean_sup',  '其他費用－清潔用品',      '垃圾袋、洗碗精、菜瓜布、芳香劑、拖把'),
    ('ops_clean_svc',  '勞務費－清潔',            '請人來清潔、通水管、清油水分離槽'),
    ('ops_repair',     '修繕費',                  '設備維修、換零件、修水電、維修用的工具'),
    -- 行銷
    ('mkt_ads',        '廣告費－廣告投放',        'Facebook、Instagram、Google 廣告與拍攝'),
    ('mkt_print',      '廣告費－印刷品',          '會員卡、立牌、文宣、貼紙、價目牌'),
    ('mkt_event',      '廣告費－活動及贈品',      '開幕活動、贈品、佈置'),
    -- 場地
    ('occ_rent',       '租金支出－店租',          '每個月的房租'),
    ('occ_mgmt',       '租金支出－管理費',        '大樓管理費'),
    ('occ_insurance',  '保險費－營業場所',        '公共意外險、火險'),
    ('occ_tax',        '稅捐',                    '房屋稅、印花稅等稅費（營所稅不算在這裡）'),
    -- 管理
    ('adm_accounting', '勞務費－會計師',          '記帳費、會計師簽證'),
    ('adm_legal',      '勞務費－律師及顧問',      '律師、公證、公司登記代辦、消防安檢簽證'),
    ('adm_office',     '文具用品',                '文具、影印、印章、收納盒'),
    ('adm_travel',     '旅費',                    '計程車、車馬費、出差的交通與住宿'),
    ('adm_freight',    '運費',                    '進貨或寄送東西的運費'),
    ('adm_entertain',  '交際費',                  '招待客戶、廠商的餐費與禮品'),
    ('adm_donation',   '捐贈',                    '捐款、贊助'),
    ('adm_misc',       '其他費用－雜支',          '歸不進其他細項的支出；罰鍰稅法上不能列費用，要另外告訴會計師'),
    ('adm_royalty',    '權利金－加盟',            '每個月付給品牌的加盟月費、授權費'),
    -- 開店投資
    ('cap_fitout',     '租賃權益改良',            '在租來的店面做的裝潢、隔間、水電、網路佈線'),
    ('cap_equipment',  '機（器）具及設備－營業設備', '自動麻將桌等營業用的機器'),
    ('cap_aircon',     '機（器）具及設備－空調設備', '冷氣、空調'),
    ('cap_kitchen',    '機（器）具及設備－廚房設備', '製冰機、冷凍櫃、淨水器、封膜機'),
    ('cap_it',         '機（器）具及設備－資訊設備', '電腦、POS、刷卡機、監視器、電子看板、手機'),
    ('cap_furniture',  '生財器具',                '桌椅、邊桌、燈具、垃圾桶、擴香機等營業用器具'),
    ('cap_cip',        '預付設備款',              '開店前先付的訂金、還沒交貨的設備款'),
    ('cap_deposit',    '存出保證金－店面押金',    '房租押金，退租時退回'),
    ('cap_util_dep',   '存出保證金－水電瓦斯押金', '台電、自來水、瓦斯的保證金'),
    ('cap_opening',    '開辦費',                  '公司設立登記、開幕前的雜項開銷'),
    ('cap_franchise',  '特許權－加盟金及授權金',  '一次付清的加盟金、品牌授權金')
  ) as v(code, label, descr)
 where c.code = v.code;

-- ③ 讀一個月：分類多帶 description（其餘照 2026-12-04 線上版）
create or replace function public.admin_fin_month_tx(p_store uuid, p_month date)
 returns jsonb
 language plpgsql
 security definer
 set search_path to 'public'
as $function$
declare
  v_org  uuid := public.current_org_id();
  v_from date := date_trunc('month', p_month)::date;
  v_to   date := (date_trunc('month', p_month) + interval '1 month')::date;
  v_carried int := 0;
begin
  if not public.can('finance.write') then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部可以登記營收與費用');
  end if;
  if p_month is null then
    return jsonb_build_object('ok', false, 'reason', 'bad_month', 'message', '沒有指定月份');
  end if;
  if not exists (select 1 from stores where id = p_store and org_id = v_org and deleted_at is null) then
    return jsonb_build_object('ok', false, 'reason', 'bad_store', 'message', '找不到這間門市');
  end if;

  v_carried := public._fin_carry(p_store, v_from);

  return jsonb_build_object(
    'ok', true,
    'month', v_from,
    'today', (now() at time zone 'Asia/Taipei')::date,
    'carried', v_carried,
    'categories', (
      select coalesce(jsonb_agg(jsonb_build_object('code', c.code, 'kind', c.kind, 'label', c.label,
                                                   'parent', c.parent_code, 'group', c.is_group,
                                                   'account', c.account, 'behavior', c.cost_behavior,
                                                   'active', c.is_active, 'description', c.description) order by c.sort), '[]'::jsonb)
        from fin_categories c),
    'revenue', (
      select coalesce(jsonb_agg(jsonb_build_object('date', e.entry_date, 'code', e.category_code, 'amount', e.amount)), '[]'::jsonb)
        from fin_entries e
       where e.store_id = p_store and e.kind = 'revenue' and e.deleted_at is null
         and e.entry_date >= v_from and e.entry_date < v_to),
    'expenses', (
      select coalesce(jsonb_agg(jsonb_build_object('id', e.id, 'date', e.entry_date, 'code', e.category_code,
                                                   'amount', e.amount, 'note', e.note,
                                                   'fixed', e.is_fixed, 'from', e.from_entry_id, 'source', e.source)
                                order by e.entry_date, e.created_at), '[]'::jsonb)
        from fin_entries e
       where e.store_id = p_store and e.kind = 'expense' and e.deleted_at is null
         and e.entry_date >= v_from and e.entry_date < v_to),
    'pending', public._fin_pending(p_store, v_from),
    'recall', public._fin_recall(p_store, v_from),
    'capex', (
      select coalesce(jsonb_agg(jsonb_build_object('id', e.id, 'date', e.entry_date, 'code', e.category_code,
                                                   'amount', e.amount, 'note', e.note)
                                order by e.entry_date, e.created_at), '[]'::jsonb)
        from fin_entries e
       where e.store_id = p_store and e.kind = 'capex' and e.deleted_at is null),
    'months', (
      select coalesce(jsonb_agg(jsonb_build_object('month', s.m, 'revenue', s.rev, 'revenue_days', s.days, 'expense', s.exp)
                                order by s.m), '[]'::jsonb)
        from (select date_trunc('month', e.entry_date)::date as m,
                     coalesce(sum(e.amount) filter (where e.kind = 'revenue'), 0) as rev,
                     count(distinct e.entry_date) filter (where e.kind = 'revenue') as days,
                     coalesce(sum(e.amount) filter (where e.kind = 'expense'), 0) as exp
                from fin_entries e
               where e.store_id = p_store and e.deleted_at is null and e.kind in ('revenue', 'expense')
               group by 1) s)
  );
end $function$;

-- ④ 管理分類：細項多帶 description
create or replace function public.admin_fin_categories_tx(p_kind text)
 returns jsonb
 language plpgsql
 security definer
 set search_path to 'public'
as $function$
begin
  if not public.can('finance.write') then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部可以管理分類');
  end if;
  if p_kind is null or p_kind not in ('expense', 'capex') then
    return jsonb_build_object('ok', false, 'reason', 'bad_kind', 'message', '只能管理費用或開店投資的分類');
  end if;
  return jsonb_build_object(
    'ok', true,
    'kind', p_kind,
    'accounts', (select coalesce(jsonb_agg(a.name order by a.sort), '[]'::jsonb)
                   from fin_accounts a where a.kind = p_kind),
    'groups', (select coalesce(jsonb_agg(jsonb_build_object('code', g.code, 'label', g.label) order by g.sort), '[]'::jsonb)
                 from fin_categories g where g.kind = p_kind and g.is_group),
    'items', (select coalesce(jsonb_agg(jsonb_build_object(
                       'code', c.code, 'parent', c.parent_code, 'label', c.label, 'description', c.description,
                       'account', c.account, 'behavior', c.cost_behavior, 'active', c.is_active,
                       'n', (select count(*) from fin_entries e where e.category_code = c.code and e.deleted_at is null),
                       'used', exists (select 1 from fin_entries e where e.category_code = c.code))
                     order by c.sort), '[]'::jsonb)
                from fin_categories c where c.kind = p_kind and not c.is_group)
  );
end $function$;

-- ⑤ 存細項：多一個 p_description（null ＝ 不變；空白 ＝ 清掉；最多 60 字）
drop function if exists public.admin_fin_category_save_tx(text, text, text, text, text);
create function public.admin_fin_category_save_tx(p_code text, p_parent text, p_label text, p_account text, p_behavior text,
                                                  p_description text default null)
 returns jsonb
 language plpgsql
 security definer
 set search_path to 'public'
as $function$
declare
  v_staff  uuid := (select staff_id from public.current_staff());
  v_label  text := btrim(coalesce(p_label, ''));
  v_desc   text := nullif(btrim(coalesce(p_description, '')), '');
  v_parent text;
  v_kind   text;
  v_beh    text;
  v_code   text;
  v_sort   int;
begin
  if not public.can('finance.write') then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部可以管理分類');
  end if;

  -- 先認出種類：新增看大類、修改看細項本身
  if p_code is null then
    select g.code, g.kind into v_parent, v_kind from fin_categories g
     where g.code = p_parent and g.kind in ('expense', 'capex') and g.is_group;
    if v_parent is null then
      return jsonb_build_object('ok', false, 'reason', 'bad_parent', 'message', '找不到這個大類，請重新整理');
    end if;
  else
    select c.parent_code, c.kind into v_parent, v_kind from fin_categories c
     where c.code = p_code and c.kind in ('expense', 'capex') and not c.is_group;
    if v_parent is null then
      return jsonb_build_object('ok', false, 'reason', 'not_found', 'message', '找不到這個細項，請重新整理');
    end if;
  end if;

  if v_label = '' then
    return jsonb_build_object('ok', false, 'reason', 'empty_label', 'message', '名稱不能空白');
  end if;
  if char_length(v_label) > 20 then
    return jsonb_build_object('ok', false, 'reason', 'long_label', 'message', '名稱最多 20 個字');
  end if;
  if char_length(coalesce(v_desc, '')) > 60 then
    return jsonb_build_object('ok', false, 'reason', 'long_desc', 'message', '說明最多 60 個字');
  end if;
  if not exists (select 1 from fin_accounts a where a.name = p_account and a.kind = v_kind) then
    return jsonb_build_object('ok', false, 'reason', 'bad_account', 'message', '請從清單選一個會計科目');
  end if;
  if v_kind = 'expense' then
    if p_behavior is null or p_behavior not in ('fixed', 'variable') then
      return jsonb_build_object('ok', false, 'reason', 'bad_behavior', 'message', '請選固定或變動');
    end if;
    v_beh := p_behavior;
  else
    v_beh := null;   -- 開店投資不分固定或變動
  end if;

  if exists (select 1 from fin_categories c
              where c.kind = v_kind and not c.is_group
                and lower(btrim(c.label)) = lower(v_label)
                and c.code is distinct from p_code) then
    return jsonb_build_object('ok', false, 'reason', 'dup_label', 'message', '已經有叫「' || v_label || '」的細項');
  end if;

  if p_code is null then
    loop
      v_code := case when v_kind = 'capex' then 'cap' else replace(v_parent, 'grp_', '') end
                || '_' || substr(md5(gen_random_uuid()::text), 1, 6);
      exit when not exists (select 1 from fin_categories where code = v_code);
    end loop;
    select coalesce(max(c.sort), (select g.sort from fin_categories g where g.code = v_parent)) + 10 into v_sort
      from fin_categories c where c.parent_code = v_parent;
    insert into fin_categories (code, kind, label, sort, is_active, parent_code, is_group, account, cost_behavior,
                                description, created_by_staff_id, updated_by_staff_id, updated_at)
    values (v_code, v_kind, v_label, v_sort, true, v_parent, false, p_account, v_beh,
            v_desc, v_staff, v_staff, now());
    return jsonb_build_object('ok', true, 'code', v_code, 'created', true);
  end if;

  update fin_categories
     set label = v_label, account = p_account, cost_behavior = v_beh,
         description = case when p_description is null then description else v_desc end,
         updated_by_staff_id = v_staff, updated_at = now()
   where code = p_code;
  return jsonb_build_object('ok', true, 'code', p_code, 'created', false);
end $function$;
grant execute on function public.admin_fin_category_save_tx(text, text, text, text, text, text) to authenticated;

-- 驗證（單一 SELECT，不用 raise）
select concat_ws(E'\n',
  (select case when count(*) = 50 then '✅' else '🔴' end || ' 改了名稱與說明的細項 ' || count(*) || '（期望 50 ＝ 費用 39 ＋ 開店投資 11）'
     from fin_categories where not is_group and kind in ('expense', 'capex') and description is not null),
  (select case when count(*) = 0 then '✅' else '🔴' end || ' 還沒有說明的細項 ' || count(*) || coalesce('：' || string_agg(code, '、'), '')
     from fin_categories where not is_group and kind in ('expense', 'capex') and description is null),
  (select case when label = '其他費用－營業耗材' and account = '其他費用或損失' then '✅' else '🔴' end
          || ' 杯具紙巾那一項 → ' || label || '（科目 ' || account || ' 不變）' from fin_categories where code = 'ops_supplies'),
  (select case when label = '雜項購置－牌具' and account = '雜項購置' then '✅' else '🔴' end
          || ' 牌具那一項 → ' || label || '（科目 ' || account || ' 不變）' from fin_categories where code = 'ops_tiles'),
  (select case when count(*) = 1 then '✅' else '🔴' end || ' 存細項的函式只有一個版本（' || count(*) || '）'
     from pg_proc where pronamespace = 'public'::regnamespace and proname = 'admin_fin_category_save_tx'),
  (select case when has_function_privilege('authenticated', 'public.admin_fin_category_save_tx(text,text,text,text,text,text)', 'execute')
                and not has_function_privilege('anon', 'public.admin_fin_category_save_tx(text,text,text,text,text,text)', 'execute')
               then '✅' else '🔴' end || ' 存細項：登入的人叫得動、沒登入的叫不動'),
  (select case when pg_get_functiondef('public.admin_fin_month_tx(uuid,date)'::regprocedure) like '%''description'', c.description%'
                and pg_get_functiondef('public.admin_fin_categories_tx(text)'::regprocedure) like '%''description'', c.description%'
               then '✅' else '🔴' end || ' 讀一個月、管理分類兩支都回傳說明'),
  (select case when count(*) = (select count(*) from fin_entries where deleted_at is null) then '✅' else '🔴' end
          || ' 已登記的資料一筆都沒動（' || count(*) || ' 筆仍對得到細項）'
     from fin_entries e join fin_categories c on c.code = e.category_code where e.deleted_at is null)
) as "驗證";
