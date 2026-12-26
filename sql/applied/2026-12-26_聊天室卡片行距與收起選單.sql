-- 聊天室配桌：行距拉開、按卡片按鈕時收起圖文選單（2026-12-26 使用者：「卡片上面都會切到」「字的行距很擠」）
--
-- ① 選單佔半個螢幕，卡片放不下、標題被切掉 ⇒ 按鈕帶 inputOption = closeRichMenu（手機 LINE 12.6 以上，舊版不理它）。
-- ② 每行之間原本只留 0～4 像素 ⇒ 標題 6、內容 9、牌局清單 5。
-- 只改六支函式的排版，內容、規則、簽名、權限都不變。可以重跑。

create or replace function public._lc_pb(p_label text, p_act text, p_pick jsonb default '{}', p_say text default null)
returns jsonb language sql immutable set search_path to 'public' as $$
  select jsonb_build_object('type', 'postback', 'label', left(p_label, 20), 'displayText', left(coalesce(p_say, p_label), 300),
    'inputOption', 'closeRichMenu',   -- 按下去就收起選單，卡片才看得到完整
    'data', 'mq=1&a=' || p_act || coalesce((select string_agg('&' || key || '=' || value, '' order by key)
                                              from jsonb_each_text(p_pick) where value is not null), ''))
$$;

create or replace function public._lc_card(p_small text, p_big text, p_sub text, p_body jsonb, p_foot jsonb, p_aside text default null)
returns jsonb language sql immutable set search_path to 'public' as $$
  select jsonb_build_object('type', 'bubble', 'size', 'kilo',
    'header', jsonb_build_object('type', 'box', 'layout', 'vertical', 'backgroundColor', '#FAD6DC', 'spacing', '6px',
      'paddingTop', '16px', 'paddingBottom', '16px', 'paddingStart', '16px', 'paddingEnd', '16px',
      'contents', jsonb_build_array(case when p_aside is null then _lc_t(p_small)
                                         else jsonb_build_object('type', 'box', 'layout', 'baseline', 'spacing', 'md', 'contents', jsonb_build_array(   -- 右上角的小字；左邊太長就縮成「…」
                                                _lc_t(p_small, '{"wrap":false,"flex":1}'),
                                                _lc_t(p_aside, '{"size":"xs","color":"#5C5754","wrap":false,"flex":0}'))) end,
                                    _lc_t(p_big, '{"size":"xl","weight":"bold"}'))
                  || case when p_sub is null then '[]'::jsonb else jsonb_build_array(_lc_t(p_sub, '{"size":"xs"}')) end),
    'body', jsonb_build_object('type', 'box', 'layout', 'vertical', 'spacing', '9px',
      'paddingTop', '16px', 'paddingBottom', '8px', 'paddingStart', '16px', 'paddingEnd', '16px', 'contents', p_body),
    'footer', jsonb_build_object('type', 'box', 'layout', 'vertical', 'spacing', 'sm',
      'paddingAll', '12px', 'contents', p_foot))
$$;

create or replace function public._lc_ask(p_title text, p_note text, p_rows jsonb)
returns jsonb language sql immutable set search_path to 'public' as $$
  select _lc_flex(p_title, jsonb_build_object('type', 'bubble', 'size', 'kilo',
    'body', jsonb_build_object('type', 'box', 'layout', 'vertical', 'spacing', '9px', 'paddingAll', '16px',
      'contents', jsonb_build_array(_lc_t(p_title, '{"size":"md","weight":"bold"}'))
                  || case when p_note is null then '[]'::jsonb else jsonb_build_array(_lc_t(p_note, '{"size":"xs","color":"#726D69"}')) end
                  || p_rows)))
$$;

create or replace function public._lc_seats(p_queue uuid)
returns jsonb language sql stable security definer set search_path to 'public' as $$
  select jsonb_build_object('type', 'box', 'layout', 'horizontal', 'spacing', 'xs', 'contents', jsonb_agg(
    jsonb_build_object('type', 'box', 'layout', 'vertical', 'flex', 1, 'alignItems', 'center', 'contents',
      jsonb_build_array(jsonb_build_object('type', 'box', 'layout', 'vertical', 'width', '48px', 'height', '48px', 'cornerRadius', '24px',
        'contents', jsonb_build_array(jsonb_build_object('type', 'image', 'size', 'full', 'aspectMode', 'cover', 'aspectRatio', '1:1',
          'url', coalesce(_lc_face(p.member_id), 'https://app.migi.tw/line-card/empty.png')))),
        _lc_t(coalesce(p.display_name, '等待中'), jsonb_build_object('size', 'xxs', 'align', 'center', 'wrap', false, 'margin', '7px',
          'weight', case when p.member_id is null then 'regular' else 'bold' end,
          'color', case when p.member_id is null then '#726D69' else '#2E2B2C' end)))
      || case when p.rank is null then '[]'::jsonb else jsonb_build_array(
           jsonb_build_object('type', 'box', 'layout', 'vertical', 'backgroundColor', '#FAD6DC', 'cornerRadius', '9px', 'margin', '5px',
             'paddingTop', '2px', 'paddingBottom', '2px', 'paddingStart', '4px', 'paddingEnd', '4px',
             'contents', jsonb_build_array(_lc_t(p.rank, '{"size":"9px","weight":"bold","align":"center","wrap":false}')))) end) order by g.i))
    from (select generate_series(1, q.seats) as i from match_queues q where q.id = p_queue) g
    left join (select row_number() over (order by qp.joined_at) as i, qp.member_id, m.display_name, m.rank
                 from match_queue_players qp join members m on m.id = qp.member_id
                where qp.queue_id = p_queue and qp.left_at is null) p on p.i = g.i
