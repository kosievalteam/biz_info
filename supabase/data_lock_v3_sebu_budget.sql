-- =====================================================================
--  biz_info 데이터 잠금 추가 (2026-12-25): central_sebu_budget (id)
--    열린재정 총지출 세부사업 예산편성현황 2007~2027, 189,165행
--
--  data_lock_v3.sql 과 동일한 장치(lock_v3_guard / lock_v3_truncate 트리거, public.data_lock_guard)를 사용합니다.
--  lock_v3_ddl · lock_v3_ddl2 가 lock_v3_* 트리거의 신규 생성을 차단하므로,
--  같은 트랜잭션 안에서 두 이벤트 트리거를 일시 삭제하고, 트리거를 생성한 뒤 즉시 재생성합니다.
--  (가드 함수는 유지하고 이벤트 트리거만 재생성합니다.)
--  이후 테이블을 추가로 잠글 때도 이 파일과 같은 순서를 따릅니다.
--  ※ 1회 실행용입니다. (2026-12-25 DB 적용 완료: 189,165행 동결)
-- =====================================================================

drop event trigger if exists lock_v3_ddl;
drop event trigger if exists lock_v3_ddl2;

drop trigger if exists lock_v3_guard on public.central_sebu_budget;
drop trigger if exists lock_v3_truncate on public.central_sebu_budget;
create trigger lock_v3_guard before update or delete on public.central_sebu_budget
  for each row execute function public.data_lock_guard('id');
create trigger lock_v3_truncate before truncate on public.central_sebu_budget
  for each statement execute function public.data_lock_guard('id');
alter table public.central_sebu_budget enable always trigger lock_v3_guard;
alter table public.central_sebu_budget enable always trigger lock_v3_truncate;

create event trigger lock_v3_ddl on ddl_command_end
  when tag in ('CREATE FUNCTION', 'ALTER FUNCTION', 'CREATE TRIGGER', 'ALTER TRIGGER')
  execute function public.lock_v3_ddl_guard();
create event trigger lock_v3_ddl2 on ddl_command_end
  when tag in ('CREATE FUNCTION', 'ALTER FUNCTION', 'CREATE TRIGGER', 'ALTER TRIGGER')
  execute function public.lock_v3_ddl_guard2();
alter event trigger lock_v3_ddl enable always;
alter event trigger lock_v3_ddl2 enable always;

-- 등록 및 현재 행 동결(이후 ALTER / DROP TABLE 은 lock_ext_ddl / lock_ext_drop · lock_v3_drop* 이 거부)
insert into public.data_lock_tables(tbl, key_col) values ('central_sebu_budget', 'id')
on conflict (tbl) do nothing;
insert into public.data_lock_frozen(tbl, key)
select 'central_sebu_budget', x.id::text from public.central_sebu_budget x
on conflict do nothing;
