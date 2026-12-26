/* ============================================================
   官方帳號聊天室配桌：我要配桌／報名／自己開一桌／取消，都在 LINE 對話裡完成
   2026-12-26 · 使用者看過互動預覽後「開始做」
   📄 預覽：docs/_資產/MIGI客人_LINE/聊天室開桌_互動預覽.html

   怎麼運作
   · Edge Function line-webhook 驗過 LINE 簽名之後，把「誰、按了什麼」交給 line_chat_tx，它回要傳的訊息
   · 選到哪裡全部帶在按鈕的 data 裡（不另外存狀態）⇒ 往上滑按舊卡片，就是照那張卡片當時的選擇走
   · 報名、開桌、退出直接叫 App 現有的 join／create／leave_match_queue_tx，規則只有那一份
     那幾支只認 JWT ⇒ 這裡把「LINE 已經驗過的那個人」放進這個交易的 JWT 內容（只在這個交易有效）
   🔴 line_chat_tx 收的 LINE id 等於身分 ⇒ 只給 service_role，永遠不要授權給前端

   結構沒有動：沒有新表、沒有新欄位
   ============================================================ */

-- ── 小零件：卡片的組件 ─────────────────────────────
create or replace function public._lc_t(p text, p_opt jsonb default '{}')
returns jsonb language sql immutable set search_path to 'public' as $$
  select jsonb_build_object('type', 'text', 'text', coalesce(nullif(p, ''), ' '), 'size', 'sm', 'color', '#2E2B2C', 'wrap', true) || p_opt
$$;

create or replace function public._lc_uri(p_label text, p_uri text)
returns jsonb language sql immutable set search_path to 'public' as $$
  select jsonb_build_object('type', 'uri', 'label', left(p_label, 20), 'uri', p_uri)
$$;

-- 按鈕帶的資料：a＝做什麼，其餘是目前的選擇（沒有值的不帶）
create or replace function public._lc_pb(p_label text, p_act text, p_pick jsonb default '{}', p_say text default null)
returns jsonb language sql immutable set search_path to 'public' as $$
  select jsonb_build_object('type', 'postback', 'label', left(p_label, 20), 'displayText', left(coalesce(p_say, p_label), 300),
    'data', 'mq=1&a=' || p_act || coalesce((select string_agg('&' || key || '=' || value, '' order by key)
                                              from jsonb_each_text(p_pick) where value is not null), ''))
$$;

-- 黑底（主要）或白底灰框（次要）的圓角按鈕
create or replace function public._lc_btn(p_text text, p_action jsonb, p_main boolean default true)
returns jsonb language sql immutable set search_path to 'public' as $$
  select jsonb_build_object('type', 'box', 'layout', 'vertical', 'cornerRadius', '20px', 'paddingAll', '10px', 'flex', 1,
           'backgroundColor', case when p_main then '#2E2B2C' else '#FFFFFF' end, 'action', p_action,
           'contents', jsonb_build_array(_lc_t(p_text, jsonb_build_object('weight', 'bold', 'align', 'center', 'wrap', false,
                         'color', case when p_main then '#FFFFFF' else '#2E2B2C' end))))
      || case when p_main then '{}'::jsonb else '{"borderWidth":"1px","borderColor":"#DED9D5"}'::jsonb end
$$;

-- 選項格子：一列 p_cols 個，不滿的補空格；p_on 那一格標粉色
create or replace function public._lc_grid(p_items jsonb, p_cols int, p_on text default null)
returns jsonb language sql immutable set search_path to 'public' as $$
  select coalesce(jsonb_agg(jsonb_build_object('type', 'box', 'layout', 'horizontal', 'spacing', 'sm', 'contents',
           cells || coalesce((select jsonb_agg('{"type":"filler"}'::jsonb) from generate_series(n + 1, p_cols)), '[]')) order by r), '[]')
    from (select (o - 1) / p_cols as r,
                 jsonb_agg(jsonb_build_object('type', 'box', 'layout', 'vertical', 'flex', 1, 'cornerRadius', '10px', 'paddingAll', '10px',
                   'borderWidth', '1px',
                   'borderColor',     case when i ->> 't' = p_on then '#FAD6DC' else '#DED9D5' end,
                   'backgroundColor', case when i ->> 't' = p_on then '#FAD6DC' else '#FFFFFF' end,
                   'action', i -> 'action',
                   'contents', jsonb_build_array(_lc_t(i ->> 't', '{"weight":"bold","align":"center","wrap":false,"adjustMode":"shrink-to-fit"}'))) order by o)
                   as cells, count(*)::int as n
            from jsonb_array_elements(p_items) with ordinality x(i, o) group by 1) g
$$;

create or replace function public._lc_flex(p_alt text, p_contents jsonb)
returns jsonb language sql immutable set search_path to 'public' as $$
  select jsonb_build_object('type', 'flex', 'altText', left(p_alt, 400), 'contents', p_contents)
$$;

