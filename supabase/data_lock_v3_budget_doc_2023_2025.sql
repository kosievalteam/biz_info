-- =====================================================================
--  biz_info 데이터 잠금 추가 (2026-12-29): budget_doc 2023~2025년 행 (사업_id 기준 24,808행)
--
--  budget_doc 은 data_lock_v3_budget_doc_2026.sql 에서 이미 잠금 표로 등록했고 트리거도 달려 있으므로
--  잠글 행의 키만 더합니다. 잠근 뒤에도 새 행 추가는 됩니다. 2027년 행은 잠그지 않았습니다.
--  ※ 한 번만 실행하는 용도입니다. (2026-12-29 DB 적용 완료)
-- =====================================================================
insert into public.data_lock_frozen(tbl, key)
select 'budget_doc', x."사업_id"::text from public.budget_doc x where x.year between 2023 and 2025
on conflict do nothing;