$$;

create or replace function public._lc_mine(p_member uuid, p_queue uuid, p_head text default null)
returns jsonb language plpgsql stable security definer set search_path to 'public' as $$
declare q record; v_n int; v_name text; v_others text; v_url text; v_token text; v_info jsonb; v_when text; v_quit text;
begin
  select mq.*, s.name as store, s.address as addr, sl.label as stake, t.label as tbl, ts.activated_at
    into q from match_queues mq join stores s on s.id = mq.store_id join stake_levels sl on sl.id = mq.stake_level_id
    left join table_sessions ts on ts.id = mq.matched_session_id and ts.status = 'open' left join tables t on t.id = ts.table_id
   where mq.id = p_queue;
  select display_name into v_name from members where id = p_member;
  select count(*), string_agg(m.display_name, '、' order by qp.joined_at) filter (where qp.member_id <> p_member) into v_n, v_others
    from match_queue_players qp join members m on m.id = qp.member_id where qp.queue_id = p_queue and qp.left_at is null;
  v_when := _push_when_short(q.play_at);
  v_info := jsonb_build_array(_lc_t(q.stake || ' · ' || q.store),
                              _lc_t(concat_ws(' · ', q.game_type, q.flower, q.rounds), '{"size":"xs","color":"#726D69"}'));

  if q.status <> 'waiting' then
    return _lc_flex(v_name || '，你的牌局成桌了！' || v_when,
      _lc_card(v_name || case when q.activated_at is not null then '，牌局進行中' else '，你的牌局成桌了！' end,
               v_when, coalesce(q.tbl || ' 桌', '到店後櫃檯帶位'),
               v_info || jsonb_build_array(_lc_t('同桌：' || coalesce(v_others, '—')),
                 _lc_t('請準時到店切勿遲到，本場所禁止賭博或任何非法行為。', '{"size":"xs","color":"#726D69"}')),
               jsonb_build_array(_lc_btn('查看牌局詳情', _lc_uri('查看牌局詳情', 'https://liff.line.me/2011312117-Zuul0Ndo?tab=match')))));
  end if;

  v_quit := case when v_n = 1 and q.opened_by = p_member then '取消這桌' else '退出這桌' end;
  -- 邀朋友：打開 LINE 選好友，傳一段有這一桌連結的文字（連結跟 App 的邀請是同一條）
  select token into v_token from queue_invite_links where queue_id = p_queue and created_by = p_member;
  v_url := 'https://line.me/R/share?text=' || _url_encode('一起打麻將！' || v_when || ' 前開打' || E'\n' || q.store || ' · ' || q.stake
           || E'\n點這裡加入：\nhttps://liff.line.me/2011312117-Zuul0Ndo?q=' || v_token);
  return _lc_flex(v_name || '，還差 ' || (q.seats - v_n) || ' 位',
    _lc_card(coalesce(p_head, v_name || '，還在等人'), '還差 ' || (q.seats - v_n) || ' 位', '湊滿會用 LINE 通知你',
             jsonb_build_array(_lc_seats(p_queue), _lc_t(v_when || ' 前開打', '{"margin":"lg","weight":"bold"}')) || v_info,
             jsonb_build_array(
               jsonb_build_object('type', 'box', 'layout', 'horizontal', 'spacing', 'sm', 'contents',
                 case when v_token is null then '[]'::jsonb else jsonb_build_array(_lc_btn('邀朋友', _lc_uri('邀朋友', v_url))) end
                 || jsonb_build_array(_lc_btn('看目前人數', _lc_pb('看目前人數', 'up', jsonb_build_object('q', p_queue)), false))),
               jsonb_build_object('type', 'box', 'layout', 'vertical', 'paddingAll', '6px',
                 'action', _lc_pb(v_quit, 'lv', jsonb_build_object('q', p_queue)),
                 'contents', jsonb_build_array(_lc_t(v_quit, '{"size":"xs","color":"#726D69","align":"center"}')))),
             to_char(now() at time zone 'Asia/Taipei', 'HH24:MI') || ' 更新'));   -- 送出去的卡片不會自己變
end $$;

