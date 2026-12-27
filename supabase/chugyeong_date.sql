-- =====================================================================
--  당해년도 추경: 차수 날짜와 차수별 이력 (2026-12-16)
--
--  화면에 '2회'만 표시되어 '누적 2회'인지 '2회차'인지 혼동된다는 의견에 따라
--  '2차 추경 · 10.12 의결'처럼 차수와 날짜를 함께 표시하는 열을 추가합니다.
--  · 추경일 / 추경일구분: chugyeong_doc 의 의결일, 없으면 게시일('게시'), 둘 다 없으면 빈칸.
--    (비고의 '…예정 보도' 같은 미확인 날짜는 사용하지 않습니다.)
--  · 추경이력: 해당 세부사업이 실린 모든 차수의 [{차수, 예산(백만원), 증감, 상태, 날짜, 날짜구분}] (차수 순).
--  · biz_chugyeong 뷰는 chugyeong_sebu.sql 판 뒤에 열 3개를 추가한 것입니다(기존 열은 그대로).
--  · sebu_search 는 eval_report.sql 판에 위 3개 열을 추가한 것입니다.
--  · 실행 순서: chugyeong_sebu.sql → eval_fill.sql → eval_report.sql → 이 파일. 재실행 가능.
--  · 2026-12-27: biz_chugyeong 뷰의 최신판은 chugyeong_gwangju_jeonnam.sql 입니다(광주·전남 연결).
-- =====================================================================

create or replace view public.biz_chugyeong
with (security_invoker = true) as
with c as (
  select b."연도", b."시도", b."단위사업", b."회차", b."예산액", b."증감", d."상태",
         coalesce(d."의결일", d."게시일") as "날짜",
         case when d."의결일" is not null then '의결' when d."게시일" is not null then '게시' end as "날짜구분",
         regexp_replace(b."명칭", '[[:space:]·ㆍ()\[\]/,.-]', '', 'g') as nk
    from public.chugyeong_budget b
    left join public.chugyeong_doc d on d.id = b.doc_id
   where b."구분" = '세부'
), s as (
  select year, "소관", "세부사업명", max("단위사업") as "단위사업",
         regexp_replace("세부사업명", '[[:space:]·ㆍ()\[\]/,.-]', '', 'g') as nk
    from public.biz
   where gubun = '지자체'
   group by year, "소관", "세부사업명"
), m as (
  -- 사업별 매칭 1건 선택(단위사업이 같은 쪽 우선, 같으면 늦은 차수) — 해당 매칭의 단위사업 기준으로 이력을 수집합니다
  select distinct on (s.year, s."소관", s."세부사업명")
         s.year, s."소관", s."세부사업명", s.nk, c."단위사업" as cu,
         c."예산액", c."증감", c."회차", c."상태", c."날짜", c."날짜구분"
    from s
    join c on c."연도" = s.year and c."시도" = s."소관" and c.nk = s.nk
   order by s.year, s."소관", s."세부사업명",
            (c."단위사업" is not distinct from s."단위사업") desc, c."회차" desc
), h as (
  -- 차수별 이력: 사업·차수별 1행(단위사업이 매칭과 같은 쪽 우선)
  select distinct on (m.year, m."소관", m."세부사업명", c."회차")
         m.year, m."소관", m."세부사업명", c."회차", c."예산액", c."증감", c."상태", c."날짜", c."날짜구분"
    from m
    join c on c."연도" = m.year and c."시도" = m."소관" and c.nk = m.nk
   order by m.year, m."소관", m."세부사업명", c."회차", (c."단위사업" is not distinct from m.cu) desc
), hj as (
  select year, "소관", "세부사업명",
         json_agg(json_build_object(
           '차수', "회차", '예산', round("예산액" / 1000.0, 3), '증감', round("증감" / 1000.0, 3),
           '상태', "상태", '날짜', "날짜", '날짜구분', "날짜구분") order by "회차") as j
    from h
   group by year, "소관", "세부사업명"
)
select m.year, m."소관", m."세부사업명",
       round(m."예산액" / 1000.0, 3) as "당해추경",      -- 백만원
       round(m."증감"   / 1000.0, 3) as "추경증감",      -- 해당 차수의 증감, 백만원
       m."회차"  as "추경회차",
       m."상태"  as "추경상태",                           -- 확정 · 확정(추정) · 제출안
       m."날짜"  as "추경일",
       m."날짜구분" as "추경일구분",                      -- 의결 · 게시 · null
       hj.j      as "추경이력"
  from m
  left join hj on hj.year = m.year and hj."소관" = m."소관" and hj."세부사업명" = m."세부사업명";

