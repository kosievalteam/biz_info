-- =====================================================================
--  biz_info 데이터 잠금 확장 3 (2026-12-25): central_chugyeong (id)
--
--  data_lock.sql · data_lock_ext.sql 과 규칙이 같습니다.
--  · 잠금 시점에 있던 행은 UPDATE / DELETE 불가, 새 행 INSERT 는 가능
--  · TRUNCATE / ALTER TABLE / DROP 불가, 모든 계정에 적용(ENABLE ALWAYS)
--
--  앞선 이벤트 트리거가 data_lock_* · lock_ext_* 이름의 트리거·함수를 새로 만드는 것을 막고 있어,
--  이름이 lock_v3_* 인 트리거를 달고 그 트리거·함수를 지키는 이벤트 트리거를 따로 둡니다.
--   - 행 가드는 원래 public.data_lock_guard() 를 그대로 씁니다.
--   - 테이블 구조 변경·삭제는 data_lock_ext.sql 의 lock_ext_ddl / lock_ext_drop 이
--     data_lock_tables 에 등록된 테이블로 막습니다(그래서 등록은 맨 마지막에 합니다).
--
--  잠금 해제(정말 필요할 때만, SQL Editor 에서):
--    drop event trigger lock_v3_ddl;  drop event trigger lock_v3_ddl2;
--    drop event trigger lock_v3_drop; drop event trigger lock_v3_drop2;
--    drop event trigger lock_ext_ddl; drop event trigger lock_ext_drop;
--    drop trigger lock_v3_guard on public.central_chugyeong;
--    drop trigger lock_v3_truncate on public.central_chugyeong;
--  ※ 한 번만 실행하는 용도입니다.
-- =====================================================================

-- ① 행 가드 트리거(테이블 등록 전이라 ALTER TABLE 가능)
drop trigger if exists lock_v3_guard on public.central_chugyeong;
drop trigger if exists lock_v3_truncate on public.central_chugyeong;
create trigger lock_v3_guard before update or delete on public.central_chugyeong
  for each row execute function public.data_lock_guard('id');
create trigger lock_v3_truncate before truncate on public.central_chugyeong
  for each statement execute function public.data_lock_guard('id');
alter table public.central_chugyeong enable always trigger lock_v3_guard;
alter table public.central_chugyeong enable always trigger lock_v3_truncate;

-- ② 잠금 장치(data_lock_* · lock_ext_* · lock_v3_* 함수·트리거)와 등록 테이블의 교체·삭제 거부
--    같은 검사를 하는 함수를 두 개씩 두어 서로를 지킵니다. 하나뿐이면 그 함수를 빈 함수로
--    바꿔치기(create or replace)하거나 cascade 로 지울 때, 바뀐/지워진 함수가 자기 자신을 막지 못합니다.
--    (함수를 만들기 전에 이벤트 트리거를 먼저 내려야 새 함수 생성이 막히지 않습니다.)
drop event trigger if exists lock_v3_ddl;
drop event trigger if exists lock_v3_ddl2;
drop event trigger if exists lock_v3_drop;
drop event trigger if exists lock_v3_drop2;

create or replace function public.lock_v3_ddl_guard()
returns event_trigger
language plpgsql
set search_path = ''
as $$
declare r record;
begin
  for r in select * from pg_event_trigger_ddl_commands() loop
    if (r.object_type = 'function' and (r.object_identity like 'public.data\_lock\_%'
          or r.object_identity like 'public.lock\_ext\_%' or r.object_identity like 'public.lock\_v3\_%'))
       or (r.object_type = 'trigger' and (r.object_identity like 'data\_lock\_%'
          or r.object_identity like 'lock\_ext\_%' or r.object_identity like 'lock\_v3\_%')) then
      raise exception '잠금 장치 % 은(는) 바꿀 수 없습니다.', r.object_identity
        using errcode = '42501';
    end if;
  end loop;
end $$;

