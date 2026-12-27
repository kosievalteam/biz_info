-- =====================================================================
--  biz_info 데이터 잠금 추가 (2026-12-27): 2022년 중앙부처 내역 보충 표 2개
--    biz_nae_fix  (id 기준, 내역 바로잡기·추가 7행)
--    biz_nae_fill (biz_id 기준, 내역목적·산출근거 보충 67행)
--
--  data_lock_v3_perf_grade.sql 과 같은 순서입니다. lock_v3_ddl · lock_v3_ddl2 가 lock_v3_* 트리거 생성을 막으므로
--  같은 트랜잭션 안에서 잠시 내리고 트리거를 단 뒤 바로 다시 올립니다(가드 함수는 그대로).
--  뷰 biz_nae 는 잠그지 않습니다(표가 잠겨 있으니 보이는 값은 바뀌지 않음). 새 행 추가는 됩니다.
--  biz_nae_2022.sql 의 1) 적재문은 이미 넣은 행을 건너뛰므로 다시 실행해도 막히지 않지만, 2) 보충 적재는 다시 할 수 없습니다.
--  ※ 한 번만 실행하는 용도입니다. (2026-12-27 DB 적용 완료)
-- =====================================================================

drop event trigger if exists lock_v3_ddl;
drop event trigger if exists lock_v3_ddl2;

drop trigger if exists lock_v3_guard on public.biz_nae_fix;
drop trigger if exists lock_v3_truncate on public.biz_nae_fix;
create trigger lock_v3_guard before update or delete on public.biz_nae_fix
  for each row execute function public.data_lock_guard('id');
create trigger lock_v3_truncate before truncate on public.biz_nae_fix
  for each statement execute function public.data_lock_guard('id');
alter table public.biz_nae_fix enable always trigger lock_v3_guard;
alter table public.biz_nae_fix enable always trigger lock_v3_truncate;

drop trigger if exists lock_v3_guard on public.biz_nae_fill;
drop trigger if exists lock_v3_truncate on public.biz_nae_fill;
create trigger lock_v3_guard before update or delete on public.biz_nae_fill
  for each row execute function public.data_lock_guard('biz_id');
create trigger lock_v3_truncate before truncate on public.biz_nae_fill
  for each statement execute function public.data_lock_guard('biz_id');
alter table public.biz_nae_fill enable always trigger lock_v3_guard;
alter table public.biz_nae_fill enable always trigger lock_v3_truncate;

create event trigger lock_v3_ddl on ddl_command_end
  when tag in ('CREATE FUNCTION', 'ALTER FUNCTION', 'CREATE TRIGGER', 'ALTER TRIGGER')
  execute function public.lock_v3_ddl_guard();
create event trigger lock_v3_ddl2 on ddl_command_end
  when tag in ('CREATE FUNCTION', 'ALTER FUNCTION', 'CREATE TRIGGER', 'ALTER TRIGGER')
  execute function public.lock_v3_ddl_guard2();
alter event trigger lock_v3_ddl enable always;
alter event trigger lock_v3_ddl2 enable always;

insert into public.data_lock_tables(tbl, key_col) values ('biz_nae_fix', 'id'), ('biz_nae_fill', 'biz_id')
on conflict (tbl) do nothing;
insert into public.data_lock_frozen(tbl, key)
select 'biz_nae_fix', x.id::text from public.biz_nae_fix x
union all
select 'biz_nae_fill', x.biz_id::text from public.biz_nae_fill x
on conflict do nothing;