-- 一張卡片：粉色標題區（小字、大字、說明）＋ 白底內容 ＋ 按鈕
create or replace function public._lc_card(p_small text, p_big text, p_sub text, p_body jsonb, p_foot jsonb, p_aside text default null)
returns jsonb language sql immutable set search_path to 'public' as $$
  select jsonb_build_object('type', 'bubble', 'size', 'kilo',
    'header', jsonb_build_object('type', 'box', 'layout', 'vertical', 'backgroundColor', '#FAD6DC',
      'paddingTop', '14px', 'paddingBottom', '14px', 'paddingStart', '16px', 'paddingEnd', '16px',
      'contents', jsonb_build_array(_lc_t(p_small, '{"size":"xs","color":"#5C5754"}'),
                                    case when p_aside is null then _lc_t(p_big, '{"size":"xl","weight":"bold"}')
                                         else jsonb_build_object('type', 'box', 'layout', 'baseline', 'spacing', 'md', 'contents', jsonb_build_array(   -- 大字旁邊的小字
                                                _lc_t(p_big, '{"size":"xl","weight":"bold","flex":0}'),
                                                _lc_t(p_aside, '{"size":"xs","color":"#5C5754","wrap":false}'))) end)
                  || case when p_sub is null then '[]'::jsonb else jsonb_build_array(_lc_t(p_sub, '{"size":"xs"}')) end),
    'body', jsonb_build_object('type', 'box', 'layout', 'vertical', 'spacing', 'sm',
      'paddingTop', '14px', 'paddingBottom', '6px', 'paddingStart', '16px', 'paddingEnd', '16px', 'contents', p_body),
    'footer', jsonb_build_object('type', 'box', 'layout', 'vertical', 'spacing', 'sm',
      'paddingAll', '12px', 'contents', p_foot))
$$;

-- 問一題的小卡片（沒有粉色標題）
create or replace function public._lc_ask(p_title text, p_note text, p_rows jsonb)
returns jsonb language sql immutable set search_path to 'public' as $$
  select _lc_flex(p_title, jsonb_build_object('type', 'bubble', 'size', 'kilo',
    'body', jsonb_build_object('type', 'box', 'layout', 'vertical', 'spacing', 'sm', 'paddingAll', '14px',
      'contents', jsonb_build_array(_lc_t(p_title, '{"size":"md","weight":"bold"}'))
                  || case when p_note is null then '[]'::jsonb else jsonb_build_array(_lc_t(p_note, '{"size":"xs","color":"#8B8582"}')) end
                  || p_rows)))
$$;

-- 一句話，可以帶快捷按鈕（排在輸入框上方，按完就消失）
create or replace function public._lc_say(p_text text, p_quick jsonb default null)
returns jsonb language sql immutable set search_path to 'public' as $$
  select jsonb_build_object('type', 'text', 'text', p_text)
      || case when p_quick is null then '{}'::jsonb
              else jsonb_build_object('quickReply', jsonb_build_object('items',
                     (select jsonb_agg(jsonb_build_object('type', 'action', 'action', a) order by o)
                        from jsonb_array_elements(p_quick) with ordinality q(a, o)))) end
$$;

/* 大頭貼網址。LINE 卡片只收 JPG、PNG ⇒ 上傳的照片是 webp 時改用小熊；
   小熊圖放在 migi-web/public/line-card/（PNG） */
create or replace function public._lc_face(p_member uuid)
returns text language sql stable security definer set search_path to 'public' as $$
  select case
    when m.avatar_source = 'hidden' then 'https://app.migi.tw/line-card/hidden.png'
    when m.avatar_source = 'line' and m.avatar_url like 'https://%' then m.avatar_url
    when m.avatar_source = 'photo' and m.avatar_photo_path ~ '\.jpg$'
      then 'https://roksgepxxmcewlkshtzn.supabase.co/storage/v1/object/public/member-avatars/' || m.avatar_photo_path
    when m.avatar_bear in ('bronze', 'silver', 'gold', 'platinum', 'diamond', 'master', 'quegod')
      then 'https://app.migi.tw/line-card/bear-' || m.avatar_bear || '.png'
    else 'https://app.migi.tw/line-card/bear-default.png' end
    from members m where m.id = p_member
$$;

-- 四個座位一排：大頭貼、名字、段位；空位是虛線「？」＋「等待中」（照 App 的 SeatRow）
create or replace function public._lc_seats(p_queue uuid)
returns jsonb language sql stable security definer set search_path to 'public' as $$
  select jsonb_build_object('type', 'box', 'layout', 'horizontal', 'spacing', 'xs', 'contents', jsonb_agg(
    jsonb_build_object('type', 'box', 'layout', 'vertical', 'flex', 1, 'alignItems', 'center', 'contents',
      jsonb_build_array(jsonb_build_object('type', 'box', 'layout', 'vertical', 'width', '48px', 'height', '48px', 'cornerRadius', '24px',
        'contents', jsonb_build_array(jsonb_build_object('type', 'image', 'size', 'full', 'aspectMode', 'cover', 'aspectRatio', '1:1',
          'url', coalesce(_lc_face(p.member_id), 'https://app.migi.tw/line-card/empty.png')))),
        _lc_t(coalesce(p.display_name, '等待中'), jsonb_build_object('size', 'xxs', 'align', 'center', 'wrap', false, 'margin', 'sm',
          'weight', case when p.member_id is null then 'regular' else 'bold' end,
          'color', case when p.member_id is null then '#8B8582' else '#2E2B2C' end)))
      || case when p.rank is null then '[]'::jsonb else jsonb_build_array(
           jsonb_build_object('type', 'box', 'layout', 'vertical', 'backgroundColor', '#FAD6DC', 'cornerRadius', '9px', 'margin', 'xs',
             'paddingTop', '2px', 'paddingBottom', '2px', 'paddingStart', '4px', 'paddingEnd', '4px',
             'contents', jsonb_build_array(_lc_t(p.rank, '{"size":"9px","weight":"bold","align":"center","wrap":false}')))) end) order by g.i))
    from (select generate_series(1, q.seats) as i from match_queues q where q.id = p_queue) g
    left join (select row_number() over (order by qp.joined_at) as i, qp.member_id, m.display_name, m.rank
                 from match_queue_players qp join members m on m.id = qp.member_id
                where qp.queue_id = p_queue and qp.left_at is null) p on p.i = g.i