create or replace function public.lock_v3_ddl_guard2()
returns event_trigger
language plpgsql
set search_path = ''
as $$
declare r record;
begin
  for r in select * from pg_event_trigger_ddl_commands() loop
    if (r.object_type = 'function' and (r.object_identity like 'public.data\_lock\_%'
          or r.object_identity like 'public.lock\_ext\_%' or r.object_identity like 'public.lock\_v3\_%'))
       or (r.object_type = 'trigger' and (r.object_identity like 'data\_lock\_%'
          or r.object_identity like 'lock\_ext\_%' or r.object_identity like 'lock\_v3\_%')) then
      raise exception '잠금 장치 % 은(는) 바꿀 수 없습니다.', r.object_identity
        using errcode = '42501';
    end if;
  end loop;
end $$;

create or replace function public.lock_v3_drop_guard()
returns event_trigger
language plpgsql
set search_path = ''
as $$
declare r record;
begin
  for r in select * from pg_event_trigger_dropped_objects() loop
    if (r.object_type = 'table' and r.schema_name = 'public'
          and exists (select 1 from public.data_lock_tables l where l.tbl = r.object_name))
       or (r.object_type = 'function' and (r.object_identity like 'public.data\_lock\_%'
          or r.object_identity like 'public.lock\_ext\_%' or r.object_identity like 'public.lock\_v3\_%'))
       or (r.object_type = 'trigger' and (r.object_identity like 'data\_lock\_%'
          or r.object_identity like 'lock\_ext\_%' or r.object_identity like 'lock\_v3\_%')) then
      raise exception '잠긴 객체 % (%) 은(는) 삭제할 수 없습니다.', r.object_identity, r.object_type
        using errcode = '42501';
    end if;
  end loop;
end $$;

create or replace function public.lock_v3_drop_guard2()
returns event_trigger
language plpgsql
set search_path = ''
as $$
declare r record;
begin
  for r in select * from pg_event_trigger_dropped_objects() loop
    if (r.object_type = 'table' and r.schema_name = 'public'
          and exists (select 1 from public.data_lock_tables l where l.tbl = r.object_name))
       or (r.object_type = 'function' and (r.object_identity like 'public.data\_lock\_%'
          or r.object_identity like 'public.lock\_ext\_%' or r.object_identity like 'public.lock\_v3\_%'))
       or (r.object_type = 'trigger' and (r.object_identity like 'data\_lock\_%'
          or r.object_identity like 'lock\_ext\_%' or r.object_identity like 'lock\_v3\_%')) then
      raise exception '잠긴 객체 % (%) 은(는) 삭제할 수 없습니다.', r.object_identity, r.object_type
        using errcode = '42501';
    end if;
  end loop;
end $$;

revoke execute on function public.lock_v3_ddl_guard(), public.lock_v3_ddl_guard2(),
  public.lock_v3_drop_guard(), public.lock_v3_drop_guard2() from public, anon, authenticated;

create event trigger lock_v3_ddl on ddl_command_end
  when tag in ('CREATE FUNCTION', 'ALTER FUNCTION', 'CREATE TRIGGER', 'ALTER TRIGGER')
  execute function public.lock_v3_ddl_guard();
create event trigger lock_v3_ddl2 on ddl_command_end
  when tag in ('CREATE FUNCTION', 'ALTER FUNCTION', 'CREATE TRIGGER', 'ALTER TRIGGER')
  execute function public.lock_v3_ddl_guard2();
create event trigger lock_v3_drop on sql_drop execute function public.lock_v3_drop_guard();
create event trigger lock_v3_drop2 on sql_drop execute function public.lock_v3_drop_guard2();
alter event trigger lock_v3_ddl enable always;
alter event trigger lock_v3_ddl2 enable always;
alter event trigger lock_v3_drop enable always;
alter event trigger lock_v3_drop2 enable always;

-- ③ 등록·현재 행 동결(이후 ALTER / DROP TABLE 은 lock_ext_ddl / lock_ext_drop 이 거부)
insert into public.data_lock_tables(tbl, key_col) values ('central_chugyeong', 'id')
on conflict (tbl) do nothing;
insert into public.data_lock_frozen(tbl, key)
select 'central_chugyeong', x.id::text from public.central_chugyeong x
on conflict do nothing;
