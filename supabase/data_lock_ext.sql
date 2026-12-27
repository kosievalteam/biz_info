-- =====================================================================
--  biz_info 데이터 잠금 확장 (2026-12-22): 성과지표 테이블 2개
--    budget_perf_doc (예산서키) · budget_perf_indicator (id)
--
--  data_lock.sql 과 규칙이 같습니다.
--  · 잠금 시점에 있던 행은 UPDATE / DELETE 불가, 새 행 INSERT 는 가능
--  · TRUNCATE / ALTER TABLE / DROP 불가, 모든 계정에 적용(ENABLE ALWAYS)
--
--  data_lock.sql 의 이벤트 트리거가 data_lock_* 이름의 트리거·함수를 새로 생성하거나
--  변경하는 것을 막고 있으므로, 기존 함수는 그대로 두고 이름이 lock_ext_* 인 장치를 추가합니다.
--   - 행 가드는 기존 public.data_lock_guard() 를 그대로 사용합니다(트리거 이름만 lock_ext_*).
--   - 구조 변경·삭제 가드는 public.data_lock_tables 에 등록된 모든 테이블을 보호합니다.
--     향후 테이블을 추가로 잠글 때는 data_lock_tables·data_lock_frozen 에 등록하고
--     lock_ext_guard / lock_ext_truncate 트리거만 부착하면 됩니다(이 이벤트 트리거가 생성되기 전 순서로).
--     ※ 이후 잠근 테이블(central_chugyeong)은 lock_v3_* 트리거를 사용합니다: data_lock_v3.sql
--
--  잠금 해제(꼭 필요한 경우에만, SQL Editor 에서):
--    drop event trigger lock_ext_ddl;
--    drop event trigger lock_ext_drop;
--    drop trigger lock_ext_guard on public.<테이블>;
--    drop trigger lock_ext_truncate on public.<테이블>;
--  ※ 1회 실행용입니다.
-- =====================================================================

do $$
declare t record;
begin
  set local timezone to 'UTC';
  set local datestyle to 'ISO, MDY';
  set local extra_float_digits to '1';

  insert into public.data_lock_tables(tbl, key_col) values
    ('budget_perf_doc', '예산서키'),
    ('budget_perf_indicator', 'id')
  on conflict (tbl) do nothing;

  for t in select * from public.data_lock_tables where tbl in ('budget_perf_doc', 'budget_perf_indicator') loop
    execute format(
      'insert into public.data_lock_frozen(tbl, key) select %L, x.%I::text from public.%I x on conflict do nothing',
      t.tbl, t.key_col, t.tbl);
    execute format('drop trigger if exists lock_ext_guard on public.%I', t.tbl);
    execute format('drop trigger if exists lock_ext_truncate on public.%I', t.tbl);
    execute format(
      'create trigger lock_ext_guard before update or delete on public.%I
         for each row execute function public.data_lock_guard(%L)', t.tbl, t.key_col);
    execute format(
      'create trigger lock_ext_truncate before truncate on public.%I
         for each statement execute function public.data_lock_guard(%L)', t.tbl, t.key_col);
    execute format('alter table public.%I enable always trigger lock_ext_guard', t.tbl);
    execute format('alter table public.%I enable always trigger lock_ext_truncate', t.tbl);
  end loop;
end $$;

-- 구조 변경 가드: data_lock_tables 에 등록된 테이블의 ALTER TABLE, lock_ext_* 함수·트리거 교체 거부
create or replace function public.lock_ext_ddl_guard()
returns event_trigger
language plpgsql
set search_path = ''
as $$
declare r record;
begin
  for r in select * from pg_event_trigger_ddl_commands() loop
    if r.schema_name = 'public' and r.object_type = 'table'
       and exists (select 1 from public.data_lock_tables l where l.tbl = split_part(r.object_identity, '.', 2))
    then
      raise exception '잠긴 테이블 % 은(는) 구조를 바꿀 수 없습니다(%).', r.object_identity, r.command_tag
        using errcode = '42501';
    end if;
    if (r.object_type = 'function' and r.object_identity like 'public.lock\_ext\_%')
       or (r.object_type = 'trigger' and r.object_identity like 'lock\_ext\_%') then
      raise exception '잠금 장치 % 은(는) 바꿀 수 없습니다.', r.object_identity
        using errcode = '42501';
    end if;
  end loop;
end $$;

-- 삭제 가드: 등록된 테이블·lock_ext_* 트리거·함수 DROP 거부
create or replace function public.lock_ext_drop_guard()
returns event_trigger
language plpgsql
set search_path = ''
as $$
declare r record;
begin
  for r in select * from pg_event_trigger_dropped_objects() loop
    if (r.object_type = 'table' and r.schema_name = 'public'
          and exists (select 1 from public.data_lock_tables l where l.tbl = r.object_name))
       or (r.object_type = 'trigger' and r.object_identity like 'lock\_ext\_%')
       or (r.object_type = 'function' and r.object_identity like 'public.lock\_ext\_%')
    then
      raise exception '잠긴 객체 % (%) 은(는) 삭제할 수 없습니다.', r.object_identity, r.object_type
        using errcode = '42501';
    end if;
  end loop;
end $$;

revoke execute on function public.lock_ext_ddl_guard() from public, anon, authenticated;
revoke execute on function public.lock_ext_drop_guard() from public, anon, authenticated;

drop event trigger if exists lock_ext_ddl;
drop event trigger if exists lock_ext_drop;
create event trigger lock_ext_ddl on ddl_command_end
  when tag in ('ALTER TABLE', 'CREATE FUNCTION', 'ALTER FUNCTION', 'CREATE TRIGGER', 'ALTER TRIGGER')
  execute function public.lock_ext_ddl_guard();
create event trigger lock_ext_drop on sql_drop
  execute function public.lock_ext_drop_guard();
alter event trigger lock_ext_ddl enable always;
alter event trigger lock_ext_drop enable always;
