-- =====================================================================
--  표의 평가등급 칸에도 성과평가 등급 추이 반영 (2026-12-26, DB 적용 완료)
--
--  sebu_search·naeyeok_search 의 표용 평가(e lateral)는 perf_link(보고서 기반, 2024~2026년도 평가)만 봤습니다.
--  여기에 perf_trend_link(성과평가 등급 추이 2019~2026년도, perf_trend.sql)를 후보로 더합니다.
--    · 고르는 순서는 그대로: 그 줄 연도 이하 자료 우선 → 연도 차이가 작은 것 → 최근 연도.
--    · 같은 연도면 보고서 기반(perf_link)을 먼저(추이에는 보고서가 없음).
--    · 예: 2022년 사업 줄 → 2023년도 평가(2022년 사업 대상) 등급.
--  평가이력(팝업)은 이미 두 자료를 합치고 있어 건드리지 않습니다.
--  함수 전체를 다시 쓰지 않고 지금 정의에서 해당 부분만 바꿉니다(바꿀 부분이 없으면 오류).
-- =====================================================================
do $$
declare
  fn text; def text; neu text;
  old_part text := $o$'      select l.data_year as year, l."평가등급", l."보고서" as "성과평가", pd.key as "보고서키"'
    '        from public.perf_link l left join public.perf_doc pd on pd.path = l."보고서"'
    '       where b.gubun = ''중앙부처'' and l.year = b.year'
    '         and l."소관" = b."소관" and l."세부사업명" = b."세부사업명"'
    '       order by (l.data_year <= b.year) desc, abs(l.data_year - b.year), l.data_year desc limit 1'$o$;
  new_part text := $n$'      select u.year, u."평가등급", u."성과평가", u."보고서키" from ('
    '        select l.data_year as year, l."평가등급", l."보고서" as "성과평가", pd.key as "보고서키", 0 as src'
    '          from public.perf_link l left join public.perf_doc pd on pd.path = l."보고서"'
    '         where b.gubun = ''중앙부처'' and l.year = b.year'
    '           and l."소관" = b."소관" and l."세부사업명" = b."세부사업명"'
    '        union all'
    '        select t.data_year, t."평가등급", null::text, null::text, 1'
    '          from public.perf_trend_link t'
    '         where b.gubun = ''중앙부처'' and t.year = b.year'
    '           and t."소관" = b."소관" and t."세부사업명" = b."세부사업명"'
    '      ) u order by (u.year <= b.year) desc, abs(u.year - b.year), u.year desc, u.src limit 1'$n$;
begin
  foreach fn in array array['sebu_search', 'naeyeok_search'] loop
    def := pg_get_functiondef(('public.' || fn)::regproc);
    if position(new_part in def) > 0 then continue; end if;          -- 이미 적용됨
    neu := replace(def, old_part, new_part);
    if neu = def then raise exception '%: 바꿀 부분을 찾지 못했습니다', fn; end if;
    execute neu;
  end loop;
end $$;
