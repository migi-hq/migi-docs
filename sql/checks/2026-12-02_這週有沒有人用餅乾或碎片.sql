/* ============================================================
   2026-12-02 · 這週有沒有人用小熊餅乾或碎片（粉色寶石）
   唯讀，不寫任何東西。
   兩本帳都是「拿到記正的、花掉或收回記負的」⇒ 數量 < 0 的就是用掉的。
   碎片的 hand_undo 是「那一局被撤銷收回」，不是客人花的，另外標出來。
   範圍：近 7 天（台北時間）。
   ============================================================ */
select
  x.帳本,
  coalesce(m.display_name, '（找不到會員）')                       as 會員,
  m.is_test                                                       as 測試帳號,
  x.原因,
  x.種類,
  x.數量,
  to_char(x.created_at at time zone 'Asia/Taipei', 'MM-DD HH24:MI') as 時間
from (
  select '小熊餅乾' as 帳本, member_id, reason as 原因, kind as 種類, qty as 數量, created_at
    from public.snack_grants
   where qty < 0 and created_at >= now() - interval '7 days'
  union all
  select case when reason = 'hand_undo' then '碎片（撤銷收回，不是花掉）' else '碎片' end,
         member_id, reason, null, qty, created_at
    from public.shard_grants
   where qty < 0 and created_at >= now() - interval '7 days'
) x
left join public.members m on m.id = x.member_id
order by x.created_at desc;
