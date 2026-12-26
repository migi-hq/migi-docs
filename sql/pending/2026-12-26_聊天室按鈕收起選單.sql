-- 聊天室配桌：按卡片上的按鈕時，把下面的圖文選單收起來（2026-12-26 使用者：「卡片上面都會切到」）
--
-- 選單佔半個螢幕，卡片放不下、LINE 又捲到最底 ⇒ 標題被切掉。
-- LINE 官方：postback 按鈕可以帶 inputOption = closeRichMenu（手機 LINE 12.6 以上，舊版不理它）。
-- 所有按鈕都由 _lc_pb 產生，所以只改這一支；簽名不變、權限不變。可以重跑。
create or replace function public._lc_pb(p_label text, p_act text, p_pick jsonb default '{}', p_say text default null)
returns jsonb language sql immutable set search_path to 'public' as $$
  select jsonb_build_object('type', 'postback', 'label', left(p_label, 20), 'displayText', left(coalesce(p_say, p_label), 300),
    'inputOption', 'closeRichMenu',   -- 按下去就收起選單，卡片才看得到完整
    'data', 'mq=1&a=' || p_act || coalesce((select string_agg('&' || key || '=' || value, '' order by key)
                                              from jsonb_each_text(p_pick) where value is not null), ''))
$$;

-- ── 驗證（單一 SELECT，只讀）──
select '① 按鈕會收起選單' as "項目",
       case when public._lc_pb('測試', 'up', '{"q":"1"}') @> '{"inputOption":"closeRichMenu","data":"mq=1&a=up&q=1","displayText":"測試"}' then '✅' else '🔴' end as "結果"
union all
select '② 只有一個版本', case when count(*) = 1 then '✅ 1 支' else '🔴 ' || count(*) || ' 支' end
  from pg_proc where pronamespace = 'public'::regnamespace and proname = '_lc_pb'
union all
select '③ 前端叫不到、回覆程式叫得到',
       case when not has_function_privilege('anon', 'public._lc_pb(text,text,jsonb,text)', 'execute')
             and not has_function_privilege('authenticated', 'public._lc_pb(text,text,jsonb,text)', 'execute')
             and has_function_privilege('service_role', 'public._lc_pb(text,text,jsonb,text)', 'execute') then '✅' else '🔴' end;
