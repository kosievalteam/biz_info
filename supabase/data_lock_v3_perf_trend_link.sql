-- =====================================================================
--  biz_info 데이터 잠금 추가 (2026-12-26): 성과평가 등급 추이 연결 뷰 perf_trend_link (구체화 뷰, 1,066행)
--
--  구체화 뷰는 행을 직접 UPDATE/DELETE/INSERT 할 수 없고 행 트리거도 달 수 없습니다.
--  내용 변경은 REFRESH MATERIALIZED VIEW, 구조 변경은 ALTER, 삭제는 DROP(… CASCADE 포함)으로만 가능합니다.
--  기존 잠금 장치(lock_ext_* · lock_v3_*)는 object_type 'table' 만 검사하므로, 구체화 뷰용 가드를 별도로 둡니다.
--    · lock_v3_mv_ddl  (ddl_command_end, 모든 명령) : data_lock_tables 에 등록된 public 테이블·구체화 뷰를
--                       대상으로 한 명령(REFRESH · ALTER · RENAME · 열 이름 변경 · COMMENT 등)을 차단합니다.
--                       객체 번호로 대조하고, 등록된 이름이 모두 남아 있는지도 확인합니다.
--                       → 기존 잠긴 테이블 14개의 허점(테이블·열 이름 변경은 통과)도 함께 차단합니다.
--    · lock_v3_mv_drop (sql_drop)                   : 등록된 구체화 뷰 DROP 을 차단합니다
--                       (DROP … CASCADE 로 perf_link · biz 등 원본 삭제 시 연쇄 삭제되는 경우 포함).
--  가드 함수 이름이 lock_v3_ 로 시작하므로 lock_v3_ddl(2) · lock_v3_drop(2) 가 함수 교체·삭제를 차단합니다.
--  두 이벤트 트리거가 lock_v3_* 함수 생성도 막으므로 같은 트랜잭션에서 일시 삭제했다가 재생성합니다.
--  data_lock_tables 에 key_col '*' 로 등록하고, 현재 행의 md5 를 data_lock_frozen 에 기록합니다(대조용).
--
--  ※ 잠금 후에는 biz 에 새 연도 행이 추가되어도 perf_trend_link 에 반영되지 않습니다(REFRESH 금지).
--     perf_grade.sql 의 'drop materialized view perf_link' 도 이 뷰가 의존하므로 실패합니다(perf_link REFRESH 는 가능).
--     해제 방법: drop event trigger lock_v3_mv_ddl; drop event trigger lock_v3_mv_drop; (이벤트 트리거 삭제는 가드가 차단하지 못합니다)
--  ※ 적용 기록: 마이그레이션 data_lock_v3_perf_trend_link(첫 판, 이름 대조) → data_lock_v3_mv_guard_oid(객체 번호 대조로 교체).
--     이 파일이 최종 판입니다. 1회 실행용입니다.
-- =====================================================================

drop event trigger if exists lock_v3_ddl;
drop event trigger if exists lock_v3_ddl2;

create or replace function public.lock_v3_mv_ddl_guard() returns event_trigger
language plpgsql set search_path to '' as $$
declare r record;
begin
  for r in select * from pg_event_trigger_ddl_commands() loop
    --  객체 번호(objid)로 대조합니다. 이름·object_type 으로 검사하면 열 이름 변경('table column')과
    --  구체화 뷰에 대한 ALTER TABLE 이 누락됩니다.
    if r.classid = 'pg_catalog.pg_class'::regclass and exists (
         select 1 from pg_catalog.pg_class c join public.data_lock_tables l on l.tbl = c.relname
          where c.oid = r.objid and c.relnamespace = 'public'::regnamespace and c.relkind in ('r', 'p', 'm')) then
      raise exception '잠긴 객체 % 은(는) 바꾸거나 다시 계산할 수 없습니다(%).', r.object_identity, r.command_tag
        using errcode = '42501';
    end if;
  end loop;
  --  이름 변경은 변경 후 이름으로 보고되므로, 등록된 이름이 모두 그대로 있는지 확인합니다.
  if exists (select 1 from public.data_lock_tables l where to_regclass('public.' || quote_ident(l.tbl)) is null) then
    raise exception '잠긴 테이블·구체화 뷰의 이름을 바꿀 수 없습니다.' using errcode = '42501';
  end if;
end $$;

create or replace function public.lock_v3_mv_drop_guard() returns event_trigger
language plpgsql set search_path to '' as $$
declare r record;
begin
  for r in select * from pg_event_trigger_dropped_objects() loop
    if r.object_type = 'materialized view' and r.schema_name = 'public'
       and exists (select 1 from public.data_lock_tables l where l.tbl = r.object_name) then
      raise exception '잠긴 객체 % (%) 은(는) 삭제할 수 없습니다.', r.object_identity, r.object_type
        using errcode = '42501';
    end if;
  end loop;
end $$;

create event trigger lock_v3_mv_ddl on ddl_command_end execute function public.lock_v3_mv_ddl_guard();
create event trigger lock_v3_mv_drop on sql_drop execute function public.lock_v3_mv_drop_guard();
alter event trigger lock_v3_mv_ddl enable always;
alter event trigger lock_v3_mv_drop enable always;

create event trigger lock_v3_ddl on ddl_command_end
  when tag in ('CREATE FUNCTION', 'ALTER FUNCTION', 'CREATE TRIGGER', 'ALTER TRIGGER')
  execute function public.lock_v3_ddl_guard();
create event trigger lock_v3_ddl2 on ddl_command_end
  when tag in ('CREATE FUNCTION', 'ALTER FUNCTION', 'CREATE TRIGGER', 'ALTER TRIGGER')
  execute function public.lock_v3_ddl_guard2();
alter event trigger lock_v3_ddl enable always;
alter event trigger lock_v3_ddl2 enable always;

insert into public.data_lock_tables(tbl, key_col) values ('perf_trend_link', '*')
on conflict (tbl) do nothing;
insert into public.data_lock_frozen(tbl, key)
select 'perf_trend_link', public.data_lock_key(x, '*') from public.perf_trend_link x
on conflict do nothing;
