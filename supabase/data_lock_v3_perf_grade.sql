-- =====================================================================
--  biz_info 데이터 잠금 추가 (2026-12-26): perf_grade (성과평가 등급 2024~2026년도, id 기준 397행)
--
--  data_lock_v3_perf_trend.sql 과 같은 순서입니다. lock_v3_ddl · lock_v3_ddl2 가 lock_v3_* 트리거 생성을 막으므로
--  같은 트랜잭션 안에서 잠시 내리고 트리거를 단 뒤 바로 다시 올립니다(가드 함수는 그대로).
--  잠그기 전 마지막 변경: supabase/perf_grade_fix_trend.sql (3건 바로잡기, "보고서등급"·"등급비고" 열 추가).
--  잠근 뒤에도 perf_link REFRESH 는 됩니다(perf_link 는 잠기지 않음). perf_grade.sql 은 다시 실행할 수 없습니다.
--  ※ 한 번만 실행하는 용도입니다.
-- =====================================================================

drop event trigger if exists lock_v3_ddl;
drop event trigger if exists lock_v3_ddl2;

create trigger lock_v3_guard before update or delete on public.perf_grade
  for each row execute function public.data_lock_guard('id');
create trigger lock_v3_truncate before truncate on public.perf_grade
  for each statement execute function public.data_lock_guard('id');
alter table public.perf_grade enable always trigger lock_v3_guard;
alter table public.perf_grade enable always trigger lock_v3_truncate;

create event trigger lock_v3_ddl on ddl_command_end
  when tag in ('CREATE FUNCTION', 'ALTER FUNCTION', 'CREATE TRIGGER', 'ALTER TRIGGER')
  execute function public.lock_v3_ddl_guard();
create event trigger lock_v3_ddl2 on ddl_command_end
  when tag in ('CREATE FUNCTION', 'ALTER FUNCTION', 'CREATE TRIGGER', 'ALTER TRIGGER')
  execute function public.lock_v3_ddl_guard2();
alter event trigger lock_v3_ddl enable always;
alter event trigger lock_v3_ddl2 enable always;

insert into public.data_lock_tables(tbl, key_col) values ('perf_grade', 'id')
on conflict (tbl) do nothing;
insert into public.data_lock_frozen(tbl, key)
select 'perf_grade', x.id::text from public.perf_grade x
on conflict do nothing;
