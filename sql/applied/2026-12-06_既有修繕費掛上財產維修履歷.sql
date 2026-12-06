/* ============================================================
   既有修繕費掛上財產維修履歷（2026-12-06）
   使用者：「你看一下我有那些跟維修有關的，把他套用正式流程」

   正式流程（admin_fin_asset_repair_tx）＝ 財產卡記一筆 kind='repair' 的履歷，
   修繕費那一筆掛在 entry_id 底下 ⇒ 每月費用登記那邊鎖住（金額、細項、刪除都要到資產清冊）。
   這份把匯入時就有的 9 筆修繕費補成同樣的形狀，名稱也照那支函式的寫法：「財產名稱維修：內容」。

   使用者拍板：
   · 辦公椅零件 ×2、椅子腳架 → 修的是麻將椅（S01-FF-001）；名稱改成麻將椅
     零件與腳架是同一種東西 ⇒ 三筆內容統一寫「更換腳架」，運費說明留在括號裡
   · 冰箱維修 → 就是商用冷凍櫃（S01-LV-007）
   · 店面本身的小修（地毯與電路開關、紗窗、玻璃、崁燈、水龍頭、馬桶蓋、排水管）不掛 —— 照大企業的做法，
     那是「地點」的維修不是某一項財產的；MIGI 還沒有按地點記維修的地方，先留在每月費用
   · 2026/04/20 水龍頭更換、製冰機管路疏通 —— 使用者說跟製冰機無關，不動
   · 工具與耗材（起子、延長線、燈泡、滅火器、窗簾…）不是維修，不動

   金額、日期、細項、所屬門市都不改，只補履歷與改名稱。廠商不知道 ⇒ 留空。
   可重複跑：那一筆修繕費已經掛在某筆履歷底下就跳過。
   ============================================================ */

with m(entry_id, asset_id, content) as (values
  ('415a1da9-d616-4e83-8e11-f0b56ad950b5'::uuid, '8a5a71b7-1368-4dd0-971b-fdaf49501f0b'::uuid, '送修'),                                  -- 2024/08/01 公務手機 5,500 → S01-LV-014
  ('f95b953d-f4dd-41a9-9ce7-1d5d081c548e',       'b0d9acb5-3c1f-4f1e-862f-83b4b682f0dc',       '送修'),                                  -- 2024/08/13 冷凍櫃 2,800 → S01-LV-007
  ('8d09b61c-0675-4e4a-9218-cf79daa8969c',       '69a7b729-3ab9-45ef-9b22-de04f05df63d',       '更換記憶卡 256GB'),                       -- 2024/10/19 599 → S01-LV-006
  ('b4251c4a-59b0-4e49-aea0-a5816755a02a',       '2eef0417-4c98-44d4-a24d-a242df31858d',       '送修'),                                  -- 2024/11/15 製冰機 1,000 → S01-LV-002
  ('1bdae556-a8cb-4c7b-8612-c2ab52d48c45',       '2eef0417-4c98-44d4-a24d-a242df31858d',       '更換零件'),                              -- 2025/04/07 製冰機 949 → S01-LV-002
  ('eeceaff5-bb9c-433e-a590-832ec73cf6f4',       'b0d9acb5-3c1f-4f1e-862f-83b4b682f0dc',       '送修'),                                  -- 2026/06/02 冰箱 2,500 → S01-LV-007
  ('5952f444-d6b6-4c6d-bf78-a1a3e1b8949f',       'b71e20c6-1a8d-495d-bc81-05feb7b18a37',       '更換腳架（腳架免費，只付運費 2,005）'),     -- 2026/03/31 → S01-FF-001
  ('3be3d815-1ec1-4f4e-93c7-3ad0647da37a',       'b71e20c6-1a8d-495d-bc81-05feb7b18a37',       '更換腳架（含運費、進口關稅 263）'),         -- 2026/06/29 7,238 → S01-FF-001
  ('d961038d-058e-4a71-a46e-c922ecc0e185',       'b71e20c6-1a8d-495d-bc81-05feb7b18a37',       '更換腳架')                               -- 2026/09/30 6,455 → S01-FF-001
),
todo as (
  select m.*, e.org_id, e.entry_date, e.amount, a.name
    from m
    join public.fin_entries e on e.id = m.entry_id and e.deleted_at is null
    join public.fin_assets  a on a.id = m.asset_id and a.deleted_at is null
   where not exists (select 1 from public.fin_asset_events v where v.entry_id = m.entry_id and v.deleted_at is null)
),
ev as (
  insert into public.fin_asset_events (org_id, asset_id, kind, event_date, content, amount, entry_id)
  select org_id, asset_id, 'repair', entry_date, content, amount, entry_id from todo
  returning entry_id
)
update public.fin_entries e
   set note = left(t.name || '維修：' || t.content, 200), updated_at = now()
  from todo t
 where e.id = t.entry_id and e.id in (select entry_id from ev);


-- ── 驗證（單一 SELECT）──
with m(entry_id) as (values
  ('415a1da9-d616-4e83-8e11-f0b56ad950b5'::uuid), ('f95b953d-f4dd-41a9-9ce7-1d5d081c548e'), ('8d09b61c-0675-4e4a-9218-cf79daa8969c'),
  ('b4251c4a-59b0-4e49-aea0-a5816755a02a'), ('1bdae556-a8cb-4c7b-8612-c2ab52d48c45'), ('eeceaff5-bb9c-433e-a590-832ec73cf6f4'),
  ('5952f444-d6b6-4c6d-bf78-a1a3e1b8949f'), ('3be3d815-1ec1-4f4e-93c7-3ad0647da37a'), ('d961038d-058e-4a71-a46e-c922ecc0e185'))
select
  case when (select count(*) from public.fin_asset_events v join m on m.entry_id = v.entry_id
              where v.kind = 'repair' and v.deleted_at is null) = 9
        and (select count(*) from public.fin_entries e join m on m.entry_id = e.id where e.note ~ '維修：') = 9
        and (select count(*) from public.fin_asset_events v join public.fin_entries e on e.id = v.entry_id
              where v.kind = 'repair' and v.deleted_at is null and v.amount = e.amount and v.event_date = e.entry_date) >= 9
       then '✅ 9 筆修繕費都掛上財產維修履歷，金額與日期一致，名稱改成「財產名稱維修：內容」'
       else '🔴 履歷 ' || (select count(*) from public.fin_asset_events v join m on m.entry_id = v.entry_id where v.kind = 'repair' and v.deleted_at is null)
            || '／9、名稱 ' || (select count(*) from public.fin_entries e join m on m.entry_id = e.id where e.note ~ '維修：') || '／9'
  end as "驗證";
