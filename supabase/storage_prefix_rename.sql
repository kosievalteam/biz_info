-- =====================================================================
--  Storage docs 버킷 폴더명 변경 (2026-12-27, 사용자 요청)
--    allbiz/ → all_budget/   (전부처 사업설명서, 파일 42,073개)
--    budget/ → sme_budget/   (중소기업 지원사업 예산서, 파일 2,158개)
--
--  순서: ① 파일을 새 폴더로 서버 내 복사(Storage API /object/copy, 내용·크기·eTag 동일)
--        ② 이 SQL — DB 에 기록된 경로 접두어 변경 ③ 옛 폴더 파일 삭제.
--  경로 기록 위치: biz · all_biz · budget_perf_doc · budget_perf_indicator (잠김), budget_doc (잠기지 않음).
--  잠긴 4개 테이블은 사용자 승인에 따라 이 트랜잭션 안에서만 잠금을 해제하고 경로 열만 변경한 뒤 다시 잠급니다.
--    · ALTER TABLE 을 차단하는 이벤트 트리거 3개(data_lock_ddl · lock_ext_ddl · lock_v3_mv_ddl)를 일시 삭제하고
--      행 가드 트리거를 비활성화한 뒤, 변경 후 가드를 ENABLE ALWAYS 로 복원하고 이벤트 트리거를 같은 정의로 재생성합니다.
--    · budget_perf_doc 는 잠금 키가 예산서키 자체이므로 data_lock_frozen 의 키도 함께 변경합니다
--      (biz · all_biz · budget_perf_indicator 는 id 키이므로 유지).
--    · budget_perf_indicator → budget_perf_doc 외래키(ON UPDATE 없음)는 일시 삭제했다가 같은 정의로 재생성합니다.
--  ※ 적용(2026-12-27): 복사 44,230개, 실패 0(원본과 크기 동일, 대용량 파일 3개 내용 해시 대조 일치)
--     → 마이그레이션 storage_prefix_rename 적용(검증 통과) → 옛 폴더 파일 삭제 → 임시 저장소 권한 삭제.
--  마지막에 옛 접두어 잔존 여부와 새 경로 파일의 Storage 존재 여부를 검증하고, 실패하면 전체를 롤백합니다.
-- =====================================================================

drop event trigger if exists data_lock_ddl;
drop event trigger if exists lock_ext_ddl;
drop event trigger if exists lock_v3_mv_ddl;

alter table public.biz disable trigger data_lock_guard;
alter table public.all_biz disable trigger data_lock_guard;
alter table public.budget_perf_doc disable trigger lock_ext_guard;
alter table public.budget_perf_indicator disable trigger lock_ext_guard;
alter table public.data_lock_frozen disable trigger data_lock_frozen_guard;
alter table public.budget_perf_indicator drop constraint "budget_perf_indicator_예산서키_fkey";

update public.biz set "예산서키" = case when "예산서키" like 'allbiz/%' then 'all_budget/' || substr("예산서키", 8) else 'sme_budget/' || substr("예산서키", 8) end
 where "예산서키" like 'allbiz/%' or "예산서키" like 'budget/%';
update public.all_biz set "예산서키" = case when "예산서키" like 'allbiz/%' then 'all_budget/' || substr("예산서키", 8) else 'sme_budget/' || substr("예산서키", 8) end
 where "예산서키" like 'allbiz/%' or "예산서키" like 'budget/%';
update public.budget_doc set "예산서키" = case when "예산서키" like 'allbiz/%' then 'all_budget/' || substr("예산서키", 8) else 'sme_budget/' || substr("예산서키", 8) end
 where "예산서키" like 'allbiz/%' or "예산서키" like 'budget/%';
update public.budget_perf_doc set "예산서키" = case when "예산서키" like 'allbiz/%' then 'all_budget/' || substr("예산서키", 8) else 'sme_budget/' || substr("예산서키", 8) end
 where "예산서키" like 'allbiz/%' or "예산서키" like 'budget/%';
update public.budget_perf_indicator set "예산서키" = case when "예산서키" like 'allbiz/%' then 'all_budget/' || substr("예산서키", 8) else 'sme_budget/' || substr("예산서키", 8) end
 where "예산서키" like 'allbiz/%' or "예산서키" like 'budget/%';
update public.data_lock_frozen set key = case when key like 'allbiz/%' then 'all_budget/' || substr(key, 8) else 'sme_budget/' || substr(key, 8) end
 where tbl = 'budget_perf_doc' and (key like 'allbiz/%' or key like 'budget/%');

alter table public.budget_perf_indicator add constraint "budget_perf_indicator_예산서키_fkey"
  foreign key ("예산서키") references public.budget_perf_doc("예산서키") on delete cascade;
alter table public.biz enable always trigger data_lock_guard;
alter table public.all_biz enable always trigger data_lock_guard;
alter table public.budget_perf_doc enable always trigger lock_ext_guard;
alter table public.budget_perf_indicator enable always trigger lock_ext_guard;
alter table public.data_lock_frozen enable always trigger data_lock_frozen_guard;

create event trigger data_lock_ddl on ddl_command_end
  when tag in ('ALTER TABLE', 'CREATE FUNCTION', 'ALTER FUNCTION', 'CREATE TRIGGER', 'ALTER TRIGGER')
  execute function public.data_lock_ddl_guard();
create event trigger lock_ext_ddl on ddl_command_end
  when tag in ('ALTER TABLE', 'CREATE FUNCTION', 'ALTER FUNCTION', 'CREATE TRIGGER', 'ALTER TRIGGER')
  execute function public.lock_ext_ddl_guard();
create event trigger lock_v3_mv_ddl on ddl_command_end execute function public.lock_v3_mv_ddl_guard();
alter event trigger data_lock_ddl enable always;
alter event trigger lock_ext_ddl enable always;
alter event trigger lock_v3_mv_ddl enable always;

do $$
declare n_old bigint; n_missing bigint; n_unfrozen bigint;
begin
  select count(*) into n_old from (
    select "예산서키" k from public.biz union all select "예산서키" from public.all_biz union all
    select "예산서키" from public.budget_doc union all select "예산서키" from public.budget_perf_doc union all
    select "예산서키" from public.budget_perf_indicator) x
   where k like 'allbiz/%' or k like 'budget/%';
  select count(*) into n_missing from (
    select distinct k from (
      select "예산서키" k from public.biz union all select "예산서키" from public.all_biz union all
      select "예산서키" from public.budget_doc union all select "예산서키" from public.budget_perf_doc) y
     where k like 'all\_budget/%' or k like 'sme\_budget/%') x
   where not exists (select 1 from storage.objects o where o.bucket_id = 'docs' and o.name = x.k)
     and x.k <> 'all_budget/2027/b08756d06ce8fc35.hwpx';   -- 변경 전부터 Storage 에 파일이 없던 1건
  select count(*) into n_unfrozen from public.budget_perf_doc d
   where not exists (select 1 from public.data_lock_frozen f where f.tbl = 'budget_perf_doc' and f.key = d."예산서키");
  if n_old > 0 or n_unfrozen > 0 then
    raise exception '확인 실패: 옛 앞머리 % 건, 잠금 키 빠짐 % 건', n_old, n_unfrozen;
  end if;
  if n_missing > 0 then
    raise exception '확인 실패: Storage 에 없는 새 경로 % 건 (복사가 끝났는지 확인)', n_missing;
  end if;
end $$;
