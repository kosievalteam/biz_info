-- ※ 2026-12-27: biz_sebu_fill 은 biz_sebu_note 와 함께 biz_sebu_patch 로 통합된 후 삭제되었습니다(supabase/merge_list_sebu_patch.sql).
--   biz_sebu_patch 는 수정 잠금 상태입니다(supabase/data_lock_v3_sebu_patch.sql). 이 파일은 기록용이며 재실행하지 않습니다.
-- =====================================================================
--  세부예산이 빈 세부사업 보충 (2026-12-26, DB 적용 완료)
--
--  2022년 지자체 경기 1개·경북 19개 세부사업(44행)은 biz 의 세부예산이 비어 있습니다.
--  biz 는 잠겨 있고(data_lock) 잠금은 테이블 단위로만 해제되므로, biz 를 수정하지 않고
--  보충 표 biz_sebu_fill 에 적재한 값을 biz_sebu 뷰가 biz 세부예산이 빈 경우에만 사용합니다.
--    · 값: 2022년 현황조사 목록(biz_list_src)의 세부사업 지방비(백만원). 국비가 있는 사업은 실제 총액보다 작을 수 있음.
--    · 세부사업 탭·팝업의 비고에 출처를 표시합니다.
--  biz_sebu 는 biz_sebu_split.sql 판(세부예산까지 묶음)을 이어받습니다.
--  결과: 빈 세부예산 0개. 그중 9개 사업은 같은 사업의 다른 행에만 세부예산이 있어 표에서 두 행으로 나뉘어 보였으나,
--        이제 한 행으로 합쳐져 2022년 지자체 세부사업이 목록과 같은 1,256개가 됩니다(전체 8,609 → 8,600행).
-- =====================================================================
create table if not exists public.biz_sebu_fill (
  year integer not null,
  gubun text not null,
  "소관" text not null,
  "세부사업명" text not null,
  "세부예산" numeric not null,
  "비고" text,
  loaded_at timestamptz not null default now(),
  primary key (year, gubun, "소관", "세부사업명")
);
comment on table public.biz_sebu_fill is 'biz 세부예산이 빈 세부사업의 보충 값(백만원). biz_sebu 뷰가 biz 값이 없을 때만 씀. supabase/biz_sebu_fill.sql';
alter table public.biz_sebu_fill enable row level security;
drop policy if exists biz_sebu_fill_read on public.biz_sebu_fill;
create policy biz_sebu_fill_read on public.biz_sebu_fill for select to authenticated using (true);
revoke all on public.biz_sebu_fill from anon, authenticated;
grant select on public.biz_sebu_fill to authenticated;

create or replace function public._nk0(s text) returns text language sql immutable as $$
  select regexp_replace(replace(replace(replace(replace(coalesce(s, ''), '\n', ''), E'\n', ''), '‧', '·'), '∙', '·'),
                        '[[:space:]·ㆍ･()\[\]/,.\-]', '', 'g') $$;
insert into public.biz_sebu_fill (year, gubun, "소관", "세부사업명", "세부예산", "비고")
select e.year, e.gubun, e."소관", e."세부사업명", round(l."지방비", 6),   -- 목록 값의 소수점 끝자리 오차 제거
       '세부예산 = 2022년 현황조사 목록의 세부사업 지방비(원자료에 총액 없음)'
  from (select distinct year, gubun, "소관", "세부사업명" from public.biz where "세부예산" is null) e
  join public.biz_list_src l on l.year = e.year and l.gubun = e.gubun and l."소관약칭" = e."소관"
                            and public._nk0(l."세부사업명") = public._nk0(e."세부사업명")
 where l."지방비" is not null
on conflict do nothing;
drop function public._nk0(text);

create or replace view public.biz_sebu as
 SELECT b.year,
    b.gubun,
    b."소관",
    max(b."회계명") AS "회계명",
    max(b."세부분야") AS "세부분야",
    b."세부사업명",
    coalesce(b."세부예산", f."세부예산") AS "세부예산",
    max(b."기능") AS "기능",
    max(b."프로그램") AS "프로그램",
    max(b."단위사업") AS "단위사업",
    max(b."근거법령") AS "근거법령",
    max(b."세부기간") AS "세부기간",
    max(b."세부목적") AS "세부목적",
    max(b."세부내용") AS "세부내용",
    max(b."세부지원") AS "세부지원",
    max(b."수혜대상") AS "수혜대상",
    max(b."세부추진기관") AS "세부추진기관",
    max(b."예산서") AS "예산서",
    max(b."예산서키") AS "예산서키",
    max(b."지원규모") AS "지원규모",
    max(b."전전년결산") AS "전전년결산",
    max(b."전년본예산") AS "전년본예산",
    max(b."전년추경") AS "전년추경",
    max(b."예산증감액") AS "예산증감액",
    max(b."평가등급") AS "평가등급",
    nullif(concat_ws(' / ', max(b."비고"), max(f."비고")), '') AS "비고",
    sum(b."국비") AS "국비합",
    sum(b."지방비") AS "지방비합",
    max(b."지방재정365") AS "지방재정365"
   FROM biz b
   LEFT JOIN biz_sebu_fill f
     ON b."세부예산" IS NULL AND f.year = b.year AND f.gubun = b.gubun
    AND f."소관" = b."소관" AND f."세부사업명" = b."세부사업명"
  GROUP BY b.year, b.gubun, b."소관", b."세부사업명", coalesce(b."세부예산", f."세부예산");