$$;

-- 這個人現在在哪幾桌（跟 App 同一個判斷：等人、已成桌、桌還開著）
create or replace function public._lc_my_queues(p_member uuid)
returns uuid[] language sql stable security definer set search_path to 'public' as $$
  select coalesce(array_agg(q.id order by case q.status when 'seated' then 0 when 'matched' then 1 else 2 end, qp.joined_at desc), '{}')
    from match_queue_players qp join match_queues q on q.id = qp.queue_id
   where qp.member_id = p_member and qp.left_at is null
     and (q.status = 'matched'
          or (q.status = 'waiting' and q.expires_at > now())
          or (q.status = 'seated' and migi_seat_is_live(q.matched_session_id)))
$$;

/* 門市（使用者 2026-12-26）：有設預設的用預設 → 沒設但打過的用最近打的 → 都沒有先列自由店 */
create or replace function public._lc_store(p_member uuid)
returns jsonb language sql stable security definer set search_path to 'public' as $$
  select jsonb_build_object('id', s.id, 'name', s.name, 'why', x.why)
    from (
      select m.home_store_id as id, '你的預設門市' as why, 1 as o from members m where m.id = p_member
      union all
      select * from (select t.store_id, '你最近打的門市', 2
                       from session_players sp join table_sessions ts on ts.id = sp.session_id join tables t on t.id = ts.table_id
                       join stores st on st.id = t.store_id and not st.is_virtual
                      where sp.member_id = p_member order by sp.joined_at desc limit 1) r
      union all
      select st.id, '目前顯示', 3 from stores st join members m on m.id = p_member and m.org_id = st.org_id where st.code = 'S01'
    ) x join stores s on s.id = x.id and s.is_active and s.deleted_at is null and not s.is_virtual
   order by x.o limit 1
$$;

-- 接下來可以選的開打時間（至少一小時後）；常打的鐘點有兩次以上才算數
create or replace function public._lc_times(p_member uuid, p_n int, p_usual_first boolean)
returns table (at timestamptz, usual boolean) language sql stable security definer set search_path to 'public' as $$
  with u as (select extract(hour from q.play_at at time zone 'Asia/Taipei')::int as h
               from match_queue_players qp join match_queues q on q.id = qp.queue_id
              where qp.member_id = p_member and qp.left_at is null and q.status = 'seated'
              group by 1 having count(*) >= 2 order by count(*) desc, 1 desc limit 1),
  c as (select ((now() at time zone 'Asia/Taipei')::date + d + make_interval(hours => h)) at time zone 'Asia/Taipei' as at,
               h = (select h from u) as usual
          from generate_series(0, 2) d,
               (select unnest(array[14, 18, 21, 23]) as h union select h from u) hh),
  k as (select c.at, coalesce(c.usual, false) as usual,
               row_number() over (partition by coalesce(c.usual, false) order by c.at) as n
          from c where c.at > now() + interval '1 hour'),
  p as (select k.at, k.usual, (p_usual_first and k.usual and k.n = 1) as top from k
         order by 3 desc, 1 limit p_n)
  select p.at, p.usual from p order by p.top desc, p.at
$$;

