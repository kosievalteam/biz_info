-- =====================================================================
--  전부처 재정사업: 2027년 국회확정 예산 (2026-12-17)
--
--  · 원자료: 재정사업 설명자료(분류별검색) 내려받기 파일, 2027 회계연도 '국회확정' 9,924건(백만원).
--    사업설명서(국회확정본)는 아직 수집하지 않아 사업명·예산만 적재했습니다.
--  · all_biz 의 2027년 행(정부안 8,728건)은 잠겨 있어(data_lock) 수정하지 않고,
--    새 테이블 all_biz_confirm 에 적재해 뷰 all_biz_v 에서 정부안(all_biz)과 국회확정을 **함께** 보여 줍니다:
--      - 국회확정 행(예산구분='국회확정')은 이름이 일치하는 정부안 행(정부안id)의 사업설명서·전전년 결산·
--        전년 본예산·전년 추경을 가져옵니다. 예산 증감액은 국회확정 예산 − 전년 본예산으로 재계산합니다.
--        정부안 예산은 '정부안예산' 열에 함께 표시합니다.
--      - 정부안 행(all_biz 2027년, 예산구분='정부안')은 그대로 둡니다.
--  · 정부안id 매칭(아래 3번): 같은 소관 안에서 세부사업명의 띄어쓰기·가운뎃점·괄호 등을 제거해 비교하고,
--    일치하지 않으면 '(정보화)'·'(총액)'·'(R&D)'·'-총액' 접미어까지 제거해 비교합니다. 후보가 여럿이면 세부사업명이 그대로 같은 쪽,
--    단위사업·프로그램·회계가 같은 쪽을 우선합니다. 결과: 9,924건 중 7,610건 매칭(예산 1,307조/2,053조).
--    매칭되지 않은 행(국방부·국가정보원 등 정부안 자료에 없던 소관, 기본경비 세목 등)은 사업설명서 없이 표시됩니다.
--  · 적재는 일회용 RPC(토큰 검사)로 수행한 뒤 즉시 삭제했습니다. 재적재 시에도 같은 방식을 쓰거나 SQL Editor 에서 적재합니다.
--  · 다시 실행할 수 있습니다(1·2·4번은 create or replace / if not exists, 3번은 정부안id 를 다시 계산).
-- =====================================================================

-- 1. 국회확정 예산 테이블
create table if not exists public.all_biz_confirm (
  id          bigserial primary key,
  year        integer not null,
  "소관"       text,
  "회계"       text,
  "분야"       text,
  "부문"       text,
  "프로그램"   text,
  "단위사업"   text,
  "세부사업명" text,
  "확정구분"   text,
  "예산"       numeric,              -- 백만원
  "정부안id"   bigint,               -- 매칭된 all_biz(정부안) 행
  "원자료"     text,
  loaded_at   timestamptz not null default now()
);
create index if not exists all_biz_confirm_year on public.all_biz_confirm(year);
alter table public.all_biz_confirm enable row level security;
revoke all on public.all_biz_confirm from anon, authenticated;
grant select on public.all_biz_confirm to authenticated;
drop policy if exists "로그인 읽기" on public.all_biz_confirm;
create policy "로그인 읽기" on public.all_biz_confirm for select to authenticated using (true);

-- 2. (적재) 9,924건 — 일회용 RPC 로 적재했으며, 적재문은 이 파일에 포함하지 않습니다.

-- 3. 정부안 매칭
with n as (select '[[:space:]·ㆍ･()\[\]/,.\-]' re),
c as (select c.id, c.year, c."소관", c."회계", c."프로그램",
        regexp_replace(c."세부사업명",(select re from n),'','g') nk,
        regexp_replace(regexp_replace(c."세부사업명",'\((정보화|총액|R&D)\)|-총액','','g'),(select re from n),'','g') nk2,
        regexp_replace(c."단위사업",(select re from n),'','g') uk
      from public.all_biz_confirm c),
p as (select p.id, p.year, p."소관", p."회계", p."프로그램",
        regexp_replace(p."세부사업명",(select re from n),'','g') nk,
        regexp_replace(regexp_replace(p."세부사업명",'\((정보화|총액|R&D)\)|-총액','','g'),(select re from n),'','g') nk2,
        regexp_replace(p."단위사업",(select re from n),'','g') uk
      from public.all_biz p where p.year in (select distinct year from public.all_biz_confirm)),
m as (
  select distinct on (c.id) c.id cid, p.id pid
    from c join p on p.year = c.year and p."소관" = c."소관" and (p.nk = c.nk or p.nk2 = c.nk2)
   order by c.id, (p.nk = c.nk) desc, (p.uk = c.uk) desc, (p."프로그램" is not distinct from c."프로그램") desc,
            (p."회계" is not distinct from c."회계") desc, p.id)
update public.all_biz_confirm t set "정부안id" = m.pid from m where t.id = m.cid;

