-- =====================================================================
--  2026년 중앙부처 세부사업 추경예산 → central_chugyeong (2026-12-19)
--
--  두 가지 원자료를 합칩니다. 금액 단위는 모두 백만원.
--
--  ① 예산(일반회계·특별회계) — 열린재정 '세출 세목 예산편성현황(추경포함)'
--     (chugyeong_central_semok, 2026-12-18 내려받음, 천원 → 백만원)
--     세목을 세부사업(소관·회계·계정·프로그램·단위사업·세부사업 코드 + 세부사업명)별로 합산한 값입니다.
--     (원자료에 코드는 같으나 이름이 다른 별개 사업이 8쌍 있어 이름도 묶음 기준에 포함합니다.)
--       본예산 · 추경정부안 · 추경(= 국회확정) · 국회증감(= 확정 - 정부안)
--     2026년 추경은 1차뿐입니다(원자료의 추경차수).
--
--  ② 기금 — 열린재정 자료에 기금이 없어 2027년 정부안 예산서(all_biz 2027)의
--     '전년본예산'·'전년추경' 열을 사용합니다(전년 = 2026). 2027 정부안 제출(2026.9) 이전 추경까지 반영.
--     2027 예산서는 2026 금액을 2027년 사업구조로 다시 적으므로 2026 세부사업(all_biz 2026)과 매칭합니다.
--       ㉠ 같은 소관 + 같은 이름(이름은 소문자 변환·'㎓'→'ghz' 치환 후 한글·영문·숫자만 남겨 비교,
--          소관명의 띄어쓰기도 무시) — 후보가 여럿이면 단위사업·프로그램·금액·회계가 같은 쪽 우선
--       ㉡ 같은 소관·단위사업에서 2026 예산 = 2027 예산서의 전년본예산(0 아님)인 쌍이 서로 유일 → '이름 변경 추정'
--       ㉢ 소관은 다르지만 이름이 같은 쌍이 서로 유일(금액이 같거나 이름 6자 이상) → '소관 이동 추정'
--     구조: '동일'          = 2026 예산 = 전년본예산 → 추경 = 전년추경
--           '2026 금액 없음' = 2026 행에 예산이 비어 있음 → 본예산·추경 모두 2027 예산서 값
--           '재구성'        = 둘이 다름 → 추경 = 2026 본예산 + (전년추경 - 전년본예산)  (증감이 있으면 '추정')
--     2026 세부사업과 매칭되지 않은 2027 기금 사업(통폐합 등)은 2027 사업명 그대로 한 행('2027 구조')으로 적재합니다.
--
--  ③ 기금 보완 — 열린재정 Open API 월별 집행현황(2026-10)에 예산액(추경 반영)이 있는 기금 사업은
--     그 값으로 추경을 채우거나 교체합니다(chugyeong_central_fund_exec). 2027 예산서와 매칭되지 않던
--     통폐합·폐지 사업(중기부 정책자금 등)과 '재구성' 추정값을 실제 값으로 대체합니다.
--
--  ④ 기금 본예산 정정 — central_sebu_budget(열린재정 총지출 TotalExpenditure5 2026 국회확정)과
--     매칭되는 기금 행의 본예산을 그 값으로 정정·보충하고, 추경 = 본예산 + 추경증감으로 재계산합니다.
--     행별 본예산 출처는 "본예산출처" 열. supabase/chugyeong_fund_bon_fix.sql
--
--  · 구분: '예산' | '기금'
--  · 출처: '열린재정(국회확정)' | '2027 예산서(전년추경)' | '2027 예산서(2027 구조)' | '열린재정(기금 월별집행 2026.10)'
--  · 추경_2027예산서: 예산 행은 같은 사업의 2027 예산서 전년추경(대조용, 범위가 같은 경우만),
--                    ③으로 바뀐 기금 행은 변경 전 2027 예산서 기준 값
--  · 중기지원목록: 2026 중앙부처 중소기업 지원사업 목록(biz)에 같은 소관·이름이 있는 사업
--  · 다시 실행할 수 있습니다(테이블을 새로 만들어 다시 채움). all_biz·all_biz_confirm·biz·chugyeong_central_semok·chugyeong_central_fund_exec 은 읽기만 합니다.
-- =====================================================================