-- ── 卡片 ─────────────────────────────
-- 我的這一桌：還在等人／已成桌／進行中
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
                              _lc_t(concat_ws(' · ', q.game_type, q.flower, q.rounds), '{"size":"xs","color":"#8B8582"}'));

  if q.status <> 'waiting' then
    return _lc_flex(v_name || '，你的牌局成桌了！' || v_when,
      _lc_card(v_name || case when q.activated_at is not null then '，牌局進行中' else '，你的牌局成桌了！' end,
               v_when, coalesce(q.tbl || ' 桌', '到店後櫃檯帶位'),
               v_info || jsonb_build_array(_lc_t('同桌：' || coalesce(v_others, '—')),
                 _lc_t('請準時到店切勿遲到，本場所禁止賭博或任何非法行為。', '{"size":"xs","color":"#8B8582"}')),
               jsonb_build_array(_lc_btn('查看牌局詳情', _lc_uri('查看牌局詳情', 'https://liff.line.me/2011312117-Zuul0Ndo?tab=match')))));
  end if;

  v_quit := case when v_n = 1 and q.opened_by = p_member then '取消這桌' else '退出這桌' end;
  -- 邀朋友：打開 LINE 選好友，傳一段有這一桌連結的文字（連結跟 App 的邀請是同一條）
  select token into v_token from queue_invite_links where queue_id = p_queue and created_by = p_member;
  v_url := 'https://line.me/R/share?text=' || _url_encode('一起打麻將！' || v_when || ' 前開打' || E'\n' || q.store || ' · ' || q.stake
           || E'\n點這裡加入：\nhttps://liff.line.me/2011312117-Zuul0Ndo?q=' || v_token);
  return _lc_flex(v_name || '，還差 ' || (q.seats - v_n) || ' 位',
    _lc_card(coalesce(p_head, v_name || '，你的桌還在等人'), '還差 ' || (q.seats - v_n) || ' 位', null,
             jsonb_build_array(_lc_seats(p_queue), _lc_t(v_when || ' 前開打', '{"margin":"md","weight":"bold"}')) || v_info
               || jsonb_build_array(_lc_t('湊滿會用 LINE 通知你', '{"size":"xs","color":"#8B8582"}')),
             jsonb_build_array(
               jsonb_build_object('type', 'box', 'layout', 'horizontal', 'spacing', 'sm', 'contents',
                 case when v_token is null then '[]'::jsonb else jsonb_build_array(_lc_btn('邀朋友', _lc_uri('邀朋友', v_url))) end
                 || jsonb_build_array(_lc_btn('看目前人數', _lc_pb('看目前人數', 'up', jsonb_build_object('q', p_queue)), false))),
               jsonb_build_object('type', 'box', 'layout', 'vertical', 'paddingAll', '6px',
                 'action', _lc_pb(v_quit, 'lv', jsonb_build_object('q', p_queue)),
                 'contents', jsonb_build_array(_lc_t(v_quit, '{"size":"xs","color":"#8B8582","align":"center"}')))),
             to_char(now() at time zone 'Asia/Taipei', 'HH24:MI') || ' 的狀態'));   -- 送出去的卡片不會自己變
end $$;

-- 這家店正在等人的桌（清單跟 App 同一支：黑名單、還沒開放的都不會出現）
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
    select o, 1, jsonb_build_object('type', 'box', 'layout', 'horizontal', 'alignItems', 'center', 'contents', jsonb_build_array(
             jsonb_build_object('type', 'box', 'layout', 'vertical', 'flex', 1, 'contents', jsonb_build_array(
               _lc_t(_push_when_short((r ->> 'play_at')::timestamptz), '{"weight":"bold"}'),
               _lc_t(sl.label || ' · ' || (r ->> 'rounds')),
               -- 還沒有人報名的寫「開放報名」，不寫「還差 4 位」（使用者 2026-12-26）
               _lc_t(case when (r ->> 'player_count')::int = 0 then '開放報名'
                          else '還差 ' || ((r ->> 'seats')::int - (r ->> 'player_count')::int) || ' 位' end, '{"size":"xs","color":"#8B8582"}'))),
             jsonb_build_object('type', 'box', 'layout', 'vertical', 'width', '60px', 'cornerRadius', '17px', 'borderWidth', '1px',
               'borderColor', '#2E2B2C', 'paddingAll', '7px',
               'action', _lc_pb('報名', 'j', jsonb_build_object('q', r ->> 'id'), '報名 ' || _push_when_short((r ->> 'play_at')::timestamptz) || ' · ' || sl.label),
               'contents', jsonb_build_array(_lc_t('報名', '{"weight":"bold","align":"center"}')))))
      from jsonb_array_elements(v_rooms) with ordinality z(r, o) join stake_levels sl on sl.id = (r ->> 'stake_level_id')::uuid
     where o <= 5) y;
  if v_n > 5 then
    v_rows := v_rows || jsonb_build_array(_lc_t('還有 ' || (v_n - 5) || ' 桌，到 App 看', '{"size":"xs","color":"#8B8582"}'));
  end if;
  return _lc_flex(v_n || ' 桌在等人', _lc_card(v_name || '，選一桌報名', v_n || ' 桌在等人', v_sub, v_rows, v_foot));
end $$;

create or replace function public._lc_ask_stake(p_org uuid, p_pick jsonb, p_last text)
returns jsonb language sql stable security definer set search_path to 'public' as $$
  select _lc_ask('想打多少積分？', case when p_last is not null then '粉色是你上次打的' end,
    _lc_grid((select jsonb_agg(jsonb_build_object('t', s ->> 'label', 'action', _lc_pb(s ->> 'label', 'n', p_pick || jsonb_build_object('s', s ->> 'id'))) order by o)
                from jsonb_array_elements(list_stakes_tx(p_org, (p_pick ->> 'st')::uuid)) with ordinality x(s, o)), 3, p_last))
$$;

