-- =====================================================================
--  biz_info: 웹앱 지자체 세부사업 상세 팝업의 '지방재정365 사업개요' 칸 (2026-12-27)
--
--  lofin_gaeyo_for(연도, 소관, 세부사업명, 세부예산) → 그 세부사업에 연결된 지방재정365 사업개요 목록(jsonb 배열).
--  biz → biz_lofin_link → lofin_sebu_gaeyo (뷰 biz_gaeyo 와 같은 연결, supabase/biz_lofin_link.sql).
--  같은 소관·이름의 세부사업이 둘일 때(supabase/biz_sebu_split.sql)는 세부예산으로 구분합니다(p_amt 가 null 이면 이름만).
--  한 세부사업은 보통 개요 1건이며, 내역사업이 서로 다른 지방재정365 사업에 연결되면 여러 건이 됩니다('nae' = 해당 내역사업명).
--  총사업비는 원 단위 그대로 돌려줍니다. 화면에서 백만원으로 바꿔 표시합니다.
-- =====================================================================

create or replace function public.lofin_gaeyo_for(p_year integer, p_somewon text, p_sebu text, p_amt numeric default null)
returns jsonb
language sql stable
set search_path to ''
as $$
  select coalesce(jsonb_agg(d order by d->>'name'), '[]'::jsonb) from (
    select jsonb_build_object(
      'name', g."세부사업명", 'how', min(k."연결방법"),
      'nae', jsonb_agg(distinct b."내역사업명"),
      'acct', g."회계", 'gov', g."지역" || ' ' || g."자치단체", 'dept', g."부서", 'office', g."실국",
      'field', g."분야", 'sector', g."부문", 'prog', g."정책사업", 'unit', g."단위사업",
      'start', g."사업시작일", 'end', g."사업종료일", 'total', g."총사업비",
      'purpose', g."사업목적", 'scale', g."사업규모", 'content', g."사업내용",
      'type', g."지원형태", 'cond', g."지원조건", 'place', g."사업위치", 'org', g."시행주체",
      'law', g."추진근거", 'hist', g."추진경위", 'plan', g."추진계획",
      'has', g."개요있음", 'asof', g."조회기준일") as d
    from public.biz b
    join public.biz_lofin_link k on k.biz_id = b.id
    join public.lofin_sebu_gaeyo g
      on g."회계연도" = k."회계연도" and g."자치단체코드" = k."자치단체코드" and g."세부사업코드" = k."세부사업코드"
    where b.year = p_year and b.gubun = '지자체' and b."소관" = p_somewon and b."세부사업명" = p_sebu
      and (p_amt is null or b."세부예산" is null or b."세부예산" = p_amt)
    group by g."회계연도", g."자치단체코드", g."세부사업코드", g."세부사업명", g."회계", g."지역", g."자치단체", g."부서", g."실국",
             g."분야", g."부문", g."정책사업", g."단위사업", g."사업시작일", g."사업종료일", g."총사업비",
             g."사업목적", g."사업규모", g."사업내용", g."지원형태", g."지원조건", g."사업위치", g."시행주체",
             g."추진근거", g."추진경위", g."추진계획", g."개요있음", g."조회기준일"
  ) s
$$;
comment on function public.lofin_gaeyo_for(integer, text, text, numeric) is '지자체 세부사업의 지방재정365 사업개요(웹앱 상세 팝업). supabase/lofin_gaeyo_for.sql';
revoke all on function public.lofin_gaeyo_for(integer, text, text, numeric) from public, anon;
grant execute on function public.lofin_gaeyo_for(integer, text, text, numeric) to authenticated, service_role;