-- 이 테이블에 의존하는 뷰(biz_chugyeong_central·biz_chugyeong_all)도 함께 삭제되므로,
-- 이 파일을 실행한 뒤에는 supabase/chugyeong_central_sebu.sql 을 이어서 실행합니다.
drop table if exists public.central_chugyeong cascade;
create table public.central_chugyeong (
  id               bigint generated always as identity primary key,
  year             integer not null,               -- 2026
  "구분"            text    not null,               -- 예산 | 기금
  "출처"            text    not null,
  "소관"            text,
  "회계"            text,
  "계정"            text,
  "프로그램"         text,
  "단위사업"         text,
  "세부사업명"       text,
  "세부사업코드"     text,                          -- 예산 행(열린재정)만
  "추경차수"         integer,
  "본예산"           numeric,                       -- 2026 본예산
  "추경정부안"       numeric,                       -- 예산 행만
  "추경"             numeric,                       -- 2026 추경 후 예산(국회확정). null = 자료 없음
  "추경증감"         numeric,                       -- 추경 - 본예산 (기금: 전년추경 - 전년본예산)
  "추경변경"         boolean,
  "국회증감"         numeric,                       -- 추경(확정) - 추경정부안, 예산 행만
  "추경_2027예산서"   numeric,
  "짝"               text,                          -- 기금 행: 같은 이름 | 이름 정규화 | 이름 변경 추정 | 소관 이동 추정 | 짝 없음
  "구조"             text,                          -- 기금 행: 동일 | 2026 금액 없음 | 재구성
  "비고"             text,
  "사업명_2027"      text,
  "중기지원목록"      boolean not null default false,
  allbiz_2026_id   bigint,
  allbiz_2027_id   bigint,
  loaded_at        timestamptz not null default now()
);
create index central_chugyeong_k on public.central_chugyeong (year, "소관", "세부사업명");

drop table if exists pg_temp._o, pg_temp._l, pg_temp._a, pg_temp._b, pg_temp._m;

-- 열린재정: 세부사업별 합계(최종 추경차수)
create temp table _o as
select row_number() over () oid, x.*,
       regexp_replace(x."소관", '[[:space:]]', '', 'g') sk,
       regexp_replace(replace(lower(x."세부사업명"), '㎓', 'ghz'), '[^0-9a-z가-힣]', '', 'g') nk,
       regexp_replace(replace(lower(coalesce(x."단위사업",'')), '㎓', 'ghz'), '[^0-9a-z가-힣]', '', 'g') uk
  from (select "소관명" "소관", "회계명" "회계", "계정", "프로그램명" "프로그램", "단위사업명" "단위사업",
               "세부사업코드", "세부사업명", max("추경차수") "추경차수",
               sum("본예산") / 1000.0 bon, sum("추경정부안") / 1000.0 gov, sum("추경국회확정") / 1000.0 cf
          from public.chugyeong_central_semok
         where "회계년도" = 2026
           and "추경차수" = (select max("추경차수") from public.chugyeong_central_semok where "회계년도" = 2026)
         group by "소관코드", "소관명", "회계코드", "회계명", "계정", "프로그램코드", "프로그램명",
                  "단위사업코드", "단위사업명", "세부사업코드", "세부사업명") x;

create temp table _a as          -- 2027 예산서 중 2026 금액이 있는 행
select id, "소관", "회계", "프로그램", "단위사업", "세부사업명", "전년본예산", "전년추경",
       regexp_replace("소관", '[[:space:]]', '', 'g') sk,
       regexp_replace(replace(lower("세부사업명"), '㎓', 'ghz'), '[^0-9a-z가-힣]', '', 'g') nk,
       regexp_replace(replace(lower(coalesce("단위사업",'')), '㎓', 'ghz'), '[^0-9a-z가-힣]', '', 'g') uk,
       regexp_replace(replace(lower(coalesce("프로그램",'')), '㎓', 'ghz'), '[^0-9a-z가-힣]', '', 'g') pk
  from public.all_biz
 where year = 2027 and ("전년본예산" is not null or "전년추경" is not null);

create temp table _b as          -- 2026 세부사업(all_biz)
select id, "소관", "회계", "프로그램", "단위사업", "세부사업명", "예산",
       regexp_replace("소관", '[[:space:]]', '', 'g') sk,
       regexp_replace(replace(lower("세부사업명"), '㎓', 'ghz'), '[^0-9a-z가-힣]', '', 'g') nk,
       regexp_replace(replace(lower(coalesce("단위사업",'')), '㎓', 'ghz'), '[^0-9a-z가-힣]', '', 'g') uk,
       regexp_replace(replace(lower(coalesce("프로그램",'')), '㎓', 'ghz'), '[^0-9a-z가-힣]', '', 'g') pk
  from public.all_biz
 where year = 2026;

create temp table _l (o bigint primary key, b bigint unique);   -- 열린재정 ↔ all_biz 2026
create temp table _m (a bigint primary key, b bigint unique, how text);  -- all_biz 2027 ↔ 2026

