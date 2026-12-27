-- =====================================================================
--  성과평가 등급 2024·2025·2026년도 (2026-12-18)
--
--  기존 평가등급은 biz 의 2023년 행(2024년도 평가)에만 있었습니다. 2025년도 평가(125건, PDF)와
--  2026년도 평가(142건, HWP) 최종보고서 첫 쪽의 '○○○○년 성과등급'을 추출해 함께 저장합니다.
--  · perf_grade  = 평가 결과 1건당 1행. data_year = 평가 대상 사업 연도(= eval_year − 1).
--    소관·세부사업명은 data_year 연도 biz 의 명칭에 맞춘 값이며, 보고서상 원래 명칭은 원사업명·원소관에 저장합니다.
--    보고서 = perf_doc.path 와 같은 형식의 경로(2024년도는 biz."성과평가" 그대로, 이후 연도는 '연도/분야/파일').
--    등급 자료는 공개 저장소에 두지 않으므로 이 파일에는 적재문이 없습니다(DB에 직접 적재했습니다).
--  · perf_link   = biz 의 (연도, 소관, 세부사업명)별로 동일 사업으로 간주할 평가 결과 목록(구체화 뷰).
--    같은 소관에서 이름이 같거나 perf_nk(띄어쓰기·가운뎃점·(R&D)·(융자)·끝의 '사업' 등을 제거한 이름)가
--    같으면 동일 사업으로 봅니다. 단, 같은 연도·같은 소관에서 perf_nk 가 중복되는 이름
--    (예: 지역혁신클러스터육성 / 지역혁신클러스터육성(R&D))은 이름이 완전히 같을 때만 연결합니다.
--    biz 나 perf_grade 변경 시: refresh materialized view public.perf_link;
--  · sebu_search · naeyeok_search: 각 행에 해당 연도의 평가(없으면 가장 가까운 이전 연도, 그것도 없으면 이후 연도)를
--    평가등급_연계·평가자료연도·평가보고서·평가보고서키 로, 전체 평가를 평가이력 [{y,g,p,k}] 로 추가합니다.
--    (sebu_search 는 chugyeong_date.sql 판, naeyeok_search 는 eval_report.sql 판에서 ev 만 변경한 것입니다.)
--  · 실행 순서: … → eval_report.sql → chugyeong_date.sql → 이 파일. 재실행 가능합니다.
--  · 2026년도 평가 보고서(HWP 142개)는 docs 버킷 perf/<md5(보고서) 앞 16자>.hwp 로 업로드하고 perf_doc 에 등록했습니다
--    (2026-12-19). 업로드 시에만 지정한 파일명 142개에 한해 신규 업로드를 허용하는 임시 정책을 적용했다가 즉시 삭제했습니다.
--  · 2024·2025년도 평가 보고서(PDF 130·125개)는 perf/<md5('평가연도|분야|번호') 앞 16자>.pdf 로 업로드했습니다
--    (분야·번호 = 보고서 경로의 분야 폴더와 파일명 앞 번호, 2025년도는 앞의 '2025/' 를 제외한 경로 기준). 같은 방식으로 업로드해
--    perf_doc 에 등록했습니다(2026-12-19). 이로써 평가 결과 397건 전체의 보고서를 내려받을 수 있습니다.
--  ※ 2026-12-26: perf_grade 수정 잠금 적용(supabase/data_lock_v3_perf_grade.sql). 이 파일은 재실행할 수 없습니다.
-- =====================================================================

create or replace function public.perf_nk(s text)
returns text language sql immutable as $$
  select regexp_replace(regexp_replace(regexp_replace(
           replace(replace(replace(coalesce(s, ''), '\n', ''), E'\n', ''), '‧', '·'),
           '\((정보화|총액|R&D|중기부|융자|출연|보조|이차보전|출자)\)|-총액', '', 'g'),
           '[[:space:]·ㆍ･()\[\]/,.\-]', '', 'g'),
         '사업$', '')
$$;

create table if not exists public.perf_grade (
  id          bigserial primary key,
  eval_year   integer not null,            -- 평가 연도(2024년도 평가 → 2024)
  data_year   integer not null,            -- 평가 대상 사업 연도
  "소관"       text    not null,
  "세부사업명" text    not null,
  "평가등급"   text    not null,            -- 우수 · 보통 · 개선필요 · 감액
  "보고서"     text,
  "원사업명"   text,
  "원소관"     text,
  "원파일"     text,
  loaded_at   timestamptz not null default now(),
  unique (eval_year, "소관", "세부사업명")
);
alter table public.perf_grade enable row level security;
drop policy if exists perf_grade_read on public.perf_grade;
create policy perf_grade_read on public.perf_grade for select to authenticated using (true);
revoke all on public.perf_grade from anon, authenticated;
grant select on public.perf_grade to authenticated;

