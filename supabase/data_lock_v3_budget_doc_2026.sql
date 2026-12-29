-- =====================================================================
--  biz_info 데이터 잠금 추가 (2026-12-29): budget_doc 2026년 행 (사업_id 기준 8,620행)
--
--  data_lock_v3_lofin_link.sql 과 같은 순서입니다. lock_v3_ddl · lock_v3_ddl2 가 lock_v3_* 트리거 생성을 막으므로
--  같은 트랜잭션 안에서 잠시 내리고 트리거를 단 뒤 바로 다시 올립니다(가드 함수는 그대로).
--  budget_doc 은 하위 표 15개를 합친 표입니다(budget_doc_merge.sql). 잠그는 것은 year = 2026 행만이고,
--  다른 연도 행은 지금처럼 고칠 수 있습니다. 새 행 추가는 언제나 됩니다.
--  ※ 표를 등록하면 lock_ext_ddl 이 budget_doc 의 구조 변경(ALTER TABLE)도 막습니다.
--  ※ 한 번만 실행하는 용도입니다. (2026-12-29 DB 적용 완료)
-- =====================================================================

drop event trigger if exists lock_v3_ddl;
drop event trigger if exists lock_v3_ddl2;

drop trigger if exists lock_v3_guard on public.budget_doc;
drop trigger if exists lock_v3_truncate on public.budget_doc;
create trigger lock_v3_guard before update or delete on public.budget_doc
  for each row execute function public.data_lock_guard('사업_id');
create trigger lock_v3_truncate before truncate on public.budget_doc
  for each statement execute function public.data_lock_guard('사업_id');
alter table public.budget_doc enable always trigger lock_v3_guard;
alter table public.budget_doc enable always trigger lock_v3_truncate;

create event trigger lock_v3_ddl on ddl_command_end
  when tag in ('CREATE FUNCTION', 'ALTER FUNCTION', 'CREATE TRIGGER', 'ALTER TRIGGER')
  execute function public.lock_v3_ddl_guard();
create event trigger lock_v3_ddl2 on ddl_command_end
  when tag in ('CREATE FUNCTION', 'ALTER FUNCTION', 'CREATE TRIGGER', 'ALTER TRIGGER')
  execute function public.lock_v3_ddl_guard2();
alter event trigger lock_v3_ddl enable always;
alter event trigger lock_v3_ddl2 enable always;

insert into public.data_lock_tables(tbl, key_col) values ('budget_doc', '사업_id')
on conflict (tbl) do nothing;
insert into public.data_lock_frozen(tbl, key)
select 'budget_doc', x."사업_id"::text from public.budget_doc x where x.year = 2026
on conflict do nothing;
