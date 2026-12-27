-- 2026 중앙부처 기금 본예산 정정 (central_chugyeong)
-- 기준: central_sebu_budget (열린재정 Open API TotalExpenditure5, 세부사업 예산편성현황(총지출) 2026 국회확정, 천원 → 백만원)
--
-- 매칭 기준(이름 정규화: 공백·기호 제거, 소문자, ㎓→ghz)
--   ① 소관 + 기금명 + 세부사업명
--   ② 기금명 + 세부사업명 (총지출 측에 1건뿐인 경우) — 2026 총지출의 소관(기획재정부 등)과
--      DB의 소관(재정경제부·기후에너지환경부 등 2027 조직)이 다른 경우
-- 정정 대상('2027 예산서(2027 구조)' 행은 2027 사업 범위이므로 제외)
--   fix  : 동일 매칭 내 본예산이 있는 행이 1건뿐 → 본예산을 총지출 값으로 수정
--   fill : 매칭 내 행이 1건이고 본예산이 비어 있음 → 본예산 입력(추경 자료가 없으면 추경은 빈칸 유지)
--   (매칭 내 본예산이 있는 행이 여러 건이면 합계가 일치하면 유지, 불일치하면 수정하지 않음)
-- 추경이 있는 행: 추경 = 새 본예산 + 추경증감(2027 예산서의 전년추경 - 전년본예산), 변경 전 추경은 추경_2027예산서에 보관
-- 본예산출처 열 추가: 행별 본예산 출처 기록

alter table public.central_chugyeong add column if not exists "본예산출처" text;

create temp table _fix as
with b0 as (
  select regexp_replace(소관명,'\s','','g') sk, regexp_replace(lower(회계명),'[^0-9a-z가-힣]','','g') fk,
         regexp_replace(replace(lower(세부사업명),'㎓','ghz'),'[^0-9a-z가-힣]','','g') nk, sum(국회확정) / 1000.0 bon
    from central_sebu_budget where 회계연도 = 2026 and 예산기금 = '기금' group by 1, 2, 3),
b1 as (select fk, nk, min(sk) sk, sum(bon) bon from b0 group by 1, 2 having count(*) = 1),
c as (select id, 출처, 본예산, 추경, 추경증감,
             regexp_replace(소관,'\s','','g') sk, regexp_replace(lower(coalesce(회계,'')),'[^0-9a-z가-힣]','','g') fk,
             regexp_replace(replace(lower(세부사업명),'㎓','ghz'),'[^0-9a-z가-힣]','','g') nk
        from central_chugyeong where year = 2026 and 구분 = '기금' and 출처 <> '2027 예산서(2027 구조)'),
m as (select c.*, coalesce(x.sk, y.sk) bsk, coalesce(x.bon, y.bon) bon, case when x.nk is not null then '소관·기금·사업명' else '기금·사업명' end how
        from c left join b0 x on x.sk = c.sk and x.fk = c.fk and x.nk = c.nk
               left join b1 y on x.nk is null and y.fk = c.fk and y.nk = c.nk
       where coalesce(x.nk, y.nk) is not null),
g as (select bsk, fk, nk, count(*) nc, count(본예산) nv, sum(본예산) s from m group by 1, 2, 3)
select m.id, m.출처, m.how, m.본예산 old_bon, round(m.bon, 3) new_bon, m.추경 old_cg,
       case when m.추경 is null then null else round(m.bon, 3) + coalesce(m.추경증감, 0) end new_cg,
       case when g.nv = 1 and m.본예산 is not null then 'fix'
            when g.nv = 0 and g.nc = 1 then 'fill'
            when g.nv > 1 and abs(g.s - m.bon) < 1 then 'split_ok'
            when m.본예산 is null and g.nv >= 1 then 'dup_null'
            else 'ambiguous' end act
  from m join g using (bsk, fk, nk);

update public.central_chugyeong c
   set "추경_2027예산서" = case when c."추경" is not null and abs(c."본예산" - p.new_bon) >= 0.5
                               then coalesce(c."추경_2027예산서", c."추경") else c."추경_2027예산서" end,
       "추경"     = case when c."추경" is not null and abs(c."본예산" - p.new_bon) >= 0.5 then p.new_cg else c."추경" end,
       "비고"     = case when c."본예산" is null or abs(c."본예산" - p.new_bon) >= 0.5
                         then concat_ws(' / ', c."비고", '본예산 정정: ' || coalesce(c."본예산"::text, '없음') || ' → ' || p.new_bon
                                        || ' (열린재정 총지출 국회확정)'
                                        || case when c."추경" is not null then ', 추경 = 본예산 + 추경증감' else '' end)
                         else c."비고" end,
       "본예산"   = case when c."본예산" is null or abs(c."본예산" - p.new_bon) >= 0.5 then p.new_bon else c."본예산" end,
       "본예산출처" = '열린재정 총지출(TotalExpenditure5)'
  from _fix p
 where c.id = p.id and p.act in ('fix', 'fill');

update public.central_chugyeong c set "본예산출처" = '열린재정 총지출(TotalExpenditure5)'
  from _fix p where c.id = p.id and p.act = 'split_ok';

update public.central_chugyeong set "본예산출처" = case
         when "구분" = '예산' then '열린재정(예산편성현황 추경포함)'
         when "출처" = '열린재정(기금 월별집행 2026.10)' then '열린재정(기금 월별집행 2026.10)'
         when "본예산" is not null then '2027 예산서(전년본예산)' end
 where year = 2026 and "본예산출처" is null;

comment on column public.central_chugyeong."본예산출처" is
  '본예산 출처: 열린재정(예산편성현황 추경포함) | 열린재정 총지출(TotalExpenditure5) | 열린재정(기금 월별집행 2026.10) | 2027 예산서(전년본예산). supabase/chugyeong_fund_bon_fix.sql';
drop table _fix;
