-- =====================================================================
--  biz_info 데이터 잠금 추가 (2026-12-27): biz_list_src (목록 원자료, id 기준 19,573행: 세부 8,601 · 내역 10,972)
--
--  data_lock_v3_sebu_patch.sql 과 같은 순서입니다. lock_v3_ddl · lock_v3_ddl2 가 lock_v3_* 트리거 생성을 막으므로
--  같은 트랜잭션 안에서 잠시 내리고 트리거를 단 뒤 바로 다시 올립니다(가드 함수는 그대로).
--  잠그기 전 마지막 변경: supabase/merge_list_sebu_patch.sql (biz_list_nae_src 합침, "단위" 열 추가).
--  잠근 뒤에도 새 연도·시트 행은 넣을 수 있습니다.
--  ※ 한 번만 실행하는 용도입니다. (2026-12-27 DB 적용 완료)
-- =====================================================================

drop event trigger if exists lock_v3_ddl;
drop event trigger if exists lock_v3_ddl2;

drop trigger if exists lock_v3_guard on public.biz_list_src;
drop trigger if exists lock_v3_truncate on public.biz_list_src;
create trigger lock_v3_guard before update or delete on public.biz_list_src
  for each row execute function public.data_lock_guard('id');
create trigger lock_v3_truncate before truncate on public.biz_list_src
  for each statement execute function public.data_lock_guard('id');
alter table public.biz_list_src enable always trigger lock_v3_guard;
alter table public.biz_list_src enable always trigger lock_v3_truncate;

create event trigger lock_v3_ddl on ddl_command_end
  when tag in ('CREATE FUNCTION', 'ALTER FUNCTION', 'CREATE TRIGGER', 'ALTER TRIGGER')
  execute function public.lock_v3_ddl_guard();
create event trigger lock_v3_ddl2 on ddl_command_end
  when tag in ('CREATE FUNCTION', 'ALTER FUNCTION', 'CREATE TRIGGER', 'ALTER TRIGGER')
  execute function public.lock_v3_ddl_guard2();
alter event trigger lock_v3_ddl enable always;
alter event trigger lock_v3_ddl2 enable always;

insert into public.data_lock_tables(tbl, key_col) values ('biz_list_src', 'id')
on conflict (tbl) do nothing;
insert into public.data_lock_frozen(tbl, key)
select 'biz_list_src', x.id::text from public.biz_list_src x
on conflict do nothing;
