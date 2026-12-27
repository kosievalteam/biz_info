-- =====================================================================
--  성과평가 등급 추이 2019~2026년도 (2026-12-26)
--
--  원자료: 「19년~26년 개선필요사업 등급추이」 엑셀(시트 '2019-2026', 99개 세부사업).
--  2019~2026년도 평가에서 '미흡'(~2022 용어)·'개선필요'·'감액'을 1회 이상 받은 사업의 연도별 분야·등급입니다.
--  · perf_trend_biz   = 사업당 1행(연번, 세부사업ID, 부처, 예산/기금, 세부사업명, 시작·종료연도, 예산서코드,
--                       첫미흡연도, 미흡횟수, 제외사유). 이름·부처는 엑셀 원문 그대로입니다
--                       (예: '사회적기업지원_(과거)사회적기업진흥원운영지원', '산업통상자원부 (기후부 이관: 26년)').
--  · perf_trend_grade = 사업 × 평가연도당 1행(eval_year = 평가 연도: 엑셀 '24년 등급' = 2024년도 평가 = perf_grade.eval_year 2024).
--                       평가등급은 엑셀 원문 그대로(미흡·보통·우수·개선필요·감액, 끝 공백만 제거). 등급_현행 = 미흡 → 개선필요.
--  · perf_grade_trend = 두 테이블을 조인한 뷰.
--  · 2024~2026년도 156건을 perf_grade(평가 보고서 첫 쪽에서 추출한 값)와 대조: 153건 일치.
--    불일치 3건 — 무역보험기금출연 2026(엑셀 보통 / 보고서 우수), 스마트시티확산사업·종자산업활성화지원 2026
--    (엑셀 개선필요 / 보고서 감액). → 2026-12-26 엑셀 등급으로 수정(supabase/perf_grade_fix_trend.sql,
--    원래 값은 perf_grade."보고서등급"에 보존). 현재 2024~2026년도 대조 불일치 0건.
--  · 수정 잠금(2026-12-26): supabase/data_lock_v3_perf_trend.sql
--  · 웹앱 연결(2026-12-26): supabase/perf_trend_link.sql (사업 화면 성과평가 결과에 2019~2023년도 등급 추가).
--    개선필요 이력이 있는 사업만 수록한 자료이므로 해당 사업만 2019년도부터 이력이 표시됩니다(화면 안내문에 명시).
--  · 적재: 사업 99행, 등급 409행(2019~2026년도). 엑셀의 미흡횟수는 몬트리올의정서대응(2026 감액)만 감액을 집계하지 않아 1 차이.
--  · 등급 자료는 공개 저장소에 두지 않으므로 이 파일에는 적재문이 없습니다(DB에 직접 적재했습니다).
-- =====================================================================

create table if not exists public.perf_trend_biz (
  "연번"         integer primary key,
  "세부사업id"   text,
  "부처"         text not null,
  "예산기금"     text,
  "세부사업명"   text not null,
  "사업시작연도" text,
  "사업종료연도" text,
  "예산서코드"   text,
  "첫미흡연도"   integer,
  "미흡횟수"     integer,
  "제외사유"     text,
  loaded_at      timestamptz not null default now()
);

create table if not exists public.perf_trend_grade (
  "연번"     integer not null references public.perf_trend_biz("연번"),
  eval_year  integer not null,
  "분야"     text,
  "평가등급" text,
  primary key ("연번", eval_year)
);

create or replace view public.perf_grade_trend
with (security_invoker = true) as
select b."연번", b."세부사업id", b."부처", b."예산기금", b."세부사업명", b."사업시작연도", b."사업종료연도", b."예산서코드",
       g.eval_year, g.eval_year - 1 data_year, g."분야", g."평가등급",
       case g."평가등급" when '미흡' then '개선필요' else g."평가등급" end "등급_현행",
       b."첫미흡연도", b."미흡횟수", b."제외사유"
  from public.perf_trend_biz b join public.perf_trend_grade g using ("연번");

alter table public.perf_trend_biz enable row level security;
alter table public.perf_trend_grade enable row level security;
drop policy if exists perf_trend_biz_read on public.perf_trend_biz;
drop policy if exists perf_trend_grade_read on public.perf_trend_grade;
create policy perf_trend_biz_read on public.perf_trend_biz for select to authenticated using (true);
create policy perf_trend_grade_read on public.perf_trend_grade for select to authenticated using (true);
revoke all on public.perf_trend_biz, public.perf_trend_grade, public.perf_grade_trend from anon, authenticated;
grant select on public.perf_trend_biz, public.perf_trend_grade, public.perf_grade_trend to authenticated;
