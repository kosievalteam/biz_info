-- =====================================================================
--  2026년 중앙부처 세부사업 추경예산 → central_chugyeong (2026-12-18)
--
--  · 원자료: all_biz year=2027 (2027년 정부안 예산서)의 '전년본예산'·'전년추경' 열.
--    2027 예산서의 '전년도' = 2026년이므로 전년추경 = 2026년 추경 후 예산(백만원)입니다.
--    → 2027 정부안 제출(2026.9) 이전에 국회를 통과한 추경까지만 반영됩니다.
--  · 2027 예산서는 2027년 사업구조로 2026년 금액을 다시 적습니다(통폐합·분리·이름 변경).
--    그래서 2026 세부사업(all_biz year=2026)과 아래 순서로 짝을 짓습니다.
--      ① 같은 소관 + 같은 이름(대소문자·띄어쓰기·가운뎃점·괄호·빗금·쉼표·마침표·붙임표 무시)
--         — 같은 이름 후보가 여럿이면 단위사업·프로그램·금액·회계가 같은 쪽부터 한 쌍씩
--         (소관 이름의 띄어쓰기 차이도 무시: '국무조정실및국무총리비서실' = '국무조정실 및 국무총리비서실')
--      ② 이름은 다르지만 같은 소관·단위사업에서 2026 예산 = 2027 예산서의 전년본예산(0 아님)인
--         짝이 서로 하나뿐인 경우 → '이름 변경 추정'
--      ③ 소관은 다르지만 같은 이름인 짝이 서로 하나뿐(금액이 같거나 이름 6자 이상) → '소관 이동 추정'
--  · 행 종류(구분)
--      '2026 세부사업'    : 2026 세부사업 한 줄씩. 짝이 없으면 추경 = null(자료 없음)
--      '2027 구조 재작성' : 2027 예산서에 2026 금액이 있지만 2026 세부사업과 짝이 없는 사업
--                          (통폐합·분리 등. 이름은 2027 사업명)
--  · 추경증감 = 2027 예산서의 전년추경 - 전년본예산 (추경으로 바뀐 금액만. 통폐합 효과는 빠짐)
--  · 구조: '동일'          = 2026 예산 = 2027 예산서의 전년본예산 → 추경 = 2027 예산서의 전년추경
--          '2026 금액 없음' = 2026 행에 예산이 비어 있음(주로 기금) → 본예산·추경 모두 2027 예산서 값
--          '재구성'        = 둘이 다름(2027 구조로 다시 묶임) → 추경 = 2026 본예산 + 추경증감
--                            (추경증감이 0이 아니면 '추정' — 비고 참고)
--  · 본예산_2027기준·추경_2027기준: 2027 예산서에 적힌 그대로의 값(재구성 사업은 범위가 다름)
--  · 중기지원목록: 2026 중앙부처 중소기업 지원사업 목록(biz)에 같은 소관·이름이 있는 사업
--  · 다시 실행해도 됩니다(테이블을 새로 만들어 다시 채움). all_biz·biz 는 잠긴 테이블이라 읽기만 합니다.
-- =====================================================================

drop table if exists public.central_chugyeong;
create table public.central_chugyeong (
  id               bigint generated always as identity primary key,
  year             integer not null,               -- 추경 연도(2026)
  "구분"            text    not null,               -- '2026 세부사업' | '2027 구조 재작성'
  "소관"            text,
  "회계"            text,
  "프로그램"         text,
  "단위사업"         text,
  "세부사업명"       text,
  "본예산"           numeric,                       -- 2026 본예산(백만원)
  "추경"             numeric,                       -- 2026 추경 후 예산(백만원), null = 자료 없음
  "추경증감"         numeric,                       -- 추경으로 바뀐 금액(백만원)
  "추경변경"         boolean,                       -- 추경에서 금액이 바뀌었는지
  "본예산_2027기준"   numeric,                       -- 2027 예산서의 전년본예산
  "추경_2027기준"     numeric,                       -- 2027 예산서의 전년추경
  "짝"               text,                          -- 같은 이름 | 이름 정규화 | 이름 변경 추정 | 소관 이동 추정 | 짝 없음
  "구조"             text,                          -- 동일 | 2026 금액 없음 | 재구성
  "비고"             text,
  "사업명_2027"      text,                          -- 짝지은 2027 세부사업명
  "중기지원목록"      boolean not null default false,
  allbiz_2026_id   bigint,
  allbiz_2027_id   bigint,
  "출처"             text not null default '2027년 정부안 예산서 전년도 추경 열(all_biz 2027)',
  loaded_at        timestamptz not null default now()
);

