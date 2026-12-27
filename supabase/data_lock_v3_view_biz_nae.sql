-- =====================================================================
--  biz_info 데이터 잠금 추가 (2026-12-27): 내역사업 뷰 biz_nae (일반 뷰, 13,322행)
--
--  일반 뷰는 행을 저장하지 않으므로, 잠금은 뷰 정의를 바꾸거나 지우지 못하게 하는 것입니다.
--    · 막는 것: CREATE OR REPLACE VIEW · ALTER VIEW(이름·열 이름·옵션) · COMMENT · DROP VIEW(… CASCADE 연쇄 삭제 포함)
--    · 뷰가 읽는 biz · biz_nae_fix · biz_nae_fill 은 이미 잠겨 있어 기존 행 수정·삭제가 막힙니다.
--      세 표에 새 행을 넣으면(허용) 뷰 결과에도 그 행이 더해집니다.
--  구체화 뷰용 가드(lock_v3_mv_ddl · lock_v3_mv_drop, data_lock_v3_perf_trend_link.sql)가
--  relkind 'r','p','m' 과 object_type 'materialized view' 만 보던 것을 일반 뷰('v', 'view')까지 넓힙니다.
--  가드 함수 교체는 lock_v3_ddl(2) 가 막으므로 같은 트랜잭션에서 잠시 내렸다가 다시 올립니다.
--  data_lock_tables 에 key_col '*' 로 등록하고, 현재 뷰 행의 md5 를 data_lock_frozen 에 기록합니다(대조용).
--  ※ 한 번만 실행하는 용도입니다. (2026-12-27 DB 적용 완료)
-- =====================================================================

drop event trigger if exists lock_v3_ddl;
drop event trigger if exists lock_v3_ddl2;

create or replace function public.lock_v3_mv_ddl_guard() returns event_trigger
language plpgsql set search_path to '' as $$
declare r record;
begin
  for r in select * from pg_event_trigger_ddl_commands() loop
    --  객체 번호(objid)로 대조합니다. 이름·object_type 으로 보면 열 이름 바꾸기('table column')와
    --  구체화 뷰·뷰에 쓴 ALTER TABLE 이 빠져나갑니다.
    if r.classid = 'pg_catalog.pg_class'::regclass and exists (
         select 1 from pg_catalog.pg_class c join public.data_lock_tables l on l.tbl = c.relname
          where c.oid = r.objid and c.relnamespace = 'public'::regnamespace and c.relkind in ('r', 'p', 'm', 'v')) then
      raise exception '잠긴 객체 % 은(는) 바꾸거나 다시 계산할 수 없습니다(%).', r.object_identity, r.command_tag
        using errcode = '42501';
    end if;
  end loop;
  --  이름 바꾸기는 바뀐 뒤 이름으로 보고되므로, 등록된 이름이 모두 그대로 있는지 확인합니다.
  if exists (select 1 from public.data_lock_tables l where to_regclass('public.' || quote_ident(l.tbl)) is null) then
    raise exception '잠긴 테이블·뷰의 이름을 바꿀 수 없습니다.' using errcode = '42501';
  end if;
end $$;

create or replace function public.lock_v3_mv_drop_guard() returns event_trigger
language plpgsql set search_path to '' as $$
declare r record;
begin
  for r in select * from pg_event_trigger_dropped_objects() loop
    if r.object_type in ('materialized view', 'view') and r.schema_name = 'public'
       and exists (select 1 from public.data_lock_tables l where l.tbl = r.object_name) then
      raise exception '잠긴 객체 % (%) 은(는) 삭제할 수 없습니다.', r.object_identity, r.object_type
        using errcode = '42501';
    end if;
  end loop;
end $$;

create event trigger lock_v3_ddl on ddl_command_end
  when tag in ('CREATE FUNCTION', 'ALTER FUNCTION', 'CREATE TRIGGER', 'ALTER TRIGGER')
  execute function public.lock_v3_ddl_guard();
create event trigger lock_v3_ddl2 on ddl_command_end
  when tag in ('CREATE FUNCTION', 'ALTER FUNCTION', 'CREATE TRIGGER', 'ALTER TRIGGER')
  execute function public.lock_v3_ddl_guard2();
alter event trigger lock_v3_ddl enable always;
alter event trigger lock_v3_ddl2 enable always;

insert into public.data_lock_tables(tbl, key_col) values ('biz_nae', '*')
on conflict (tbl) do nothing;
insert into public.data_lock_frozen(tbl, key)
select 'biz_nae', public.data_lock_key(x, '*') from public.biz_nae x
on conflict do nothing;