do $$
declare r record;
begin
  -- 열린재정 세부사업 ↔ all_biz 2026: 같은 소관·이름, 회계·단위사업·금액이 같은 쪽부터 1:1 매칭
  for r in
    select o.oid, b.id
      from _o o join _b b on b.sk = o.sk and b.nk = o.nk
     order by (o."회계" is not distinct from b."회계")::int * 4 + (o.uk = b.uk)::int * 2
              + (round(o.bon) = b."예산")::int desc, o.oid, b.id
  loop
    if not exists (select 1 from _l where _l.o = r.oid or _l.b = r.id) then
      insert into _l values (r.oid, r.id);
    end if;
  end loop;

  -- ㉠ 2027 예산서 ↔ 2026 세부사업: 이름 기준
  for r in
    select a.id a, b.id b,
           case when a."세부사업명" = b."세부사업명" then '같은 이름' else '이름 정규화' end how
      from _a a join _b b on b.sk = a.sk and b.nk = a.nk
     order by (a.uk = b.uk)::int * 4 + (a.pk = b.pk)::int * 2
              + (b."예산" is not distinct from a."전년본예산")::int
              + (a."회계" is not distinct from b."회계")::int desc,
              a.id, b.id
  loop
    if not exists (select 1 from _m where _m.a = r.a or _m.b = r.b) then
      insert into _m values (r.a, r.b, r.how);
    end if;
  end loop;
end $$;

-- ㉡ 이름 변경 추정
insert into _m
select a.id, b.id, '이름 변경 추정'
  from _a a join _b b
    on b.sk = a.sk and b.uk = a.uk and b."예산" = a."전년본예산" and a."전년본예산" <> 0
 where a.id not in (select _m.a from _m) and b.id not in (select _m.b from _m)
   and (select count(*) from _a a2 join _b b2 on b2.sk = a2.sk and b2.uk = a2.uk and b2."예산" = a2."전년본예산"
         where a2.id = a.id and b2.id not in (select _m.b from _m)) = 1
   and (select count(*) from _a a2 join _b b2 on b2.sk = a2.sk and b2.uk = a2.uk and b2."예산" = a2."전년본예산"
         where b2.id = b.id and a2.id not in (select _m.a from _m)) = 1;

-- ㉢ 소관 이동 추정
insert into _m
select a.id, b.id, '소관 이동 추정'
  from _a a join _b b on b.nk = a.nk and b.sk <> a.sk
 where a.id not in (select _m.a from _m) and b.id not in (select _m.b from _m)
   and (b."예산" = a."전년본예산" or char_length(a.nk) >= 6)
   and (select count(*) from _b b2 where b2.nk = a.nk and b2.sk <> a.sk and b2.id not in (select _m.b from _m)) = 1
   and (select count(*) from _a a2 where a2.nk = b.nk and a2.sk <> b.sk and a2.id not in (select _m.a from _m)) = 1;

-- ① 예산: 열린재정 세부사업 전체
insert into public.central_chugyeong
  (year, "구분", "출처", "소관", "회계", "계정", "프로그램", "단위사업", "세부사업명", "세부사업코드", "추경차수",
   "본예산", "추경정부안", "추경", "추경증감", "추경변경", "국회증감", "추경_2027예산서", "사업명_2027",
   allbiz_2026_id, allbiz_2027_id)
select 2026, '예산', '열린재정(국회확정)', o."소관", o."회계", o."계정", o."프로그램", o."단위사업", o."세부사업명",
       o."세부사업코드", o."추경차수",
       o.bon, o.gov, o.cf, o.cf - o.bon, o.cf <> o.bon, o.cf - o.gov,
       case when a."전년본예산" = round(o.bon) then a."전년추경" end,
       a."세부사업명", l.b, a.id
  from _o o
  left join _l l on l.o = o.oid
  left join _m m on m.b = l.b
  left join _a a on a.id = m.a;

-- ② 기금: 열린재정에 없는 2026 세부사업(기금 또는 회계 미기재) — 2027 예산서 값
insert into public.central_chugyeong
  (year, "구분", "출처", "소관", "회계", "프로그램", "단위사업", "세부사업명", "본예산", "추경", "추경증감", "추경변경",
   "짝", "구조", "비고", "사업명_2027", allbiz_2026_id, allbiz_2027_id)
