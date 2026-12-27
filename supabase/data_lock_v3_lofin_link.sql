-- =====================================================================
--  biz_info 데이터 잠금 추가 (2026-12-27): biz_lofin_link (지자체 사업 ↔ 지방재정365 사업개요 연결, biz_id 기준 2,069행)
--
--  data_lock_v3_list_src.sql 과 같은 순서입니다. lock_v3_ddl · lock_v3_ddl2 가 lock_v3_* 트리거 생성을 막으므로
--  같은 트랜잭션 안에서 잠시 내리고 트리거를 단 뒤 바로 다시 올립니다(가드 함수는 그대로).
--  연결을 만든 SQL: supabase/biz_lofin_link.sql.
--  잠근 뒤에도 새 연도 연결 행은 넣을 수 있습니다. 이미 있는 연결은 고치거나 지울 수 없습니다.
--  ※ 한 번만 실행하는 용도입니다. (2026-12-27 DB 적용 완료)
-- =====================================================================

drop event trigger if exists lock_v3_ddl;
drop event trigger if exists lock_v3_ddl2;

drop trigger if exists lock_v3_guard on public.biz_lofin_link;
drop trigger if exists lock_v3_truncate on public.biz_lofin_link;
create trigger lock_v3_guard before update or delete on public.biz_lofin_link
  for each row execute function public.data_lock_guard('biz_id');
create trigger lock_v3_truncate before truncate on public.biz_lofin_link
  for each statement execute function public.data_lock_guard('biz_id');
alter table public.biz_lofin_link enable always trigger lock_v3_guard;
alter table public.biz_lofin_link enable always trigger lock_v3_truncate;

create event trigger lock_v3_ddl on ddl_command_end
  when tag in ('CREATE FUNCTION', 'ALTER FUNCTION', 'CREATE TRIGGER', 'ALTER TRIGGER')
  execute function public.lock_v3_ddl_guard();
create event trigger lock_v3_ddl2 on ddl_command_end
  when tag in ('CREATE FUNCTION', 'ALTER FUNCTION', 'CREATE TRIGGER', 'ALTER TRIGGER')
  execute function public.lock_v3_ddl_guard2();
alter event trigger lock_v3_ddl enable always;
alter event trigger lock_v3_ddl2 enable always;

insert into public.data_lock_tables(tbl, key_col) values ('biz_lofin_link', 'biz_id')
on conflict (tbl) do nothing;
insert into public.data_lock_frozen(tbl, key)
select 'biz_lofin_link', x.biz_id::text from public.biz_lofin_link x
on conflict do nothing;