revoke all on public.biz_chugyeong from anon, authenticated;
grant select on public.biz_chugyeong to authenticated;

create or replace function public.sebu_search(
  p_years integer[] default null, p_gubun text default null, p_somewon text[] default null,
  p_sector text[] default null, p_q text default null,
  p_f_name boolean default true, p_f_mokjeok boolean default false, p_f_suhye boolean default false,
  p_sort text default '세부예산', p_desc boolean default true,
  p_limit integer default 20, p_offset integer default 0)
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
              when 'year'       then 'year'
              when '소관'        then '"소관"'
              when '세부분야'    then '"세부분야"'
              when '세부사업명'  then '"세부사업명"'
              when '세부예산'    then '"세부예산"'
              when '예산증감액'  then '"예산증감액"'
              when '국비합'      then '"국비합"'
              when '지방비합'    then '"지방비합"'
              when '당해추경'    then '"당해추경"'
              else '"세부예산"'
            end;

  execute
    'with ev as materialized ('
    '  select distinct b.year, b."소관", b."세부사업명", b."평가등급", b."성과평가", pd.key as "보고서키"'
    '    from public.biz b left join public.perf_doc pd on pd.path = b."성과평가"'
    '   where b.gubun = ''중앙부처'' and b."평가등급" is not null'
    '), f as ('
    '  select b.*, k."당해추경", k."추경증감", k."추경회차", k."추경상태", k."추경일", k."추경일구분", k."추경이력",'
    '         e."평가등급" as "평가등급_연계", e.year as "평가자료연도",'
    '         e."성과평가" as "평가보고서", e."보고서키" as "평가보고서키"'
    '    from public.biz_sebu b'
    '    left join public.biz_chugyeong k'
    '      on b.gubun = ''지자체'' and k.year = b.year and k."소관" = b."소관" and k."세부사업명" = b."세부사업명"'
    '    left join lateral ('
    '      select ev.year, ev."평가등급", ev."성과평가", ev."보고서키" from ev'
    '       where b.gubun = ''중앙부처'' and ev."소관" = b."소관" and ev."세부사업명" = b."세부사업명"'
    '       order by (ev.year <= b.year) desc, abs(ev.year - b.year), ev.year desc limit 1'
    '    ) e on true'
    '   where ($1 is null or b.year      = any($1))'
    '     and ($2 is null or b.gubun     = $2)'
    '     and ($3 is null or b."소관"     = any($3))'
    '     and ($4 is null or b."세부분야" = any($4))'
    '), g as ('
    '  select * from f'
    '   where ($5 is null or ('
    '         select bool_and('
    '           concat_ws('' '','
    '             case when $6 then f."세부사업명" end,'
    '             case when $7 then concat_ws('' '', f."세부목적", f."세부내용") end,'
    '             case when $8 then f."수혜대상" end'
    '           ) ilike ''%'' || w || ''%'''
    '         )'
    '           from unnest(regexp_split_to_array(btrim($5), ''\s+'')) w'
    '         ))'
    ') select json_build_object('
    '  ''total'',  (select count(*) from g),'
    '  ''budget'', (select coalesce(sum(g."세부예산"), 0) from g),'
    '  ''rows'',   coalesce((select json_agg(t) from ('
    '                  select * from g order by ' || v_sort || ' ' || v_dir ||
    '                  nulls last, g."세부사업명" limit $9 offset $10) t), ''[]''::json))'
    using p_years, p_gubun, p_somewon, p_sector, p_q, p_f_name, p_f_mokjeok, p_f_suhye, p_limit, p_offset
    into v_res;

  return v_res;
end;
$function$;
