-- =====================================================================
--  성과평가 등급 추이(2019~2026년도) → 웹앱 사업 화면 '성과평가 결과'(평가이력) 연결 (2026-12-26)
--
--  · perf_trend_link = biz(중앙부처)의 (연도, 소관, 세부사업명)별로 동일 사업으로 간주할 추이 등급 목록(구체화 뷰).
--      매칭: 사업명 정규화(perf_nk) 일치. 엑셀의 '새이름_(과거)옛이름' 은 두 이름 모두로 검색합니다.
--      부처는 비교하지 않습니다(엑셀 부처는 옛 명칭: 산업통상자원부→산업통상부·기후에너지환경부, 환경부→기후에너지환경부 등).
--      같은 연도에 동일한 정규화 이름이 2개 이상 소관에 있으면 연결하지 않습니다(현재 0건).
--      해당 사업 행에 perf_link(평가 보고서 기반 perf_grade)로 이미 있는 평가 연도는 제외합니다
--      → 2024~2026년도는 보고서 등급 우선, 2019~2023년도(및 보고서에 없던 연도)만 추이 자료에서 가져옵니다.
--  · sebu_search · naeyeok_search: "평가이력" JSON 에 추이 등급을 추가합니다({y, g, a: 분야, s: '추이'}).
--      표의 평가등급 열(평가등급_연계)은 이 파일에서는 perf_link 만 사용합니다. 이후 supabase/perf_trend_table.sql 이
--      두 함수의 표용 평가에도 추이 등급을 추가했습니다(DB 최신 판 = 이 파일 + perf_trend_table.sql).
--      sebu_search 는 chugyeong_central_sebu.sql 판, naeyeok_search 는 perf_grade.sql 판에서 평가이력(h)만 변경한 것입니다.
--  · 수정 잠금(2026-12-26, supabase/data_lock_v3_perf_trend_link.sql): REFRESH · ALTER · DROP 이 차단되어 있습니다.
--    biz 에 새 연도 행이 추가되어 재계산이 필요하면 해당 파일의 잠금 해제 절차를 따릅니다.
--  · 엑셀 99개 중 9개는 biz(2022~2026)에 없는 2019~2021년 종료 사업이므로 연결되지 않습니다.
-- =====================================================================

drop materialized view if exists public.perf_trend_link;
create materialized view public.perf_trend_link as
with bk as (
  select distinct year, "소관", "세부사업명", public.perf_nk("세부사업명") nk
    from public.biz where gubun = '중앙부처'
), amb as (
  select year, nk from bk group by year, nk having count(distinct "소관") > 1
), tn as (
  select distinct b."연번", k.nk
    from public.perf_trend_biz b
    cross join lateral (values (public.perf_nk(split_part(b."세부사업명", '_(과거)', 1))),
                               (public.perf_nk(nullif(split_part(b."세부사업명", '_(과거)', 2), '')))) k(nk)
   where k.nk is not null and k.nk <> ''
), m as (
  select distinct bk.year, bk."소관", bk."세부사업명", tn."연번"
    from bk join tn on tn.nk = bk.nk
   where not exists (select 1 from amb a where a.year = bk.year and a.nk = bk.nk)
)
select m.year, m."소관", m."세부사업명", g.eval_year, g.eval_year - 1 as data_year,
       g."평가등급", g."분야", m."연번"
  from m join public.perf_trend_grade g on g."연번" = m."연번"
 where not exists (select 1 from public.perf_link l
                    where l.year = m.year and l."소관" = m."소관" and l."세부사업명" = m."세부사업명"
                      and l.eval_year = g.eval_year);
create index perf_trend_link_k on public.perf_trend_link (year, "소관", "세부사업명");
revoke all on public.perf_trend_link from anon, authenticated;
grant select on public.perf_trend_link to authenticated;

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
    'with f as ('
    '  select b.*, k."당해추경", k."추경증감", k."추경회차", k."추경상태", k."추경일", k."추경일구분", k."추경이력",'
    '         k."추경정부안", k."추경출처",'
    '         e."평가등급" as "평가등급_연계", e.year as "평가자료연도",'
    '         e."성과평가" as "평가보고서", e."보고서키" as "평가보고서키", h.j as "평가이력"'
    '    from public.biz_sebu b'
    '    left join public.biz_chugyeong_all k'
    '      on k.gubun = b.gubun and k.year = b.year and k."소관" = b."소관" and k."세부사업명" = b."세부사업명"'
    '    left join lateral ('
    '      select l.data_year as year, l."평가등급", l."보고서" as "성과평가", pd.key as "보고서키"'
    '        from public.perf_link l left join public.perf_doc pd on pd.path = l."보고서"'
    '       where b.gubun = ''중앙부처'' and l.year = b.year'
    '         and l."소관" = b."소관" and l."세부사업명" = b."세부사업명"'
    '       order by (l.data_year <= b.year) desc, abs(l.data_year - b.year), l.data_year desc limit 1'
    '    ) e on true'
    '    left join lateral ('
    '      select json_agg(z.x order by z.y desc) as j from ('
    '        select json_build_object(''y'', l.data_year, ''g'', l."평가등급",'
    '                                 ''p'', l."보고서", ''k'', pd.key) as x, l.data_year as y'
    '          from public.perf_link l left join public.perf_doc pd on pd.path = l."보고서"'
    '         where b.gubun = ''중앙부처'' and l.year = b.year'
    '           and l."소관" = b."소관" and l."세부사업명" = b."세부사업명"'
    '        union all'
    '        select json_build_object(''y'', t.data_year, ''g'', t."평가등급", ''a'', t."분야", ''s'', ''추이''), t.data_year'
    '          from public.perf_trend_link t'
    '         where b.gubun = ''중앙부처'' and t.year = b.year'
    '           and t."소관" = b."소관" and t."세부사업명" = b."세부사업명"'
    '      ) z'
    '    ) h on true'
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
    'with f as ('
    '  select b.*, e."평가등급" as "평가등급_연계", e.year as "평가자료연도",'
    '         e."성과평가" as "평가보고서", e."보고서키" as "평가보고서키", h.j as "평가이력"'
    '    from public.biz b'
    '    left join lateral ('
    '      select l.data_year as year, l."평가등급", l."보고서" as "성과평가", pd.key as "보고서키"'
    '        from public.perf_link l left join public.perf_doc pd on pd.path = l."보고서"'
    '       where b.gubun = ''중앙부처'' and l.year = b.year'
    '         and l."소관" = b."소관" and l."세부사업명" = b."세부사업명"'
    '       order by (l.data_year <= b.year) desc, abs(l.data_year - b.year), l.data_year desc limit 1'
    '    ) e on true'
    '    left join lateral ('
    '      select json_agg(z.x order by z.y desc) as j from ('
    '        select json_build_object(''y'', l.data_year, ''g'', l."평가등급",'
    '                                 ''p'', l."보고서", ''k'', pd.key) as x, l.data_year as y'
    '          from public.perf_link l left join public.perf_doc pd on pd.path = l."보고서"'
    '         where b.gubun = ''중앙부처'' and l.year = b.year'
    '           and l."소관" = b."소관" and l."세부사업명" = b."세부사업명"'
    '        union all'
    '        select json_build_object(''y'', t.data_year, ''g'', t."평가등급", ''a'', t."분야", ''s'', ''추이''), t.data_year'
    '          from public.perf_trend_link t'
    '         where b.gubun = ''중앙부처'' and t.year = b.year'
    '           and t."소관" = b."소관" and t."세부사업명" = b."세부사업명"'
    '      ) z'
    '    ) h on true'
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
