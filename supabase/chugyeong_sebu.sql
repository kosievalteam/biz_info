-- =====================================================================
--  당해년도 추경예산 → 세부사업 탭 '예산 항목 추가 > 당해년도 추경' (2026-12-16)
--
--  · 원자료: chugyeong_budget(시도 추경 세출예산사업명세서, 천원) · chugyeong_doc(회차별 문서·상태)
--  · 지자체 세부사업(biz, 백만원)과 (연도 · 시도=소관 · 세부사업명) 기준으로 매칭합니다.
--    이름은 띄어쓰기·가운뎃점·괄호·빗금·쉼표·마침표·붙임표를 제거하고 비교합니다
--    (예: '착한가격업소 공공요금 등 지원' = '착한가격업소공공요금등지원').
--    같은 이름이 2건 이상이면 단위사업이 같은 쪽을 우선 선택합니다.
--  · 값은 해당 사업이 실린 **가장 늦은 회차**의 예산액입니다(천원 → 백만원).
--    추경 명세서에는 예산이 변경된 사업만 실리므로, 명세서에 없는 사업은 매칭되지 않으며
--    화면에 빈칸(= 자료 없음)으로 표시됩니다 — 본예산으로 채우지 않습니다(2026-12-16 사용자 결정).
--  · 잠긴 테이블(biz 등)의 구조는 변경하지 않습니다. 새 뷰 1개 추가 + sebu_search 교체.
--  · 재실행 가능(create or replace).
-- =====================================================================

create or replace view public.biz_chugyeong
with (security_invoker = true) as
with c as (
  select b."연도", b."시도", b."단위사업", b."회차", b."예산액", b."증감", d."상태",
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
)
select distinct on (s.year, s."소관", s."세부사업명")
       s.year, s."소관", s."세부사업명",
       round(c."예산액" / 1000.0, 3) as "당해추경",      -- 백만원
       round(c."증감"   / 1000.0, 3) as "추경증감",      -- 해당 회차의 증감, 백만원
       c."회차"  as "추경회차",
       c."상태"  as "추경상태"                            -- 확정 · 확정(추정) · 제출안
  from s
  join c on c."연도" = s.year and c."시도" = s."소관" and c.nk = s.nk
 order by s.year, s."소관", s."세부사업명",
          (c."단위사업" is not distinct from s."단위사업") desc, c."회차" desc;

revoke all on public.biz_chugyeong from anon, authenticated;
grant select on public.biz_chugyeong to authenticated;

-- 세부사업 검색: 기존과 같으며, 지자체 행에 당해추경·추경증감·추경회차·추경상태 열이 추가됩니다.
-- 정렬 키 '당해추경' 추가.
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
    '  select b.*, k."당해추경", k."추경증감", k."추경회차", k."추경상태"'
    '    from public.biz_sebu b'
    '    left join public.biz_chugyeong k'
    '      on b.gubun = ''지자체'' and k.year = b.year and k."소관" = b."소관" and k."세부사업명" = b."세부사업명"'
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
