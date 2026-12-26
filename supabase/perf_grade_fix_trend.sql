-- =====================================================================
--  perf_grade 2026년도 평가 3건을 성과평가 등급 추이 엑셀 등급으로 바로잡기 (2026-12-26, 사용자 요청)
--    무역보험기금출연 · 스마트시티확산사업 · 종자산업활성화지원 (perf_grade.id 281 · 371 · 362)
--
--  · perf_grade 에 열 2개를 더합니다:
--      "보고서등급" = 바로잡기 전 값(평가 보고서 첫 쪽에서 뽑은 등급),  "등급비고" = 바로잡은 까닭.
--  · 새 등급은 값을 적지 않고 perf_trend_grade(엑셀, 같은 사업·같은 평가 연도)에서 가져옵니다
--    (등급 자료는 공개 저장소에 두지 않음).
--  · 그 뒤 perf_link 를 다시 계산합니다. perf_trend_link(잠김)는 이 세 건의 평가 연도를
--    perf_link 쪽으로 이미 넘기고 있어 바뀌지 않습니다.
-- =====================================================================

alter table public.perf_grade add column if not exists "보고서등급" text;
alter table public.perf_grade add column if not exists "등급비고" text;

with t as (
  select g.id, tg."평가등급" as new_grade
    from public.perf_grade g
    join public.perf_trend_biz tb on public.perf_nk(tb."세부사업명") = public.perf_nk(g."세부사업명")
    join public.perf_trend_grade tg on tg."연번" = tb."연번" and tg.eval_year = g.eval_year
   where g.id in (281, 362, 371)
)
update public.perf_grade g
   set "보고서등급" = coalesce(g."보고서등급", g."평가등급"),
       "평가등급"   = t.new_grade,
       "등급비고"   = '성과평가 등급 추이 엑셀(19년~26년 개선필요사업 등급추이) 등급으로 바로잡음(2026-12-26)'
  from t
 where g.id = t.id and g."평가등급" is distinct from t.new_grade;

refresh materialized view public.perf_link;
