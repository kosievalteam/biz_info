-- =====================================================================
--  biz_info 데이터 잠금 (2026-12-08 기준)
--
--  · 잠금 시점에 이미 있던 행은 UPDATE / DELETE 불가
--  · 새 행 INSERT 는 가능, 새로 추가한 행은 이후에도 수정·삭제 가능
--  · 잠긴 테이블의 TRUNCATE / ALTER TABLE / DROP 불가 (새 테이블 생성은 가능)
--  · postgres·service_role·SQL Editor 를 포함한 모든 계정에 적용
--    (session_replication_role = replica 로도 우회되지 않도록 ENABLE ALWAYS)
--
--  잠긴 행 목록은 public.data_lock_frozen 에 저장됩니다.
--   - id 가 있는 테이블은 기본키 값으로,
--   - 기본키가 없는 biz_sunset·biz_transfer 는 행 전체의 md5 로 식별합니다.
--  data_lock_frozen 에 INSERT 하면 행을 추가로 잠글 수 있습니다(해제는 불가).
--
--  잠금 해제(꼭 필요한 경우에만, SQL Editor 에서):
--    drop event trigger data_lock_ddl;
--    drop event trigger data_lock_drop;
--    -- 이어서 해제할 테이블별로(테이블 전체가 해제됩니다):
--    drop trigger data_lock_guard on public.<테이블>;
--    drop trigger data_lock_truncate on public.<테이블>;
--  ※ 이 파일은 1회 실행용입니다. 잠금 이후에는 재실행해도 차단됩니다.
-- =====================================================================

-- 잠글 테이블 목록과 행 식별 방식('*' = 행 전체 md5)
create table if not exists public.data_lock_tables (
  tbl       text primary key,
  key_col   text not null,
  locked_at timestamptz not null default now()
);

create table if not exists public.data_lock_frozen (
  tbl text not null,
  key text not null,
  primary key (tbl, key)
);

alter table public.data_lock_tables enable row level security;
alter table public.data_lock_frozen enable row level security;
revoke all on public.data_lock_tables, public.data_lock_frozen from anon, authenticated;

-- 행 식별값 계산(타임존·날짜형식을 고정해 md5 가 세션 설정의 영향을 받지 않도록)
create or replace function public.data_lock_key(r anyelement, key_col text)
returns text
language plpgsql stable
set timezone to 'UTC'
set datestyle to 'ISO, MDY'
set extra_float_digits to '1'
as $$
declare k text;
begin
  if key_col = '*' then
    return md5(r::text);
  end if;
  execute format('select ($1).%I::text', key_col) into k using r;
  return k;
end $$;

-- 행 단위 가드: 잠긴 행이면 UPDATE/DELETE 거부, TRUNCATE 는 항상 거부
create or replace function public.data_lock_guard()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare k text;
begin
  if tg_op = 'TRUNCATE' then
    raise exception '잠긴 테이블 %.% 은(는) TRUNCATE 할 수 없습니다.', tg_table_schema, tg_table_name
      using errcode = '42501';
  end if;

  k := public.data_lock_key(old, tg_argv[0]);
  if exists (select 1 from public.data_lock_frozen f where f.tbl = tg_table_name and f.key = k) then
    raise exception '잠긴 데이터입니다: %.% (key=%) 는 % 할 수 없습니다. 새 행 추가만 가능합니다.',
      tg_table_schema, tg_table_name, left(k, 40), tg_op
      using errcode = '42501';
  end if;

  if tg_op = 'DELETE' then return old; end if;
  return new;
end $$;

-- 잠금 목록 자체는 추가만 가능
create or replace function public.data_lock_frozen_guard()
returns trigger
language plpgsql
as $$
begin
  raise exception '잠금 목록(data_lock_*)은 추가만 가능합니다. % 할 수 없습니다.', tg_op
    using errcode = '42501';
end $$;

revoke execute on function public.data_lock_key(anyelement, text) from public, anon, authenticated;
revoke execute on function public.data_lock_guard() from public, anon, authenticated;
revoke execute on function public.data_lock_frozen_guard() from public, anon, authenticated;

-- 대상 테이블 등록 + 현재 행 잠금 + 트리거 부착
do $$
declare
  t record;
