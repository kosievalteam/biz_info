-- =====================================================================
--  중앙부처 당해년도 추경 → 세부사업 탭 '예산 항목 추가 > 당해년도 추경' (2026-12-19)
--
--  · 원자료: central_chugyeong (supabase/central_chugyeong.sql)
--      예산 = 열린재정 세목 예산편성현황(추경포함) 국회확정, 기금 = 2027 정부안 예산서 전년추경
--  · 중앙부처 세부사업(biz_sebu, gubun='중앙부처')과 (연도 · 소관 · 세부사업명)으로 매칭합니다.
--      추경 값이 있는 행만 후보입니다. 소관은 띄어쓰기 무시, 이름은 소문자 변환·'㎓'→'ghz' 치환 후 한글·영문·숫자만 비교.
--      ① 이름 — 2026 세부사업 행을 2027 구조 행보다 우선하고, 다음으로 본예산이 세부예산과 같은(가까운) 쪽
--      ② 이름이 일치하지 않으면: 같은 소관에서 본예산 = 세부예산 이고 이름 첫 두 글자가 같은 후보가 하나뿐일 때
--         (예: '수출지원기반활용사업' = '수출지원기반활용', '일반보증 대위변제' = '일반보증'(2027 이름),
--              '산재근로자 재활복지지원' = '산재노동자 일터복귀종합지원'(2027 이름))
--  · 중앙부처는 추경 자료가 사업 전체에 있어 추경에서 바뀌지 않은 사업도 값(= 본예산)이 표시됩니다.
--    (지자체는 시도 명세서에 변경된 사업만 실려 빈칸이 많습니다 — supabase/chugyeong_sebu.sql)
--  · 추경일은 원자료에 없어 비워 둡니다.
--  · biz_chugyeong_all = 지자체(biz_chugyeong) + 중앙부처(biz_chugyeong_central), gubun 열로 구분.
--    sebu_search 는 이 뷰를 gubun 까지 일치시켜 조인합니다.
--  · 다시 실행할 수 있습니다(create or replace).
-- =====================================================================

create or replace view public.biz_chugyeong_central
with (security_invoker = true) as
with s as (
  select year, "소관", "세부사업명", "세부예산",
         regexp_replace("소관", '[[:space:]]', '', 'g') sk,
         regexp_replace(replace(lower("세부사업명"), '㎓', 'ghz'), '[^0-9a-z가-힣]', '', 'g') nk
    from public.biz_sebu
   where gubun = '중앙부처'
), c as (
  select *, regexp_replace("소관", '[[:space:]]', '', 'g') sk,
         regexp_replace(replace(lower("세부사업명"), '㎓', 'ghz'), '[^0-9a-z가-힣]', '', 'g') nk
    from public.central_chugyeong
   where "추경" is not null
), n as (           -- ① 이름 (2027 구조 행보다 2026 행 우선)
  select distinct on (s.year, s."소관", s."세부사업명") s.year, s."소관", s."세부사업명", c.id cid, '이름'::text how
    from s join c on c.year = s.year and c.sk = s.sk and c.nk = s.nk
   order by s.year, s."소관", s."세부사업명",
            (c."출처" <> '2027 예산서(2027 구조)') desc,
            (round(c."본예산") = round(s."세부예산")) desc, abs(c."본예산" - s."세부예산") nulls last, c.id
), a as (           -- ② 금액 + 이름 첫 두 글자, 후보가 하나뿐인 경우 (2027 구조 행 포함)
  select s.year, s."소관", s."세부사업명", min(c.id) cid, '금액·이름 앞부분'::text how
    from s join c on c.year = s.year and c.sk = s.sk and round(c."본예산") = round(s."세부예산")
                 and left(c.nk, 2) = left(s.nk, 2)
   where not exists (select 1 from n where n.year = s.year and n."소관" = s."소관" and n."세부사업명" = s."세부사업명")
     and s."세부예산" is not null
   group by s.year, s."소관", s."세부사업명"
  having count(*) = 1
), m as (select * from n union all select * from a)
select m.year, m."소관", m."세부사업명",
       round(c."추경", 3)                        as "당해추경",
       round(c."추경증감", 3)                    as "추경증감",
       coalesce(c."추경차수", 1)                 as "추경회차",
       '확정'::text                              as "추경상태",
       null::date                                as "추경일",
       null::text                                as "추경일구분",
       json_build_array(json_build_object(
         '차수', coalesce(c."추경차수", 1), '예산', round(c."추경", 3), '증감', round(c."추경증감", 3),
         '상태', '확정', '날짜', null, '날짜구분', null,
         '정부안', round(c."추경정부안", 3), '본예산', round(c."본예산", 3), '출처', c."출처"))
                                                 as "추경이력",
       round(c."추경정부안", 3)                  as "추경정부안",
       c."출처"                                  as "추경출처",
       m.how                                     as "추경짝"
  from m join c on c.id = m.cid
;

revoke all on public.biz_chugyeong_central from anon, authenticated;
grant select on public.biz_chugyeong_central to authenticated;

create or replace view public.biz_chugyeong_all
with (security_invoker = true) as
select '지자체'::text gubun, year, "소관", "세부사업명", "당해추경", "추경증감", "추경회차", "추경상태",
       "추경일", "추경일구분", "추경이력", null::numeric "추경정부안", '시도 추경 세출예산사업명세서'::text "추경출처"
  from public.biz_chugyeong
union all
select '중앙부처', year, "소관", "세부사업명", "당해추경", "추경증감", "추경회차", "추경상태",
       "추경일", "추경일구분", "추경이력", "추경정부안", "추경출처"
  from public.biz_chugyeong_central
 --  (2026-12-26) 추경에서 금액이 바뀌지 않은 사업(추경증감 = 0)은 제외해 '당해년도 추경'을 빈칸으로 둡니다.
 --  지자체(명세서에 변경된 사업만 수록)와 같은 기준. 변경되지 않은 사업의 값은 biz_chugyeong_central 에 그대로 남아 있습니다.
 where "추경증감" is null or abs("추경증감") >= 0.5;

revoke all on public.biz_chugyeong_all from anon, authenticated;
grant select on public.biz_chugyeong_all to authenticated;

-- 세부사업 검색: 기존과 같으며, 추경 열을 지자체·중앙부처 모두에 조인합니다(+ 추경정부안·추경출처).
-- ※ 2026-12-26: sebu_search 최신 판은 supabase/perf_trend_link.sql 입니다(평가이력에 등급 추이 자료 추가).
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