create or replace function public._lc_ask_time(p_member uuid, p_pick jsonb)
returns jsonb language sql stable security definer set search_path to 'public' as $$
  select _lc_ask('最晚幾點前開打？', null,
    _lc_grid((select jsonb_agg(jsonb_build_object('t', _push_when_short(at), 'action',
                       _lc_pb(_push_when_short(at), 'n', p_pick || jsonb_build_object('t', to_char(at at time zone 'Asia/Taipei', 'YYYYMMDDHH24MI')))) order by at)
                from _lc_times(p_member, 4, false)), 2)
    || jsonb_build_array(_lc_btn('選其他時間', jsonb_build_object('type', 'datetimepicker', 'label', '選其他時間', 'mode', 'datetime',
         'data', _lc_pb('x', 'n', p_pick - 't') ->> 'data',
         'initial', to_char((now() + interval '2 hours') at time zone 'Asia/Taipei', 'YYYY-MM-DD"T"HH24:00'),
         'min', to_char(now() at time zone 'Asia/Taipei', 'YYYY-MM-DD"T"HH24:MI'),
         'max', to_char((now() + interval '30 days') at time zone 'Asia/Taipei', 'YYYY-MM-DD"T"23:59')), false)))
$$;

-- ── 對話本體 ─────────────────────────────
/* p_line：LINE 簽名驗過的 userId；p_text：客人打的字（或 null）；p_data／p_dt：按鈕帶的資料、日期時間選單選到的
   回 { messages: [...], held: [...] }；messages 是空的 ＝ 不用回。
   held：這次在對話裡已經給成桌卡片 ⇒ 先壓下的成桌推播（省一則、不重複）；回覆失敗時 Edge Function 要叫 line_chat_release_tx 放回去 */
create or replace function public.line_chat_tx(p_line text, p_text text default null, p_data text default null, p_dt text default null)
returns jsonb language plpgsql volatile security definer set search_path to 'public' as $$
declare
  c_liff constant text := 'https://liff.line.me/2011312117-Zuul0Ndo';
  v_me uuid; v_org uuid; v_name text; v_hidden boolean;
  d jsonb := '{}'; a text; p jsonb; v_out jsonb := '[]'; v_held jsonb := '[]';
  q record; v_last record; v_st jsonb; v_stake text; v_store text; v_at timestamptz; v_q uuid; v_err text; v_res text; v_ids uuid[];