begin
  set local timezone to 'UTC';
  set local datestyle to 'ISO, MDY';
  set local extra_float_digits to '1';

  insert into public.data_lock_tables(tbl, key_col) values
    ('biz', 'id'),
    ('all_biz', 'id'),
    ('biz_struct', 'id'),
    ('gonggo', 'id'),
    ('biz_embedding', 'unit_key'),
    ('biz_transfer_manual', 'id'),
    ('biz_sunset', '*'),
    ('biz_transfer', '*')
  on conflict (tbl) do nothing;

  for t in select * from public.data_lock_tables loop
    if t.key_col = '*' then
      execute format(
        'insert into public.data_lock_frozen(tbl, key) select %L, md5(x::text) from public.%I x on conflict do nothing',
        t.tbl, t.tbl);
    else
      execute format(
        'insert into public.data_lock_frozen(tbl, key) select %L, x.%I::text from public.%I x on conflict do nothing',
        t.tbl, t.key_col, t.tbl);
    end if;

    execute format('drop trigger if exists data_lock_guard on public.%I', t.tbl);
    execute format('drop trigger if exists data_lock_truncate on public.%I', t.tbl);
    execute format(
      'create trigger data_lock_guard before update or delete on public.%I
         for each row execute function public.data_lock_guard(%L)', t.tbl, t.key_col);
    execute format(
      'create trigger data_lock_truncate before truncate on public.%I
         for each statement execute function public.data_lock_guard(%L)', t.tbl, t.key_col);
    execute format('alter table public.%I enable always trigger data_lock_guard', t.tbl);
    execute format('alter table public.%I enable always trigger data_lock_truncate', t.tbl);
  end loop;
end $$;

drop trigger if exists data_lock_frozen_guard on public.data_lock_frozen;
create trigger data_lock_frozen_guard before update or delete on public.data_lock_frozen
  for each row execute function public.data_lock_frozen_guard();
create trigger data_lock_frozen_truncate before truncate on public.data_lock_frozen
  for each statement execute function public.data_lock_frozen_guard();
alter table public.data_lock_frozen enable always trigger data_lock_frozen_guard;
alter table public.data_lock_frozen enable always trigger data_lock_frozen_truncate;

drop trigger if exists data_lock_tables_guard on public.data_lock_tables;
create trigger data_lock_tables_guard before update or delete on public.data_lock_tables
  for each row execute function public.data_lock_frozen_guard();
create trigger data_lock_tables_truncate before truncate on public.data_lock_tables
  for each statement execute function public.data_lock_frozen_guard();
alter table public.data_lock_tables enable always trigger data_lock_tables_guard;
alter table public.data_lock_tables enable always trigger data_lock_tables_truncate;

-- 구조 변경 가드: 잠긴 테이블의 ALTER TABLE, 잠금 함수 교체 거부
create or replace function public.data_lock_ddl_guard()
returns event_trigger
language plpgsql
as $$
declare r record;
begin
  for r in select * from pg_event_trigger_ddl_commands() loop
    if r.schema_name = 'public'
       and r.object_type = 'table'
       and split_part(r.object_identity, '.', 2) in (
         'biz','all_biz','biz_struct','gonggo','biz_embedding','biz_transfer_manual',
         'biz_sunset','biz_transfer','data_lock_tables','data_lock_frozen')
    then
      raise exception '잠긴 테이블 % 은(는) 구조를 바꿀 수 없습니다(%).', r.object_identity, r.command_tag
        using errcode = '42501';
    end if;
    if r.object_type = 'function' and r.object_identity like 'public.data\_lock\_%' then
      raise exception '잠금 함수 % 은(는) 바꿀 수 없습니다.', r.object_identity
        using errcode = '42501';
    end if;
    if r.object_type = 'trigger' and r.object_identity like 'data\_lock\_%' then
      raise exception '잠금 트리거 % 은(는) 바꿀 수 없습니다.', r.object_identity
        using errcode = '42501';
    end if;
  end loop;
end $$;

-- 삭제 가드: 잠긴 테이블·잠금 트리거·잠금 함수 DROP 거부
create or replace function public.data_lock_drop_guard()
returns event_trigger
language plpgsql
as $$
declare r record;
begin
  for r in select * from pg_event_trigger_dropped_objects() loop
    if (r.object_type = 'table' and r.schema_name = 'public' and r.object_name in (
          'biz','all_biz','biz_struct','gonggo','biz_embedding','biz_transfer_manual',
          'biz_sunset','biz_transfer','data_lock_tables','data_lock_frozen'))
       or (r.object_type = 'trigger' and r.object_identity like 'data\_lock\_%')
       or (r.object_type = 'function' and r.object_identity like 'public.data\_lock\_%')
    then
      raise exception '잠긴 객체 % (%) 은(는) 삭제할 수 없습니다.', r.object_identity, r.object_type
        using errcode = '42501';
    end if;
  end loop;
end $$;

drop event trigger if exists data_lock_ddl;
drop event trigger if exists data_lock_drop;
create event trigger data_lock_ddl on ddl_command_end
  when tag in ('ALTER TABLE', 'CREATE FUNCTION', 'ALTER FUNCTION', 'CREATE TRIGGER', 'ALTER TRIGGER')
  execute function public.data_lock_ddl_guard();
create event trigger data_lock_drop on sql_drop
  execute function public.data_lock_drop_guard();
alter event trigger data_lock_ddl enable always;
alter event trigger data_lock_drop enable always;
