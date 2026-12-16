-- =====================================================================
--  표의 '평가등급' 열에 다른 연도 성과평가 결과 채우기 (2026-12-16)
--
--  성과평가(평가등급)는 일부 연도 자료(현재 2023년)에만 들어 있습니다. 세부사업 단위 값이라
--  같은 소관·세부사업명이면 다른 연도 행에도 그 결과를 보여 줍니다(중앙부처만).
--  · 행 자신의 평가등급은 그대로 둡니다("평가등급").
--  · 새 열 "평가등급_연계" · "평가자료연도" = 같은 소관·세부사업명에서 가장 가까운 연도의 결과
--    (자기 연도 → 그 이전 연도 중 가장 늦은 해 → 그 이후 연도 중 가장 이른 해 순).
--  · 화면은 자기 값이 있으면 자기 값, 없으면 연계 값을 'OOOO년 자료' 꼬리표와 함께 보여 줍니다.
--  · sebu_search 는 chugyeong_sebu.sql 의 판(당해추경 열 포함)에 이 열을 더한 것입니다.
--  · 다시 실행해도 됩니다(create or replace). 잠긴 테이블 구조는 건드리지 않습니다.
-- =====================================================================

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
    '  select distinct year, "소관", "세부사업명", "평가등급"'
    '    from public.biz where gubun = ''중앙부처'' and "평가등급" is not null'
    '), f as ('
    '  select b.*, k."당해추경", k."추경증감", k."추경회차", k."추경상태",'
    '         e."평가등급" as "평가등급_연계", e.year as "평가자료연도"'
    '    from public.biz_sebu b'
    '    left join public.biz_chugyeong k'
    '      on b.gubun = ''지자체'' and k.year = b.year and k."소관" = b."소관" and k."세부사업명" = b."세부사업명"'
    '    left join lateral ('
    '      select ev.year, ev."평가등급" from ev'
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

create or replace function public.naeyeok_search(
  p_years integer[] default null, p_gubun text default null, p_somewon text[] default null,
  p_sector text[] default null, p_naesector text[] default null, p_q text default null,
  p_f_name boolean default true, p_f_mokjeok boolean default false, p_f_suhye boolean default false,
  p_sort text default '내역예산', p_desc boolean default true,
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
              when '내역분야'    then '"내역분야"'
              when '세부사업명'  then '"세부사업명"'
              when '내역사업명'  then '"내역사업명"'
              when '내역예산'    then '"내역예산"'
              when '국비'        then '"국비"'
              when '지방비'      then '"지방비"'
              else '"내역예산"'
            end;

  execute
    'with ev as materialized ('
    '  select distinct year, "소관", "세부사업명", "평가등급"'
    '    from public.biz where gubun = ''중앙부처'' and "평가등급" is not null'
    '), f as ('
    '  select b.*, e."평가등급" as "평가등급_연계", e.year as "평가자료연도"'
    '    from public.biz b'
    '    left join lateral ('
    '      select ev.year, ev."평가등급" from ev'
    '       where b.gubun = ''중앙부처'' and ev."소관" = b."소관" and ev."세부사업명" = b."세부사업명"'
    '       order by (ev.year <= b.year) desc, abs(ev.year - b.year), ev.year desc limit 1'
    '    ) e on true'
    '   where b."내역사업명" is not null'
    '     and ($1 is null or b.year      = any($1))'
    '     and ($2 is null or b.gubun     = $2)'
    '     and ($3 is null or b."소관"     = any($3))'
    '     and ($4 is null or b."세부분야" = any($4))'
    '     and ($5 is null or b."내역분야" = any($5))'
    '), g as ('
    '  select * from f'
    '   where ($6 is null or ('
    '         select bool_and('
    '           concat_ws('' '','
    '             case when $7 then concat_ws('' '', f."세부사업명", f."내역사업명") end,'
    '             case when $8 then coalesce(nullif(btrim(f."내역목적"), ''''),'
    '                                          concat_ws('' '', f."세부목적", f."세부내용")) end,'
    '             case when $9 then f."수혜대상" end'
    '           ) ilike ''%'' || w || ''%'''
    '         )'
    '           from unnest(regexp_split_to_array(btrim($6), ''\s+'')) w'
    '         ))'
    ') select json_build_object('
    '  ''total'',  (select count(*) from g),'
    '  ''budget'', (select coalesce(sum(g."내역예산"), 0) from g),'
    '  ''rows'',   coalesce((select json_agg(t) from ('
    '                  select * from g order by ' || v_sort || ' ' || v_dir ||
    '                  nulls last, g."세부사업명", g."내역사업명" limit $10 offset $11) t), ''[]''::json))'
    using p_years, p_gubun, p_somewon, p_sector, p_naesector, p_q, p_f_name, p_f_mokjeok, p_f_suhye,
          p_limit, p_offset
    into v_res;

  return v_res;
end;
$function$;