create index central_chugyeong_k on public.central_chugyeong (year, "소관", "세부사업명");

drop table if exists pg_temp._a, pg_temp._b, pg_temp._m;

create temp table _a as          -- 2027 예산서 중 2026 금액이 있는 행
select id, "소관", "회계", "프로그램", "단위사업", "세부사업명", "전년본예산", "전년추경",
       regexp_replace("소관", '[[:space:]]', '', 'g') sk,
       regexp_replace(lower("세부사업명"), '[[:space:]·ㆍ()\[\]/,.-]', '', 'g') nk,
       regexp_replace(lower(coalesce("단위사업",'')), '[[:space:]·ㆍ()\[\]/,.-]', '', 'g') uk,
       regexp_replace(lower(coalesce("프로그램",'')), '[[:space:]·ㆍ()\[\]/,.-]', '', 'g') pk
  from public.all_biz
 where year = 2027 and ("전년본예산" is not null or "전년추경" is not null);

create temp table _b as          -- 2026 세부사업
select id, "소관", "회계", "프로그램", "단위사업", "세부사업명", "예산",
       regexp_replace("소관", '[[:space:]]', '', 'g') sk,
       regexp_replace(lower("세부사업명"), '[[:space:]·ㆍ()\[\]/,.-]', '', 'g') nk,
       regexp_replace(lower(coalesce("단위사업",'')), '[[:space:]·ㆍ()\[\]/,.-]', '', 'g') uk,
       regexp_replace(lower(coalesce("프로그램",'')), '[[:space:]·ㆍ()\[\]/,.-]', '', 'g') pk
  from public.all_biz
 where year = 2026;

create temp table _m (a bigint primary key, b bigint unique, how text);

-- ① 이름 짝: 점수 높은 순으로 한 쌍씩 확정(양쪽 모두 아직 안 쓰인 것만)
do $$
declare r record;
begin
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

-- ② 이름 변경 추정: 같은 소관·단위사업, 2026 예산 = 전년본예산(0 아님), 서로 하나뿐
insert into _m
select a.id, b.id, '이름 변경 추정'
  from _a a join _b b
    on b.sk = a.sk and b.uk = a.uk and b."예산" = a."전년본예산" and a."전년본예산" <> 0
 where a.id not in (select _m.a from _m) and b.id not in (select _m.b from _m)
   and (select count(*) from _a a2 join _b b2 on b2.sk = a2.sk and b2.uk = a2.uk and b2."예산" = a2."전년본예산"
         where a2.id = a.id and b2.id not in (select _m.b from _m)) = 1
   and (select count(*) from _a a2 join _b b2 on b2.sk = a2.sk and b2.uk = a2.uk and b2."예산" = a2."전년본예산"
         where b2.id = b.id and a2.id not in (select _m.a from _m)) = 1;

-- ③ 소관 이동 추정: 소관은 다르지만 이름(정규화)이 같은 짝이 서로 하나뿐
--    (2027년에 다른 부처·기금으로 옮겨진 사업. 흔한 이름의 오짝을 막으려 금액이 같거나 이름이 6자 이상)
insert into _m
select a.id, b.id, '소관 이동 추정'
  from _a a join _b b on b.nk = a.nk and b.sk <> a.sk
 where a.id not in (select _m.a from _m) and b.id not in (select _m.b from _m)
   and (b."예산" = a."전년본예산" or char_length(a.nk) >= 6)
   and (select count(*) from _b b2 where b2.nk = a.nk and b2.sk <> a.sk and b2.id not in (select _m.b from _m)) = 1
   and (select count(*) from _a a2 where a2.nk = b.nk and a2.sk <> b.sk and a2.id not in (select _m.a from _m)) = 1;

