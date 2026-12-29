-- =====================================================================
--  budget_doc 하나로 합치기 (2026-12-29)
--  하위 표 15개(budget_doc_*)를 budget_doc 의 jsonb 목록 열로 옮기고 하위 표를 지웁니다.
--  한 행 = 한 사업(예산서 파일 안 사업 하나). 목록 원소에는 원래 표의 열이 그대로 들어 있고
--  사업_id·행 id 는 뺐습니다(구조_id·상위_id·지표_id 는 남김: 내역구조와 다른 목록을 잇는 값).
--  펼쳐 볼 때: select d."사업_id", e.* from budget_doc d, jsonb_to_recordset(d."예산내역") as e("항목명" text, "정부안" numeric, ...)
-- =====================================================================
alter table public.budget_doc
  add column if not exists "내역구조" jsonb,      -- ← budget_doc_naeyeok
  add column if not exists "예산내역" jsonb,      -- ← budget_doc_amount
  add column if not exists "시행기관" jsonb,      -- ← budget_doc_agency
  add column if not exists "사업내용" jsonb,      -- ← budget_doc_content
  add column if not exists "산출근거" jsonb,      -- ← budget_doc_calc
  add column if not exists "근거법령" jsonb,      -- ← budget_doc_law
  add column if not exists "경위" jsonb,          -- ← budget_doc_history
  add column if not exists "연도별사업비" jsonb,  -- ← budget_doc_yearly
  add column if not exists "지원기관" jsonb,      -- ← budget_doc_support
  add column if not exists "성과지표" jsonb,      -- ← budget_doc_perf
  add column if not exists "실적" jsonb,          -- ← budget_doc_result
  add column if not exists "평가지적" jsonb,      -- ← budget_doc_eval
  add column if not exists "결산" jsonb,          -- ← budget_doc_settle
  add column if not exists "결산사유" jsonb,      -- ← budget_doc_settle_note
  add column if not exists "확인필요" jsonb;      -- ← budget_doc_check

-- 옮기기 (표마다, 정렬 순서 유지). 실제로는 표·연도별로 나눠 실행했습니다.
-- update budget_doc d set "내역구조" = x.j from (select "사업_id", jsonb_agg(to_jsonb(t) - '사업_id' order by "정렬경로", "구조_id") j from budget_doc_naeyeok t group by 1) x where x."사업_id" = d."사업_id";
-- update budget_doc d set "예산내역" = x.j from (select "사업_id", jsonb_agg(to_jsonb(t) - '사업_id' - 'id' order by "구분", "행순번", id) j from budget_doc_amount t group by 1) x where x."사업_id" = d."사업_id";
-- … 나머지 표도 같은 방식(- 'id' - '사업_id', 순번·연도·id 순)

-- 확인: 표 15개 모두 원래 행 수 = 목록 원소 수 (예: 예산내역 203,253 = budget_doc_amount 203,253)
drop table public.budget_doc_naeyeok, public.budget_doc_amount, public.budget_doc_agency, public.budget_doc_content,
  public.budget_doc_calc, public.budget_doc_law, public.budget_doc_history, public.budget_doc_yearly, public.budget_doc_support,
  public.budget_doc_perf, public.budget_doc_result, public.budget_doc_eval, public.budget_doc_settle, public.budget_doc_settle_note,
  public.budget_doc_check;

comment on table public.budget_doc is
  '전부처 재정사업 사업설명서(예산서) 파싱 결과. 한 행 = 예산서 파일 안 사업 하나. 금액 백만원. 같은 내용 문서는 중복묶음으로 묶고 대표=true 하나만 합산에 씀. 2027년은 정부안, 2026년 이하는 확정예산 문서(확정 열). 세부 내용은 jsonb 목록 열(내역구조·예산내역·산출근거 등)에 들어 있음';
comment on column public.budget_doc."서식" is '문서 서식: 연도(전체 서식), 간이(번호 붙은 짧은 설명서: 코드·총괄·목적·근거·주요내용·집행절차만), 기타(사업명 표를 찾지 못함)';
comment on column public.budget_doc."내역구조" is '사업 구조 목록. 원소: 구조_id, 상위_id, 레벨(1 세부·2 내역·3 내내역), 순번, 정렬경로, 사업명, 정부안(문서 연도 예산: 2027 정부안, 그 밖 확정), 금액출처';
comment on column public.budget_doc."예산내역" is '기능별(내역사업별)·비목별 예산 내역. 원소: 구조_id, 구분(기능별/비목별/기능비목별), 행순번, 행종류(합계 포함 — 합산 시 제외), 항목명, 비목코드, 전전년·전년 예산/현액/집행(/이월/불용), 정부안(문서 연도 예산), 기타값';
comment on column public.budget_doc."시행기관" is '소관부처·시행주체 목록. 원소: 구조_id, 순번, 내역사업명, 구분, 기관명, 부서명';
comment on column public.budget_doc."사업내용" is '사업목적·내용. 원소: 구조_id, 사업명, 목적, 내용';
comment on column public.budget_doc."산출근거" is '내역사업별 산출 내역. 원소: 구조_id, 순번, 내역사업명, 전년예산, 정부안, 증감액, 머리줄, 설명, 산출근거, 원문';
comment on column public.budget_doc."근거법령" is '근거 법령. 원소: 순번, 법령명, 조번호, 조제목, 원문';
comment on column public.budget_doc."경위" is '추진경위 항목. 원소: 순번, 시점, 연도, 월, 내용 (전체 글은 추진경위 열)';
comment on column public.budget_doc."연도별사업비" is '최근 5년 투입 사업비. 원소: 연도, 사업비, 원문';
comment on column public.budget_doc."지원기관" is '보조·출연 등 지원 기관·비율. 원소: 구조_id, 내역사업명, 구분, 기관명, 지원금액, 지원비율, 법적근거';
comment on column public.budget_doc."성과지표" is '성과지표. 원소: 지표_id, 순번, 지표명, 단위, 측정산식, 목표치근거, 자료수집, 비고, 값(연도별 목표·실적)';
comment on column public.budget_doc."실적" is '연도별 사업 실적. 원소: 연도, 연도_원문, 내용';
comment on column public.budget_doc."평가지적" is '외부 평가·지적. 원소: 구분(정부평가·국회지적·감사원등·후속조치·기타), 순번, 평가지적명, 연도, 의견_지적, 결과_조치, 등급, 원문';
comment on column public.budget_doc."결산" is '결산표. 원소: 연도, 본예산, 추경, 전년도이월, 이전용등, 예산현액, 집행액, 집행률, 다음연도이월, 불용액. 2027년 문서의 2026년은 7월말 기준';
comment on column public.budget_doc."결산사유" is '이월·불용 등 사유. 원소: 연도, 유형, 금액, 사유';
comment on column public.budget_doc."확인필요" is '문서 안 숫자 불일치 표시(값은 고치지 않음). 원소: 규칙코드, 규칙, 대상, 기대값, 실제값, 비고';

delete from public.db_table_guide where "이름" like 'budget\_doc\_%';
update public.db_table_guide set "묶음" = '5 사업설명서', "기준_주의" = '2023~2027년 전부처 사업설명서. 합계는 대표=true만. 2027 정부안, 그 밖 확정 열. 세부 내용은 jsonb 목록 열', "연결열" = '예산서키 → all_biz', updated_at = now() where "이름" = 'budget_doc';
