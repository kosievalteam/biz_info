-- =====================================================================
--  biz_info 데이터 잠금 추가 (2026-12-26): 성과평가 등급 추이 테이블 2개
--    perf_trend_biz (연번, 99행) · perf_trend_grade (행 전체 md5, 409행)
--
--  data_lock_v3_sebu_budget.sql 과 같은 순서입니다. lock_v3_ddl · lock_v3_ddl2 가 lock_v3_* 트리거 생성을 막으므로
--  같은 트랜잭션 안에서 잠시 내리고 트리거를 단 뒤 바로 다시 올립니다(가드 함수는 그대로).
--  perf_trend_grade 는 기본키가 (연번, eval_year) 두 열이라 key_col '*'(행 전체 md5)로 동결합니다.
--  ※ 한 번만 실행하는 용도입니다.
-- =====================================================================

drop event trigger if exists lock_v3_ddl;
drop event trigger if exists lock_v3_ddl2;

create trigger lock_v3_guard before update or delete on public.perf_trend_biz
  for each row execute function public.data_lock_guard('연번');
create trigger lock_v3_truncate before truncate on public.perf_trend_biz
  for each statement execute function public.data_lock_guard('연번');
create trigger lock_v3_guard before update or delete on public.perf_trend_grade
  for each row execute function public.data_lock_guard('*');
create trigger lock_v3_truncate before truncate on public.perf_trend_grade
  for each statement execute function public.data_lock_guard('*');
alter table public.perf_trend_biz enable always trigger lock_v3_guard;
alter table public.perf_trend_biz enable always trigger lock_v3_truncate;
alter table public.perf_trend_grade enable always trigger lock_v3_guard;
alter table public.perf_trend_grade enable always trigger lock_v3_truncate;

create event trigger lock_v3_ddl on ddl_command_end
  when tag in ('CREATE FUNCTION', 'ALTER FUNCTION', 'CREATE TRIGGER', 'ALTER TRIGGER')
  execute function public.lock_v3_ddl_guard();
create event trigger lock_v3_ddl2 on ddl_command_end
  when tag in ('CREATE FUNCTION', 'ALTER FUNCTION', 'CREATE TRIGGER', 'ALTER TRIGGER')
  execute function public.lock_v3_ddl_guard2();
alter event trigger lock_v3_ddl enable always;
alter event trigger lock_v3_ddl2 enable always;

insert into public.data_lock_tables(tbl, key_col) values ('perf_trend_biz', '연번'), ('perf_trend_grade', '*')
on conflict (tbl) do nothing;
insert into public.data_lock_frozen(tbl, key)
select 'perf_trend_biz', x."연번"::text from public.perf_trend_biz x
on conflict do nothing;
insert into public.data_lock_frozen(tbl, key)
select 'perf_trend_grade', public.data_lock_key(x, '*') from public.perf_trend_grade x
on conflict do nothing;
