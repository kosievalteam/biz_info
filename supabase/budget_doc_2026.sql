-- 전부처 사업설명서 원문 파싱(budget_doc 및 하위 표 15개)에 2026년 문서를 더하기 위한 열·설명 정리
-- 적용: 2026-12-28 (migration budget_doc_2026)
--
-- 2026년 문서(docs 버킷 all_budget/2026, 8,581개)는 2027년과 서식이 다르다(옛 서식).
--   - 예산 총괄표에 국회 확정액(본예산)이 있다 → 확정 열 추가
--   - '8) 중기재정계획', '10) 향후 추진방향', '부처 건의사항' 항목이 있다 → 열 추가
-- 적재는 일회용 함수로 했고(저장소에 없음), 파서는 scratchpad에서 실행했다.

alter table public.budget_doc
  add column if not exists "확정" numeric,
  add column if not exists "중기재정계획" jsonb,
  add column if not exists "향후추진방향" text,
  add column if not exists "부처건의" text;

comment on table public.budget_doc is
  '전부처 사업설명서 원문 파싱 결과(사업 단위). 2027년 정부안(서식 2027·구서식)과 2026년 확정예산(서식 2026) 문서. 금액 백만원. 원문은 docs 버킷 all_budget/<연도>. all_biz 와 예산서키로 연결. 한 문서가 여러 세부사업에 같이 붙은 경우가 있어 합계는 대표=true 만 더할 것. 연도마다 서식이 달라 2026년 문서의 정부안 칸은 총괄표에 정부안 칸이 있을 때만 채워짐(대부분 요구안·확정으로 나옴)';
comment on column public.budget_doc."확정" is '2026년 문서: 예산 총괄표의 2026년 확정(본예산·조정안) 금액. 2027년 문서는 비어 있음(2027년 국회확정은 all_biz_confirm)';
comment on column public.budget_doc."정부안" is '예산 총괄표의 정부안 칸. 2027년 문서는 정부안, 2026년 문서는 총괄표에 정부안 칸이 있을 때만(없으면 비어 있음, 확정 열 참고)';
comment on column public.budget_doc."당년요구안" is '예산 총괄표의 부처 요구안';
comment on column public.budget_doc."중기재정계획" is '2026년 문서의 중기재정계획 표. {"계획기간":{"연도":금액}} 백만원';
comment on column public.budget_doc."향후추진방향" is '2026년 문서의 향후 추진방향 및 추진계획';
comment on column public.budget_doc."부처건의" is '2026년 문서의 부처 건의사항';

comment on table public.budget_doc_amount is
  '기능별(내역사업별)·비목별 예산 내역. 백만원. 2027년 문서면 전전년=2025, 전년=2026(집행은 7월말 기준), 정부안=2027 정부안. 2026년 문서면 전전년=2024, 전년=2025(대개 12월말 기준), 정부안 열=2026 확정예산, 그 밖의 칸(전년도 이월 제외 현액, 이월·불용 예상액, 실집행액)은 기타값. 행종류 합계 행 포함이므로 합산 시 제외할 것';
comment on table public.budget_doc_naeyeok is
  '사업 구조. 레벨 1 세부사업, 2 내역사업, 3 내내역사업. 백만원. 정부안 열 = 문서 연도 예산(2027년 문서는 정부안, 2026년 문서는 확정예산). 금액출처 하위합 = 원문이 비어 하위 합으로 채움';
comment on table public.budget_doc_calc is
  '내역사업별 산출 내역. 백만원. 내역사업명이 빈 행은 어느 내역인지 특정하지 못한 글. 2026년 문서의 전년예산·정부안은 머리줄의 "A → B" 금액이라 B가 요구액일 수 있음';
comment on table public.budget_doc_eval is
  '외부 평가·지적. 구분: 정부평가, 국회지적, 감사원등, 구서식(구분 없음), 후속조치·기타(2026년 문서). 등급은 결과 글이 등급 낱말로 시작할 때만(2026년 문서는 괄호·따옴표 안 등급 낱말)';
comment on table public.budget_doc_settle is '결산표. 백만원. 2027년 문서의 2026년은 7월말 기준. 2026년 문서는 2022~2025년, 이전용등 = 이·전용 + 예비비';

-- 표 안내(db_table_guide): 2026년 문서 반영
update public.db_table_guide set "묶음" = '5 2026·2027 사업설명서', updated_at = now() where "이름" like 'budget_doc%';
update public.db_table_guide set "기준_주의" = '2026년(확정예산, 서식 2026)·2027년(정부안) 문서. 합계는 대표=true만 사용. 2026년 금액은 확정 열' where "이름" = 'budget_doc';
update public.db_table_guide set "기준_주의" = '합계 행이 섞여 있으므로 행종류로 제외. 정부안 열 = 문서 연도 예산(2026년 문서는 확정). 전년 집행은 2027년 문서 7월말, 2026년 문서 대개 12월말' where "이름" = 'budget_doc_amount';
update public.db_table_guide set "기준_주의" = '2026년 문서는 2022~2025년, 2027년 문서의 2026년은 7월말 기준' where "이름" = 'budget_doc_settle';
update public.db_table_guide set "기준_주의" = '2026·2027년 전부처 성과지표. 2023~2025년은 budget_perf_indicator(중기 관련)에만 있음' where "이름" = 'budget_doc_perf';