--  2024년도 평가: biz 2023년 행의 값을 그대로 옮깁니다.
insert into public.perf_grade(eval_year, data_year, "소관", "세부사업명", "평가등급", "보고서", "원사업명", "원소관")
select distinct on (b."소관", b."세부사업명")
       b.year + 1, b.year, b."소관", b."세부사업명", b."평가등급", b."성과평가", b."세부사업명", b."소관"
  from public.biz b
 where b.gubun = '중앙부처' and b."평가등급" is not null
 order by b."소관", b."세부사업명", b.year desc
on conflict do nothing;

-- ※ 2026-12-26: perf_trend_link(잠김)가 perf_link 에 의존하므로 이 drop 은 실패합니다. 내용 갱신은 refresh materialized view public.perf_link; 를 사용합니다.
drop materialized view if exists public.perf_link;
create materialized view public.perf_link as
with bk as (
  select distinct year, "소관", "세부사업명", public.perf_nk("세부사업명") nk
    from public.biz where gubun = '중앙부처'
), amb as (
  select year, "소관", nk from bk group by 1, 2, 3 having count(*) > 1
), pg as (
  select g.*, public.perf_nk(g."세부사업명") nk from public.perf_grade g
)
select bk.year, bk."소관", bk."세부사업명", pg.eval_year, pg.data_year, pg."평가등급", pg."보고서"
  from bk
  join pg on pg."소관" = bk."소관"
         and (pg."세부사업명" = bk."세부사업명"
              or (pg.nk = bk.nk
                  and not exists (select 1 from amb a where a.year = bk.year and a."소관" = bk."소관" and a.nk = bk.nk)
                  and not exists (select 1 from amb a where a.year = pg.data_year and a."소관" = pg."소관" and a.nk = pg.nk)));
create index perf_link_k on public.perf_link (year, "소관", "세부사업명");
revoke all on public.perf_link from anon, authenticated;
grant select on public.perf_link to authenticated;

-- ※ 2026-12-19: sebu_search 최신 판은 supabase/chugyeong_central_sebu.sql 입니다(중앙부처 당해년도 추경 연결,
--    biz_chugyeong → biz_chugyeong_all). 이 파일을 재실행할 때는 그 파일도 이어서 실행합니다.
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
    '         e."평가등급" as "평가등급_연계", e.year as "평가자료연도",'
    '         e."성과평가" as "평가보고서", e."보고서키" as "평가보고서키", h.j as "평가이력"'
    '    from public.biz_sebu b'
    '    left join public.biz_chugyeong k'
    '      on b.gubun = ''지자체'' and k.year = b.year and k."소관" = b."소관" and k."세부사업명" = b."세부사업명"'
    '    left join lateral ('
    '      select l.data_year as year, l."평가등급", l."보고서" as "성과평가", pd.key as "보고서키"'
    '        from public.perf_link l left join public.perf_doc pd on pd.path = l."보고서"'
    '       where b.gubun = ''중앙부처'' and l.year = b.year'
    '         and l."소관" = b."소관" and l."세부사업명" = b."세부사업명"'
    '       order by (l.data_year <= b.year) desc, abs(l.data_year - b.year), l.data_year desc limit 1'
    '    ) e on true'
    '    left join lateral ('
    '      select json_agg(json_build_object(''y'', l.data_year, ''g'', l."평가등급",'
    '                                        ''p'', l."보고서", ''k'', pd.key) order by l.data_year desc) as j'
    '        from public.perf_link l left join public.perf_doc pd on pd.path = l."보고서"'
    '       where b.gubun = ''중앙부처'' and l.year = b.year'
    '         and l."소관" = b."소관" and l."세부사업명" = b."세부사업명"'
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

-- ※ 2026-12-26: naeyeok_search 최신 판은 supabase/perf_trend_link.sql 입니다(평가이력에 등급 추이 자료 추가).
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
    '      select json_agg(json_build_object(''y'', l.data_year, ''g'', l."평가등급",'
    '                                        ''p'', l."보고서", ''k'', pd.key) order by l.data_year desc) as j'
    '        from public.perf_link l left join public.perf_doc pd on pd.path = l."보고서"'
    '       where b.gubun = ''중앙부처'' and l.year = b.year'
    '         and l."소관" = b."소관" and l."세부사업명" = b."세부사업명"'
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