begin
  if coalesce(p_line, '') = '' then return jsonb_build_object('messages', v_out, 'held', v_held); end if;

  if p_data is not null then
    select coalesce(jsonb_object_agg(split_part(kv, '=', 1), split_part(kv, '=', 2)), '{}') into d
      from unnest(string_to_array(p_data, '&')) kv where kv like '%=%';
    if d ->> 'mq' is distinct from '1' then return jsonb_build_object('messages', v_out, 'held', v_held); end if;
    a := d ->> 'a';
  else
    a := case btrim(coalesce(p_text, '')) when '我要配桌' then 'home' when '自己開一桌' then 'new' end;
    if a is null then return jsonb_build_object('messages', v_out, 'held', v_held); end if;   -- 其他文字不回
  end if;

  select id, org_id, display_name, hidden_at is not null into v_me, v_org, v_name, v_hidden
    from members where line_user_id = p_line and deleted_at is null;

  -- 選單點擊統計（後台「App 使用分析」讀同一個事件）；一分鐘內同一個人不重算
  if a = 'home' then
    if v_me is null then
      insert into app_events (org_id, event, props)
      select o.id, 'menu_open', '{"item":"match","registered":false,"via":"chat"}' from orgs o order by o.created_at limit 1;
    elsif not exists (select 1 from app_events where member_id = v_me and event = 'menu_open' and props ->> 'item' = 'match'
                       and created_at > now() - interval '1 minute') then
      insert into app_events (org_id, member_id, event, props, is_test)
      select v_org, v_me, 'menu_open', '{"item":"match","registered":true,"via":"chat"}', m.is_test from members m where m.id = v_me;
    end if;
  end if;

  if v_me is null then
    return jsonb_build_object('held', v_held, 'messages', jsonb_build_array(_lc_flex('歡迎來到 MIGI，先註冊再配桌',
      _lc_card('歡迎來到 MIGI', '先註冊再配桌', null,
        jsonb_build_array(_lc_t('註冊後就能在這裡報名和開桌，湊滿會用 LINE 通知你。'),
                          _lc_t('第一次使用要先註冊，大約一分鐘。', '{"size":"xs","color":"#8B8582"}')),
        jsonb_build_array(_lc_btn('註冊', _lc_uri('註冊', c_liff || '?tab=match')))))));
  end if;
  if v_hidden then
    return jsonb_build_object('held', v_held, 'messages', jsonb_build_array(_lc_say('你的帳號目前是隱藏的，想恢復請洽門市。')));
  end if;

  /* 這個交易裡的身分＝LINE 驗過的這個人。用 app_metadata（跟 App 登入同一個位置）；migi_kind = member ⇒ 就算他也是店員，也只當客人 */
  perform set_config('request.jwt.claim', '', true);
  perform set_config('request.jwt.claims', jsonb_build_object('role', 'authenticated',
            'app_metadata', jsonb_build_object('line_user_id', p_line, 'migi_kind', 'member'))::text, true);
  perform pg_advisory_xact_lock(hashtext('line_chat:' || v_me));   -- 同一個人連點，一次處理一下

  -- 上一次打的那一桌：帶玩法、標上次的積分
  select mq.stake_level_id, mq.game_type, mq.flower, mq.rounds, sl.label into v_last
    from match_queue_players qp join match_queues mq on mq.id = qp.queue_id
    join stake_levels sl on sl.id = mq.stake_level_id and sl.is_active and sl.deleted_at is null
   where qp.member_id = v_me and qp.left_at is null and mq.status = 'seated' order by qp.joined_at desc limit 1;

  -- 目前的選擇：按鈕帶來的優先，沒帶的用上次的
  v_st := _lc_store(v_me);
  p := jsonb_strip_nulls(jsonb_build_object(
    'st', coalesce(d ->> 'st', v_st ->> 'id'), 's', d ->> 's',
    't', case when p_dt ~ '^\d{4}-\d\d-\d\d[Tt]\d\d:\d\d' then regexp_replace(left(p_dt, 16), '\D', '', 'g') else d ->> 't' end,
    'g', coalesce(d ->> 'g', case when v_last.game_type = '美麻' then '1' else '0' end),
    'f', coalesce(d ->> 'f', case when v_last.flower = '有花' then '1' else '0' end),
    'r', coalesce(d ->> 'r', left(v_last.rounds, 1), '2')));
  v_q := (d ->> 'q')::uuid;
  v_ids := _lc_my_queues(v_me);
  perform create_queue_invite_link_tx(x) from unnest(v_ids) x;   -- 從 App 報名的桌也要有「邀朋友」；已成桌的它自己會跳過

  if a in ('home', 'me') then
    if cardinality(v_ids) = 0 then
      v_out := jsonb_build_array(_lc_list(v_me));
    else
      -- 固定牌局和即時牌局可以各報一場 ⇒ 最多兩張；想看其他桌按快捷按鈕
      select jsonb_agg(_lc_mine(v_me, x) order by o) into v_out from unnest(v_ids[1:2]) with ordinality u(x, o);
      v_out := v_out || jsonb_build_array(_lc_say('想看其他牌局嗎？', jsonb_build_array(_lc_pb('看其他牌局', 'ls'))));
    end if;

  -- 看目前人數：回一張最新的（湊滿了就是成桌卡片）；舊卡片的那一桌已經沒了就說明
  elsif a = 'up' then
    v_out := case when v_q = any (v_ids) then jsonb_build_array(_lc_mine(v_me, v_q))
                  else jsonb_build_array(_lc_say('這一桌已經取消、過期，或你已經退出了。想打再按「我要配桌」。')) end;

  elsif a = 'ls' then
    v_out := jsonb_build_array(_lc_list(v_me));

  -- 報名：先問一次
  elsif a in ('j', 'jk') then
    select mq.*, s.name as store, sl.label as stake into q
      from match_queues mq join stores s on s.id = mq.store_id join stake_levels sl on sl.id = mq.stake_level_id
     where mq.id = v_q and mq.org_id = v_org;
    if v_q = any (v_ids) then
      v_out := jsonb_build_array(_lc_mine(v_me, v_q));
    elsif q.id is null or q.status <> 'waiting' or q.expires_at <= now() then
      v_out := jsonb_build_array(_lc_say('這一桌已經滿了或取消了，看看其他桌：'), _lc_list(v_me));
    elsif a = 'j' then
      v_out := jsonb_build_array(_lc_say(
        format(E'報名這一桌可以嗎？\n\n%s 前開打\n積分 %s\n%s\n%s', _push_when_short(q.play_at), q.stake,
               concat_ws(' · ', q.game_type, q.flower, q.rounds), q.store),
        jsonb_build_array(_lc_pb('確定報名', 'jk', jsonb_build_object('q', v_q)), _lc_pb('看其他桌', 'ls'))));
    else
      begin
        v_res := join_match_queue_tx(v_org, v_me, v_q, 'line_chat');
        perform create_queue_invite_link_tx(v_q);   -- 還在等人才會有；已成桌時它回 ok=false，不影響
        if v_res = 'matched' then
          with h as (update notification_deliveries nd set status = 'skipped', reason = 'chat_reply', updated_at = now()
                       from app_notifications n
                      where n.id = nd.notification_id and n.member_id = v_me and n.type = 'table_ok' and n.ref_id = v_q and nd.status = 'pending'
                      returning nd.id)
          select coalesce(jsonb_agg(id), '[]') into v_held from h;
        end if;
        perform log_app_event_tx(v_org, v_me, 'match_join', jsonb_build_object('via', 'chat', 'queue_id', v_q, 'store', q.store,
                  'stake', q.stake, 'status', v_res, 'is_recurring', q.source = 'recurring'));
        v_out := jsonb_build_array(_lc_mine(v_me, v_q, v_name || '，報名好了，開始等人'));
      exception when raise_exception then
        v_err := sqlerrm;
      end;
      if v_err like '%目前無法加入%' then
        v_out := jsonb_build_array(_lc_say('這一桌已經滿了或取消了，看看其他桌：'), _lc_list(v_me));
      elsif v_err is not null then
        v_out := jsonb_build_array(_lc_say(v_err || '。'))
              || coalesce((select jsonb_agg(_lc_mine(v_me, x) order by o) from unnest(v_ids[1:2]) with ordinality u(x, o)), '[]');
      end if;
    end if;

  -- 取消／退出：先問一次
  elsif a in ('lv', 'lk') then
    if not (v_q = any (v_ids)) or v_q is null then
      v_out := jsonb_build_array(_lc_say('你已經不在這一桌了。想打再按「我要配桌」。'));
    elsif (select status from match_queues where id = v_q) <> 'waiting' then
      v_out := jsonb_build_array(_lc_say('已經湊滿了，不能退出。有問題請聯絡門市。'), _lc_mine(v_me, v_q));
    elsif a = 'lv' then
      v_out := jsonb_build_array(_lc_say('確定不打這一桌了嗎？',
        jsonb_build_array(_lc_pb('確定', 'lk', jsonb_build_object('q', v_q)), _lc_pb('先不要', 'me'))));
    else
      begin
        v_res := leave_match_queue_tx(v_org, v_me, v_q, 'line_chat');
        v_out := jsonb_build_array(_lc_say(case when v_res = 'cancelled' then '好，這一桌取消了。' else '好，已經退出了。' end || '想打再按「我要配桌」。'));
      exception when raise_exception then
        v_out := jsonb_build_array(_lc_say(sqlerrm || '。有問題請聯絡門市。'));
      end;
    end if;

  -- 自己開一桌：打過的左右滑挑現成的，第一次的一題一題選
  elsif a = 'new' and v_last.label is not null then
    p := p || jsonb_build_object('s', v_last.stake_level_id);
    v_out := jsonb_build_array(_lc_say('照你平常打的排好了，選一桌：'), _lc_flex('照你平常打的排好了，選一桌',
      jsonb_build_object('type', 'carousel', 'contents',
        (select jsonb_agg(_lc_card(case when n = 1 and usual then '你常打的時間' when n = 1 then '最快的時間'
                                        when has_usual then '其他時間' when n = 2 then '晚一點' else '再晚一點' end,
                                   _push_when_short(at), v_last.label,
                    jsonb_build_array(_lc_t(v_st ->> 'name'), _lc_t(concat_ws(' · ', v_last.game_type, v_last.flower, v_last.rounds), '{"size":"xs","color":"#8B8582"}')),
                    jsonb_build_array(_lc_btn('開這一桌', _lc_pb('開這一桌', 'mk', p || jsonb_build_object('t', to_char(at at time zone 'Asia/Taipei', 'YYYYMMDDHH24MI')),
                      '開這一桌：' || _push_when_short(at) || ' · ' || v_last.label)))) order by n)
           from (select tt.at, tt.usual, row_number() over () as n, bool_or(tt.usual) over () as has_usual from _lc_times(v_me, 3, true) tt) z)
        || jsonb_build_array(_lc_card('都不合適？', '自己調整', '積分、時間、玩法',
             jsonb_build_array(_lc_t('一題一題選，'), _lc_t('大約按 4 下', '{"size":"xs","color":"#8B8582"}')),
             jsonb_build_array(_lc_btn('自己調整', _lc_pb('自己調整', 'xs', p - 's' - 't'))))))));

  elsif a in ('new', 'xs') then
    v_out := jsonb_build_array(_lc_ask_stake(v_org, p, v_last.label));
  elsif a = 'xt' then
    v_out := jsonb_build_array(_lc_ask_time(v_me, p));
  elsif a = 'xg' then
    v_out := jsonb_build_array(_lc_say('台麻還是美麻？', jsonb_build_array(_lc_pb('台麻', 'xf', p || '{"g":"0"}'), _lc_pb('美麻', 'xf', p || '{"g":"1"}'))));
  elsif a = 'xf' then
    v_out := jsonb_build_array(_lc_say('要不要花牌？', jsonb_build_array(_lc_pb('無花', 'xr', p || '{"f":"0"}'), _lc_pb('有花', 'xr', p || '{"f":"1"}'))));
  elsif a = 'xr' then
    v_out := jsonb_build_array(_lc_say('打幾將？', (select jsonb_agg(_lc_pb(i || ' 將', 'n', p || jsonb_build_object('r', i::text)) order by i) from generate_series(1, 3) i)));
  elsif a = 'xst' then
    v_out := jsonb_build_array(_lc_ask('想在哪一間店？', null,
      _lc_grid((select jsonb_agg(jsonb_build_object('t', s ->> 'name', 'action', _lc_pb(s ->> 'name', 'n', p || jsonb_build_object('st', s ->> 'id'))) order by o)
                  from jsonb_array_elements(list_stores_tx(v_org)) with ordinality x(s, o) where o <= 12), 1, (select name from stores where id = (p ->> 'st')::uuid))));

  -- 下一步：還缺什麼就問什麼，都有了就確認；mk ＝ 真的開桌
  elsif a in ('n', 'mk') then
    select label into v_stake from stake_levels where id = (p ->> 's')::uuid and org_id = v_org and is_active and deleted_at is null;
    select name into v_store from stores where id = (p ->> 'st')::uuid and org_id = v_org and is_active and deleted_at is null and not is_virtual;
    if p ->> 't' ~ '^\d{12}$' then v_at := to_timestamp(p ->> 't', 'YYYYMMDDHH24MI')::timestamp at time zone 'Asia/Taipei'; end if;
    if v_store is null then
      v_out := jsonb_build_array(_lc_list(v_me));
    elsif v_stake is null then
      v_out := jsonb_build_array(_lc_ask_stake(v_org, p - 's', v_last.label));
    elsif v_at is null then
      v_out := jsonb_build_array(_lc_ask_time(v_me, p));
    elsif v_at < now() - interval '5 minutes' then
      v_out := jsonb_build_array(_lc_say('這個時間已經過了，重新選一個吧。'), _lc_ask_time(v_me, p - 't'));
    elsif a = 'n' then
      v_out := jsonb_build_array(_lc_say(
        format(E'這樣開桌可以嗎？\n\n%s 前開打\n積分 %s\n%s · %s · %s 將\n%s', _push_when_short(v_at), v_stake,
               case p ->> 'g' when '1' then '美麻' else '台麻' end, case p ->> 'f' when '1' then '有花' else '無花' end, p ->> 'r', v_store),
        jsonb_build_array(_lc_pb('確定開桌', 'mk', p), _lc_pb('改時間', 'xt', p), _lc_pb('改積分', 'xs', p), _lc_pb('改玩法', 'xg', p), _lc_pb('改門市', 'xst', p))));
    else
      begin
        v_q := create_match_queue_tx(v_org, v_me, (p ->> 'st')::uuid, (p ->> 's')::uuid, v_at,
                 p_game_type := case p ->> 'g' when '1' then '美麻' else '台麻' end,
                 p_rounds := case when p ->> 'r' in ('1', '2', '3') then p ->> 'r' else '2' end || ' 將',
                 p_flower := case p ->> 'f' when '1' then '有花' else '無花' end);
        perform create_queue_invite_link_tx(v_q);
        perform log_app_event_tx(v_org, v_me, 'table_open', jsonb_build_object('via', 'chat', 'store', v_store, 'stake', v_stake));
        v_out := jsonb_build_array(_lc_mine(v_me, v_q, v_name || '，開好了，開始等人'));
      exception when raise_exception then
        v_out := jsonb_build_array(_lc_say(sqlerrm || '。'))
              || coalesce((select jsonb_agg(_lc_mine(v_me, x) order by o) from unnest(v_ids[1:2]) with ordinality u(x, o)), '[]');
      end;
    end if;
  end if;

  return jsonb_build_object('messages', v_out, 'held', v_held);