select 2026, '기금', '2027 예산서(전년추경)', x."소관", x."회계", x."프로그램", x."단위사업", x."세부사업명",
       coalesce(x."예산", x.a_bon),
       case when x.a_id is null then null
            when x."구조" = '재구성' then x."예산" + x.d
            else x.a_cg end,
       x.d, x.d <> 0,
       coalesce(x.how, '짝 없음'), x."구조",
       case when x.a_id is null then '2027 예산서에 짝이 없어 추경 자료 없음'
            when x."구조" = '재구성' and x.d <> 0
            then '추정: 2026 본예산 + 2027 예산서의 추경증감(2027 사업 ''' || x.a_name || ''' 기준)' end,
       x.a_name, x.id, x.a_id
  from (select b.*, m.how, a.id a_id, a."세부사업명" a_name, a."전년본예산" a_bon, a."전년추경" a_cg,
               a."전년추경" - a."전년본예산" d,
               case when a.id is null then null
                    when b."예산" is null then '2026 금액 없음'
                    when b."예산" = a."전년본예산" then '동일' else '재구성' end "구조"
          from _b b
          left join _m m on m.b = b.id
          left join _a a on a.id = m.a
         where b.id not in (select _l.b from _l)
           and (b."회계" ~ '기금' or b."회계" is null)) x;

-- ② 기금: 2026 세부사업과 매칭되지 않은 2027 기금 사업(통폐합 등, 2027 사업명)
--    기금 여부 판단: 2027 국회확정(all_biz_confirm)의 회계명, 없으면 열린재정에 같은 소관·단위사업이 없는 경우
insert into public.central_chugyeong
  (year, "구분", "출처", "소관", "회계", "프로그램", "단위사업", "세부사업명", "본예산", "추경", "추경증감", "추경변경",
   "짝", "구조", "비고", "사업명_2027", allbiz_2027_id)
select 2026, '기금', '2027 예산서(2027 구조)', a."소관", coalesce(f."회계", a."회계"), a."프로그램", a."단위사업", a."세부사업명",
       a."전년본예산", a."전년추경", a."전년추경" - a."전년본예산", a."전년추경" <> a."전년본예산",
       '짝 없음', '재구성',
       '2026 세부사업과 짝 없음(통폐합·분리·신설 등). 이름은 2027 사업명, 금액은 2027 사업 범위',
       a."세부사업명", a.id
  from _a a
  left join lateral (select c."회계" from public.all_biz_confirm c where c."정부안id" = a.id limit 1) f on true
 where a.id not in (select _m.a from _m)
   and coalesce(f."회계" ~ '기금', not exists (select 1 from _o o where o.sk = a.sk and o.uk = a.uk));

-- ③ 기금 추경을 열린재정 월별 집행현황(2026-10) 예산액으로 채우거나 교체합니다.
--    2027 예산서와 매칭되지 않던 기금 사업(통폐합·폐지)과 '재구성' 추정값을 실제 값으로 대체합니다.
--    사전에 supabase/chugyeong_central_fund_exec.sql 을 실행해 두어야 합니다.
update public.central_chugyeong c
   set "추경_2027예산서" = c."추경",
       "본예산"   = coalesce(f."본예산_원" / 1e6, c."본예산"),
       "추경"     = f."예산액_원" / 1e6,
       "추경증감" = f."예산액_원" / 1e6 - coalesce(f."본예산_원" / 1e6, c."본예산"),
       "추경변경" = f."예산액_원" / 1e6 <> coalesce(f."본예산_원" / 1e6, c."본예산"),
       "출처"     = '열린재정(기금 월별집행 2026.10)',
       "비고"     = concat_ws(' / ', nullif(c."비고", ''),
                     '추경: 열린재정 월별 집행현황 2026-10 예산액(기금운용계획 변경 반영)')
  from public.chugyeong_central_fund_exec f
 where c."구분" = '기금' and c."출처" = '2027 예산서(전년추경)'
   and f.year = c.year and f."회계명" = c."회계"
   and regexp_replace(replace(lower(f."세부사업명"), '㎓', 'ghz'), '[^0-9a-z가-힣]', '', 'g')
     = regexp_replace(replace(lower(c."세부사업명"), '㎓', 'ghz'), '[^0-9a-z가-힣]', '', 'g');

-- 2026 중앙부처 중소기업 지원사업 목록(biz) 해당 여부 표시: 같은 소관 + 같은 이름(정규화)
update public.central_chugyeong c
   set "중기지원목록" = true
 where c."출처" <> '2027 예산서(2027 구조)'
   and exists (select 1 from public.biz z
                where z.year = 2026 and z.gubun = '중앙부처'
                  and regexp_replace(z."소관", '[[:space:]]', '', 'g') = regexp_replace(c."소관", '[[:space:]]', '', 'g')
                  and regexp_replace(replace(lower(z."세부사업명"), '㎓', 'ghz'), '[^0-9a-z가-힣]', '', 'g')
                    = regexp_replace(replace(lower(c."세부사업명"), '㎓', 'ghz'), '[^0-9a-z가-힣]', '', 'g'));

alter table public.central_chugyeong enable row level security;
create policy central_chugyeong_read on public.central_chugyeong for select to authenticated using (true);
revoke all on public.central_chugyeong from anon, authenticated;
grant select on public.central_chugyeong to authenticated;

comment on table public.central_chugyeong is
  '2026년 중앙부처 세부사업 추경예산(백만원). 예산: 열린재정 세목 예산편성현황(추경포함) 국회확정, 기금: 2027년 정부안 예산서 전년추경. supabase/central_chugyeong.sql';

drop table if exists pg_temp._o, pg_temp._l, pg_temp._a, pg_temp._b, pg_temp._m;