create or replace function public._lc_list(p_member uuid)
returns jsonb language plpgsql volatile security definer set search_path to 'public' as $$
declare v_st jsonb := _lc_store(p_member); v_org uuid; v_name text; v_rooms jsonb; v_n int; v_rows jsonb; v_foot jsonb; v_sub text;
begin
  select org_id, display_name into v_org, v_name from members where id = p_member;
  select coalesce(jsonb_agg(r order by (r ->> 'player_count')::int = 0, r ->> 'play_at'), '[]') into v_rooms
    from jsonb_array_elements(list_match_queues_tx(v_org, p_member, (v_st ->> 'id')::uuid)) r
   where (r ->> 'id')::uuid <> all (_lc_my_queues(p_member));
  v_n := jsonb_array_length(v_rooms);
  v_sub := (v_st ->> 'why') || '：' || (v_st ->> 'name');
  v_foot := jsonb_build_array(_lc_btn('自己開一桌', _lc_pb('自己開一桌', 'new')),
                              _lc_btn('到 App 看更多門市', _lc_uri('到 App 看更多門市', 'https://liff.line.me/2011312117-Zuul0Ndo?tab=match'), false));
  if v_n = 0 then
    return _lc_flex('目前沒有牌局在等人', _lc_card(v_name || '，你可以自己開一桌', '沒有牌局在等人', v_sub,
      jsonb_build_array(_lc_t('自己開一桌，選好時間和積分，湊滿就用 LINE 通知你。')), v_foot));
  end if;
  select jsonb_agg(x order by o, k) into v_rows from (
    select o, 0 as k, '{"type":"separator","color":"#DED9D5"}'::jsonb as x from generate_series(2, least(v_n, 5)) o
    union all
    select o, 1, jsonb_build_object('type', 'box', 'layout', 'horizontal', 'alignItems', 'center', 'paddingTop', '4px', 'paddingBottom', '4px', 'contents', jsonb_build_array(
             jsonb_build_object('type', 'box', 'layout', 'vertical', 'flex', 1, 'spacing', '5px', 'contents', jsonb_build_array(
               _lc_t(_push_when_short((r ->> 'play_at')::timestamptz), '{"weight":"bold"}'),
               _lc_t(sl.label || ' · ' || (r ->> 'rounds')),
               -- 還沒有人報名的寫「開放報名」，不寫「還差 4 位」（使用者 2026-12-26）
               _lc_t(case when (r ->> 'player_count')::int = 0 then '開放報名'
                          else '還差 ' || ((r ->> 'seats')::int - (r ->> 'player_count')::int) || ' 位' end, '{"size":"xs","color":"#726D69"}'))),
             jsonb_build_object('type', 'box', 'layout', 'vertical', 'width', '60px', 'cornerRadius', '17px', 'borderWidth', '1px',
               'borderColor', '#2E2B2C', 'paddingAll', '7px',
               'action', _lc_pb('報名', 'j', jsonb_build_object('q', r ->> 'id'), '報名 ' || _push_when_short((r ->> 'play_at')::timestamptz) || ' · ' || sl.label),
               'contents', jsonb_build_array(_lc_t('報名', '{"weight":"bold","align":"center"}')))))
      from jsonb_array_elements(v_rooms) with ordinality z(r, o) join stake_levels sl on sl.id = (r ->> 'stake_level_id')::uuid
     where o <= 5) y;
  if v_n > 5 then
    v_rows := v_rows || jsonb_build_array(_lc_t('還有 ' || (v_n - 5) || ' 桌，到 App 看', '{"size":"xs","color":"#726D69"}'));
  end if;
  return _lc_flex(v_n || ' 桌在等人', _lc_card(v_name || '，選一桌報名', v_n || ' 桌在等人', v_sub, v_rows, v_foot));
end $$;

-- ── 驗證（單一 SELECT，只讀）──
with f as (select oid, proname, pg_get_functiondef(oid) as d from pg_proc
            where pronamespace = 'public'::regnamespace and proname in ('_lc_pb', '_lc_card', '_lc_ask', '_lc_seats', '_lc_mine', '_lc_list'))
select '① 按鈕會收起選單' as "項目",
       case when public._lc_pb('測試', 'up', '{"q":"1"}') @> '{"inputOption":"closeRichMenu","data":"mq=1&a=up&q=1","displayText":"測試"}' then '✅' else '🔴' end as "結果"
union all
select '② 行距拉開了', case when public._lc_card('a', 'b', 'c', '[]', '[]') #>> '{header,spacing}' = '6px'
        and public._lc_card('a', 'b', 'c', '[]', '[]') #>> '{body,spacing}' = '9px'
        and (select d like '%''spacing'', ''5px''%' from f where proname = '_lc_list') then '✅' else '🔴' end
union all
select '③ 六支、各一個版本', case when count(*) = 6 and count(distinct proname) = 6 then '✅ ' else '🔴 ' end || count(*) || ' 支' from f
union all
select '④ 前端叫不到、回覆程式叫得到', case when bool_or(has_function_privilege('anon', oid, 'execute') or has_function_privilege('authenticated', oid, 'execute')) then '🔴'
        when bool_and(has_function_privilege('service_role', oid, 'execute')) then '✅' else '🔴' end from f;
