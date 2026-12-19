-- ============================================================
-- YouTube Music Premium 改用途（2026-12-20 使用者：「用途是店內音樂與電視 YouTube 播放」）
-- 費用照舊記在自由店（店內用，不是總部）
-- ⚠ 同日已提醒使用者：YouTube Premium 條款限個人、非商業使用，店內對客人播放要另外取得公開演出授權
-- ============================================================

update public.subscriptions set purpose = '店內音樂與電視 YouTube 播放', updated_at = now()
 where name = 'YouTube Music Premium';

-- ── 驗證（單一 SELECT）──
select (select purpose = '店內音樂與電視 YouTube 播放' from subscriptions where name = 'YouTube Music Premium') as "① 用途改好了";