end $$;

-- 對話沒傳成功 ⇒ 把剛才壓下的成桌推播放回去，改由推播送
create or replace function public.line_chat_release_tx(p_ids jsonb)
returns void language plpgsql security definer set search_path to 'public' as $$
begin
  update notification_deliveries set status = 'pending', reason = null, next_try_at = now(), updated_at = now()
   where id in (select x::uuid from jsonb_array_elements_text(coalesce(p_ids, '[]')) x) and status = 'skipped' and reason = 'chat_reply';
  if found then perform _push_kick(); end if;
end $$;

-- ── 權限：全部只給 service_role（收 LINE id 當身分，前端一律叫不到）──
do $$
declare f regprocedure;
begin
  for f in select p.oid::regprocedure from pg_proc p where p.pronamespace = 'public'::regnamespace
              and (p.proname like '\_lc\_%' or p.proname in ('line_chat_tx', 'line_chat_release_tx')) loop
    execute format('revoke execute on function %s from public, anon, authenticated', f);
    execute format('grant execute on function %s to service_role', f);
  end loop;
end $$;

-- ── 驗證（單一 SELECT，只讀）──
select '① 函式都在（20 支、各一個版本）' as "項目",
       case when count(*) = 20 and count(distinct proname) = 20   /* _lc_ 18 支 ＋ line_chat_ 2 支 */ then '✅ ' else '🔴 ' end || count(*) || ' 支' as "結果"
  from pg_proc where pronamespace = 'public'::regnamespace and (proname like '\_lc\_%' or proname in ('line_chat_tx', 'line_chat_release_tx'))
union all
select '② 前端叫不到', case when count(*) = 0 then '✅ 0 支' else '🔴 ' || string_agg(proname, '、') end
  from pg_proc where pronamespace = 'public'::regnamespace and (proname like '\_lc\_%' or proname in ('line_chat_tx', 'line_chat_release_tx'))
   and (has_function_privilege('anon', oid, 'execute') or has_function_privilege('authenticated', oid, 'execute'))
union all
select '③ 回覆程式叫得到', case when has_function_privilege('service_role', 'public.line_chat_tx(text,text,text,text)', 'execute')
        and has_function_privilege('service_role', 'public.line_chat_release_tx(jsonb)', 'execute') then '✅' else '🔴' end
union all
select '④ 其他文字不回', case when jsonb_array_length(public.line_chat_tx('test-nobody', '你好') -> 'messages') = 0 then '✅' else '🔴' end
union all
select '⑤ App 原本的函式還叫得動', case when has_function_privilege('authenticated', 'public.join_match_queue_tx(uuid,uuid,uuid,text)', 'execute') then '✅' else '🔴' end;