-- 4. 전부처 탭이 조회하는 뷰와 검색·필터 함수
--    정부안과 국회확정을 **함께** 둡니다(2026-12-17 사용자 결정). 2027년은 두 단계가 모두 있으므로
--    화면의 '예산 단계' 필터(기본: 국회확정)로 선택하게 하여 합계가 중복 집계되지 않게 합니다.
--    예산구분: all_biz 의 2027년 이후 행 = '정부안', all_biz_confirm 행 = '국회확정',
--    그 외(2023~2026) = null — 단계 필터와 관계없이 항상 표시됩니다.
create or replace view public.all_biz_v
with (security_invoker = true) as
select b.id, b.year, b."소관", b."회계", b."분야", b."부문", b."프로그램", b."단위사업", b."세부사업명",
       b."예산서", b."예산", b."전전년결산", b."전년본예산", b."전년추경", b."예산증감액", b."예산서키",
       case when b.year >= 2027 then '정부안' end as "예산구분",
       null::numeric as "정부안예산"
  from public.all_biz b
union all
select -c.id, c.year, c."소관", c."회계", c."분야", c."부문", c."프로그램", c."단위사업", c."세부사업명",
       p."예산서", c."예산", p."전전년결산", p."전년본예산", p."전년추경",
       case when p."전년본예산" is not null then c."예산" - p."전년본예산" end,
       p."예산서키",
       coalesce(c."확정구분", '국회확정'),
       p."예산"
  from public.all_biz_confirm c
  left join public.all_biz p on p.id = c."정부안id";

revoke all on public.all_biz_v from anon, authenticated;
grant select on public.all_biz_v to authenticated;

create or replace function public.allbiz_filters()
returns json
language sql
stable
as $function$
  select json_build_object(
    'years',   (select coalesce(json_agg(y order by y), '[]'::json)
                  from (select distinct year y from public.all_biz_v) t),
    'somewon', (select coalesce(json_agg(s order by s), '[]'::json)
                  from (select distinct "소관" s from public.all_biz_v where "소관" is not null) t),
    'sector',  (select coalesce(json_agg(s order by s), '[]'::json)
                  from (select distinct "분야" s from public.all_biz_v where "분야" is not null) t),
    'stages',  (select coalesce(json_agg(s order by s), '[]'::json)
                  from (select distinct "예산구분" s from public.all_biz_v where "예산구분" is not null) t)
  );
$function$;

-- p_stage(예산 단계) 인자가 추가되어 이전 판(인자 8개)은 삭제합니다 — 두 판이 공존하면 REST 호출이 모호해집니다.
drop function if exists public.allbiz_search(integer[], text[], text[], text, text, boolean, integer, integer);

create or replace function public.allbiz_search(
  p_years integer[] default null, p_somewon text[] default null, p_sector text[] default null,
  p_q text default null, p_sort text default '예산', p_desc boolean default true,
  p_limit integer default 20, p_offset integer default 0, p_stage text[] default null)
returns json
language plpgsql
stable
as $function$
declare
  v_sort text;
  v_dir  text := case when p_desc then 'desc' else 'asc' end;
  v_res  json;
begin
  v_sort := case p_sort
              when 'year'        then 'year'
              when '소관'         then '"소관"'
              when '분야'         then '"분야"'
              when '세부사업명'   then '"세부사업명"'
              when '예산'         then '"예산"'
              when '전전년결산'   then '"전전년결산"'
              when '전년본예산'   then '"전년본예산"'
              when '전년추경'     then '"전년추경"'
              when '예산증감액'   then '"예산증감액"'
              when '정부안예산'   then '"정부안예산"'
              when '예산구분'     then '"예산구분"'
              else '"예산"'
            end;

  execute
    'with f as ('
    '  select * from public.all_biz_v b'
    '   where ($1 is null or b.year      = any($1))'
    '     and ($2 is null or b."소관"     = any($2))'
    '     and ($3 is null or b."분야"     = any($3))'
    '     and ($7 is null or b."예산구분" is null or b."예산구분" = any($7))'
    '     and ($4 is null or ('
    '           select bool_and('
    '             concat_ws('' '', b."세부사업명", b."단위사업", b."프로그램", b."소관") ilike ''%'' || w || ''%'''
    '           )'
    '             from unnest(regexp_split_to_array(btrim($4), ''\s+'')) w'
    '           ))'
    ') select json_build_object('
    '  ''total'',  (select count(*) from f),'
    '  ''budget'', (select coalesce(sum(f."예산"), 0) from f),'
    '  ''rows'',   coalesce((select json_agg(t) from ('
    '                  select * from f order by ' || v_sort || ' ' || v_dir ||
    '                  nulls last, f."세부사업명" limit $5 offset $6) t), ''[]''::json))'
    using p_years, p_somewon, p_sector, p_q, p_limit, p_offset, p_stage
    into v_res;

  return v_res;
end;
$function$;