-- 2026 세부사업 전체(짝이 있으면 추경 값)
insert into public.central_chugyeong
  (year, "구분", "소관", "회계", "프로그램", "단위사업", "세부사업명", "본예산", "추경", "추경증감", "추경변경",
   "본예산_2027기준", "추경_2027기준", "짝", "구조", "비고", "사업명_2027", allbiz_2026_id, allbiz_2027_id)
select 2026, '2026 세부사업', x."소관", x."회계", x."프로그램", x."단위사업", x."세부사업명",
       coalesce(x."예산", x.a_bon),
       case when x.a_id is null then null
            when x."구조" = '재구성' then x."예산" + x.d
            else x.a_cg end,
       x.d, x.d <> 0, x.a_bon, x.a_cg,
       coalesce(x.how, '짝 없음'), x."구조",
       case when x."구조" = '재구성' and x.d <> 0
            then '추정: 2026 본예산 + 2027 예산서의 추경증감(2027 사업 ''' || x.a_name || ''' 기준)' end,
       x.a_name, x.id, x.a_id
  from (select b.*, m.how, a.id a_id, a."세부사업명" a_name, a."전년본예산" a_bon, a."전년추경" a_cg,
               a."전년추경" - a."전년본예산" d,
               case when a.id is null then null
                    when b."예산" is null then '2026 금액 없음'
                    when b."예산" = a."전년본예산" then '동일' else '재구성' end "구조"
          from _b b
          left join _m m on m.b = b.id
          left join _a a on a.id = m.a) x;

-- 2027 예산서에만 있는 2026 금액(2027 구조로 다시 묶인 사업)
insert into public.central_chugyeong
  (year, "구분", "소관", "회계", "프로그램", "단위사업", "세부사업명", "본예산", "추경", "추경증감", "추경변경",
   "본예산_2027기준", "추경_2027기준", "짝", "구조", "비고", "사업명_2027", allbiz_2026_id, allbiz_2027_id)
select 2026, '2027 구조 재작성', a."소관", a."회계", a."프로그램", a."단위사업", a."세부사업명",
       a."전년본예산", a."전년추경", a."전년추경" - a."전년본예산", a."전년추경" <> a."전년본예산",
       a."전년본예산", a."전년추경", '짝 없음', '재구성',
       '2026 세부사업과 짝 없음(통폐합·분리·신설 등). 이름은 2027 사업명', a."세부사업명", null, a.id
  from _a a
 where a.id not in (select _m.a from _m);

-- 2026 중앙부처 중소기업 지원사업 목록(biz) 표시: 같은 소관 + 같은 이름(정규화)
update public.central_chugyeong c
   set "중기지원목록" = true
 where c."구분" = '2026 세부사업'
   and exists (select 1 from public.biz z
                where z.year = 2026 and z.gubun = '중앙부처'
                  and regexp_replace(z."소관", '[[:space:]]', '', 'g') = regexp_replace(c."소관", '[[:space:]]', '', 'g')
                  and regexp_replace(lower(z."세부사업명"), '[[:space:]·ㆍ()\[\]/,.-]', '', 'g')
                    = regexp_replace(lower(c."세부사업명"), '[[:space:]·ㆍ()\[\]/,.-]', '', 'g'));

alter table public.central_chugyeong enable row level security;
create policy central_chugyeong_read on public.central_chugyeong for select to authenticated using (true);
revoke all on public.central_chugyeong from anon, authenticated;
grant select on public.central_chugyeong to authenticated;

comment on table public.central_chugyeong is
  '2026년 중앙부처 세부사업 추경예산(백만원). 원자료: 2027년 정부안 예산서 전년도 추경 열(all_biz 2027). supabase/central_chugyeong.sql';

drop table if exists pg_temp._a, pg_temp._b, pg_temp._m;
