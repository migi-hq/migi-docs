/* 2026-12-25 兩件小事（使用者）
   ① 合約名稱：MAYU 加盟約 → MAYU 加盟契約（「直接改」）。自動記的費用照舊叫「2026年12月加盟月費」
   ② 付款對象補地址（「查一下我的供應商，直接連 Google 地圖」）：在 Google 地圖逐家查到、名稱對得上的 15 家，加上使用者確認過的 3 家（氣球熊派對、吉安工程、DADO）。
      ③「氣球雄派對」是打錯字，改成「氣球熊派對」；吉安工程補上公司全名（使用者確認）
      「名稱＋地址」的連結逐家打開確認過會落在那一家；連鎖店要看是哪一間分店的先不填，等使用者說。
   只填原本空著的地址，不會蓋掉已經填好的；可以重複跑。 */

update public.contracts
   set name = 'MAYU 加盟契約', updated_at = now()
 where id = '1af4471b-1c6a-4634-8d52-963f803e30c6'
   and name in ('MAYU 加盟約', 'MAYU 加盟合約');

update public.inv_suppliers
   set name = '氣球熊派對', updated_at = now()
 where id = '030445a2-6d4c-4a02-9f8a-ade7121c6625' and name = '氣球雄派對';

update public.inv_suppliers
   set full_name = '吉安工程顧問有限公司', updated_at = now()
 where id = 'c211a5d4-fb9e-4799-824f-bdb0388eb245' and coalesce(btrim(full_name), '') = '';

update public.inv_suppliers s
   set address = v.addr, updated_at = now()
  from (values
    ('MAYU 總部',         '802 高雄市苓雅區大順三路168號B1'),
    ('志成免洗餐具',       '814 高雄市仁武區八德二路43-8號'),
    ('健大鎖印行',         '813 高雄市左營區自由三路554號'),
    ('健豪',              '813 高雄市左營區民族一路663號'),
    ('友利水餃',           '802 高雄市苓雅區廣州二街123巷1弄10號'),
    ('馬芬厚片',           '814 高雄市仁武區名山二街17號'),
    ('冰友冷凍',           '814 高雄市仁武區澄合二街35-1號'),
    ('多點影像',           '803 高雄市鹽埕區莒光街66號'),
    ('新世膜',            '408 台中市南屯區永春路42-31號'),
    ('晴宏影印',           '813 高雄市左營區民族一路979號'),
    ('林木吟記帳事務所',    '800 高雄市新興區七賢一路216號13樓'),
    ('示成手機醫院',       '813 高雄市左營區自由二路459號'),
    ('莉豐電器工程行',     '812 高雄市小港區桂仁街10號'),
    ('言午設計',           '814 高雄市仁武區八德西路1118號'),
    ('鼓山美術聯合事務所',  '804 高雄市鼓山區美術東六街119號'),
    ('氣球熊派對',         '813 高雄市左營區富國路407號'),
    ('吉安工程',           '807 高雄市三民區哈爾濱街127巷16號'),
    ('DADO',              '807 高雄市三民區建興路466號3樓')
  ) as v(name, addr)
 where s.name = v.name
   and s.org_id = '11111111-1111-1111-1111-111111111111'
   and coalesce(btrim(s.address), '') = '';

select '① 合約名稱' as "項目",
       case when exists (select 1 from public.contracts where id = '1af4471b-1c6a-4634-8d52-963f803e30c6' and name = 'MAYU 加盟契約')
            then '✅ 已改成「MAYU 加盟契約」' else '🔴 沒有改到' end as "結果"
union all
select '② 有地址的付款對象',
       (select case when count(*) = 22 then '✅ ' else '🔴 ' end || count(*) || ' 家（原本 4 家 ＋ 這次 18 家 ＝ 22）'
          from public.inv_suppliers where org_id = '11111111-1111-1111-1111-111111111111' and coalesce(btrim(address), '') <> '')
union all
select '③ 原本填好的沒有被蓋掉',
       (select case when count(*) = 4 then '✅ 4 家都還是原本的' else '🔴 只剩 ' || count(*) || ' 家' end
          from public.inv_suppliers
         where (name = '合懋' and address = '813高雄市左營區福山里自由四路239號')
            or (name = '太古可口可樂' and address = '新北市板橋區漢生東路337號2樓')
            or (name = '宵賈宵旺' and address = '高雄市楠梓區軍校路896號')
            or (name = '自由黃昏市場尚青' and address = '813 高雄市左營區自由三路261號攤位F57-1'))
union all
select '④ 氣球熊派對、吉安工程全名',
       (select case when count(*) = 2 then '✅ 都改好了' else '🔴 只改到 ' || count(*) || ' 家' end
          from public.inv_suppliers
         where name = '氣球熊派對' or full_name = '吉安工程顧問有限公司');
