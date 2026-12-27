-- =====================================================================
--  열린재정 '세출 세목 예산편성현황(추경포함)' 원자료 → chugyeong_central_semok (2026-12-19)
--
--  · 파일: 세출_세목_예산편성현황추경포함_20261218211810.csv (사용자가 열린재정에서 2026-12-18 내려받음)
--    36,527행 · 2026년 1차 추경 · 일반회계·특별회계 33개(기금 없음) · 소관 62개 · 금액 천원
--    합계: 본예산 624조 7,769억 · 추경정부안 652조 8,442억 · 추경국회확정 652조 9,727억
--  · 적재 방법: 이 테이블을 만든 뒤 일회용 security definer 함수(토큰 해시 확인)로
--    CSV를 3,000행씩 REST(rpc)로 적재하고, 완료 후 함수와 토큰 테이블을 삭제했습니다.
--    재적재 시에는 같은 방식으로 함수를 임시로 만들거나 SQL Editor 의 CSV 가져오기를 사용합니다.
--  · 세부사업 단위 합계와 기금 보완은 supabase/central_chugyeong.sql 에서 생성합니다.
-- =====================================================================

create table if not exists public.chugyeong_central_semok (
  id               bigint generated always as identity primary key,
  "행번호"          integer,                 -- 원자료 No.
  "회계년도"        integer not null,
  "추경차수"        integer not null,
  "소관코드"        text, "소관명" text,
  "회계코드"        text, "회계명" text, "계정" text,
  "분야코드"        text, "분야명" text, "부문코드" text, "부문명" text,
  "프로그램코드"     text, "프로그램명" text,
  "단위사업코드"     text, "단위사업명" text,
  "세부사업코드"     text, "세부사업명" text,
  "목명" text, "세목명" text, "경비구분" text, "지출구분" text,
  "본예산"          bigint,   -- 천원
  "추경정부안"       bigint,   -- 천원
  "추경정부안외화"    numeric,  -- 달러
  "추경국회확정"     bigint,   -- 천원
  "추경국회확정외화"  numeric,  -- 달러
  "원자료"          text not null default '열린재정 세출 세목 예산편성현황(추경포함) 20261218211810.csv',
  loaded_at        timestamptz not null default now()
);
create index if not exists chugyeong_central_semok_k
  on public.chugyeong_central_semok ("회계년도","추경차수","소관코드","회계코드","세부사업코드");

alter table public.chugyeong_central_semok enable row level security;
drop policy if exists chugyeong_central_semok_read on public.chugyeong_central_semok;
create policy chugyeong_central_semok_read on public.chugyeong_central_semok for select to authenticated using (true);
revoke all on public.chugyeong_central_semok from anon, authenticated;
grant select on public.chugyeong_central_semok to authenticated;
comment on table public.chugyeong_central_semok is
  '열린재정 세출 세목 예산편성현황(추경포함) 원자료(천원). 2026년 1차 추경. 2026-12-18 사용자 내려받음';
