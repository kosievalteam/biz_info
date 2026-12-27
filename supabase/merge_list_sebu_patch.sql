-- =====================================================================
--  표 합치기 (2026-12-27, DB 적용 완료)
--
--  ① 목록 원자료: biz_list_src(세부사업 시트) + biz_list_nae_src(내역 기준 시트) → biz_list_src 하나
--     · 새 열 "단위" = '세부' | '내역'. 내역 행은 시트의 세부연번을 "연번", 회계명을 "회계",
--       세부국비·세부지방비를 "국비"·"지방비"에 넣고, 내역 열(내역연번·내역분야·내역사업명·내역예산·내역국비·내역지방비)을 더합니다.
--     · 행 구분: (year, gubun, 단위, 행번). 내역 행 id 는 새로 매깁니다.
--     · 세부 행의 "회계"는 시트 표기(일반·특별·기금), 내역 행은 회계명(일반회계 등) 그대로입니다.
--     · biz_list_nae_src 는 지웁니다. 예전 SQL(biz_2022.sql·biz_sebu_fill.sql)은 다시 실행하지 않습니다
--       (다시 쓸 때는 biz_list_src 에 "단위" = '세부' 조건을 붙일 것).
--
--  ② 세부사업 보충: biz_sebu_fill(세부예산 보충 20행) + biz_sebu_note(보충 비고 23행) → biz_sebu_patch 하나
--     · 열: 세부예산(보충값, biz 값이 빌 때만 씀), 세부예산근거(옛 fill 의 비고), 비고(옛 note 의 비고). 두 표에 겹치는 키는 없었습니다.
--     · 뷰 biz_sebu 는 결과가 바뀌지 않게 다시 만듭니다: 세부예산근거는 예전처럼 biz 세부예산이 빈 행에서만 붙고,
--       비고는 concat_ws(' / ', biz 비고, 세부예산근거, 비고) 순서 그대로입니다. 바꾸기 전후 뷰 전체를 비교해 다르면 되돌립니다.
--     · biz_sebu_fill · biz_sebu_note 는 지웁니다. 앞으로 세부사업 보충은 biz_sebu_patch 에 넣습니다.
-- =====================================================================

-- 바꾸기 전 biz_sebu 지문
create temp table _sebu_before as
select md5(string_agg(t::text, E'\n' order by t::text)) h, count(*) n from public.biz_sebu t;

-- ① 목록 원자료 -----------------------------------------------------
alter table public.biz_list_src
  add column if not exists "단위" text not null default '세부',
  add column if not exists "내역연번" text,           -- 시트 표기 그대로(예: 1-1)
  add column if not exists "내역분야" text,
  add column if not exists "내역사업명" text,
  add column if not exists "내역예산" numeric,
  add column if not exists "내역국비" numeric,
  add column if not exists "내역지방비" numeric;
alter table public.biz_list_src drop constraint if exists biz_list_src_check_unit;
alter table public.biz_list_src add constraint biz_list_src_check_unit check ("단위" in ('세부', '내역'));
alter table public.biz_list_src drop constraint if exists biz_list_src_row_key;
drop index if exists public.biz_list_src_row_key;
create unique index if not exists biz_list_src_row_key on public.biz_list_src (year, gubun, "단위", "행번");

do $$ begin
  if to_regclass('public.biz_list_nae_src') is not null then
    insert into public.biz_list_src (year, gubun, "단위", "행번", "연번", "소관약칭", "회계", "세부분야", "세부사업명",
                                     "세부예산", "국비", "지방비", "내역연번", "내역분야", "내역사업명", "내역예산",
                                     "내역국비", "내역지방비", "원파일", loaded_at)
    select year, gubun, '내역', "행번", "세부연번"::integer, "소관약칭", "회계명", "세부분야", "세부사업명",
           "세부예산", "세부국비", "세부지방비", "내역연번", "내역분야", "내역사업명", "내역예산",
           "내역국비", "내역지방비", "원파일", loaded_at
      from public.biz_list_nae_src
    on conflict do nothing;
    if (select count(*) from public.biz_list_src where "단위" = '내역') <> (select count(*) from public.biz_list_nae_src) then
      raise exception '내역 행 수가 맞지 않음';
    end if;
    drop table public.biz_list_nae_src;
  end if;
end $$;
comment on table public.biz_list_src is '중소기업 지원사업 목록 원자료(시트 그대로). 단위 = 세부(세부사업 시트, 2022년~) | 내역(내역 기준 시트, 2023년~). 금액은 모두 백만원(천원 시트는 1000으로 나눔). 2022년 지자체 세부 시트는 지방비만 있어 세부예산은 비움. 원파일: _2019년-2026년_중소기업지원사업(중앙부처, 지자체).xlsx. supabase/merge_list_sebu_patch.sql';
comment on column public.biz_list_src."단위" is '세부 = 세부사업 시트 행, 내역 = 내역 기준 시트 행(내역 열이 채워짐, 세부 열은 그 내역이 속한 세부사업 값)';

-- ② 세부사업 보충 ---------------------------------------------------
create table if not exists public.biz_sebu_patch (
  year integer not null,
  gubun text not null,
  "소관" text not null,
  "세부사업명" text not null,
  "세부예산" numeric,              -- 백만원. biz 세부예산이 빈 행에만 씀
  "세부예산근거" text,             -- 세부예산 보충값의 근거(biz 세부예산이 빈 행에만 비고에 붙음)
  "비고" text,                     -- 세부사업 보충 비고(늘 비고 끝에 붙음)
  loaded_at timestamptz not null default now(),
  primary key (year, gubun, "소관", "세부사업명"),
  check ("세부예산" is not null or "비고" is not null)
);
comment on table public.biz_sebu_patch is '잠긴 biz 의 세부사업 보충(세부예산 보충값과 비고). 뷰 biz_sebu 가 씀. 옛 biz_sebu_fill·biz_sebu_note 를 합친 것. supabase/merge_list_sebu_patch.sql';
alter table public.biz_sebu_patch enable row level security;
drop policy if exists biz_sebu_patch_read on public.biz_sebu_patch;
create policy biz_sebu_patch_read on public.biz_sebu_patch for select to authenticated using (true);
revoke all on public.biz_sebu_patch from anon, authenticated;
grant select on public.biz_sebu_patch to authenticated;

do $$ begin
  if to_regclass('public.biz_sebu_fill') is not null then
    insert into public.biz_sebu_patch (year, gubun, "소관", "세부사업명", "세부예산", "세부예산근거", loaded_at)
    select year, gubun, "소관", "세부사업명", "세부예산", "비고", loaded_at from public.biz_sebu_fill
    on conflict do nothing;
  end if;
  if to_regclass('public.biz_sebu_note') is not null then
    insert into public.biz_sebu_patch (year, gubun, "소관", "세부사업명", "비고", loaded_at)
    select year, gubun, "소관", "세부사업명", "비고", loaded_at from public.biz_sebu_note
    on conflict (year, gubun, "소관", "세부사업명") do update set "비고" = excluded."비고";
  end if;
end $$;

create or replace view public.biz_sebu as
 select b.year, b.gubun, b."소관",
    max(b."회계명") as "회계명", max(b."세부분야") as "세부분야", b."세부사업명",
    coalesce(b."세부예산", p."세부예산") as "세부예산",
    max(b."기능") as "기능", max(b."프로그램") as "프로그램", max(b."단위사업") as "단위사업",
    max(b."근거법령") as "근거법령", max(b."세부기간") as "세부기간", max(b."세부목적") as "세부목적",
    max(b."세부내용") as "세부내용", max(b."세부지원") as "세부지원", max(b."수혜대상") as "수혜대상",
    max(b."세부추진기관") as "세부추진기관", max(b."예산서") as "예산서", max(b."예산서키") as "예산서키",
    max(b."지원규모") as "지원규모", max(b."전전년결산") as "전전년결산", max(b."전년본예산") as "전년본예산",
    max(b."전년추경") as "전년추경", max(b."예산증감액") as "예산증감액", max(b."평가등급") as "평가등급",
    nullif(concat_ws(' / ', max(b."비고"),
                     max(case when b."세부예산" is null and p."세부예산" is not null then p."세부예산근거" end),
                     max(p."비고")), '') as "비고",
    sum(b."국비") as "국비합", sum(b."지방비") as "지방비합", max(b."지방재정365") as "지방재정365"
   from public.biz b
   left join public.biz_sebu_patch p
     on p.year = b.year and p.gubun = b.gubun and p."소관" = b."소관" and p."세부사업명" = b."세부사업명"
  group by b.year, b.gubun, b."소관", b."세부사업명", coalesce(b."세부예산", p."세부예산");

do $$ declare a record; z record; begin
  select * into a from _sebu_before;
  select md5(string_agg(t::text, E'\n' order by t::text)) h, count(*) n into z from public.biz_sebu t;
  if a.h <> z.h or a.n <> z.n then
    raise exception 'biz_sebu 결과가 바뀜: 전 %행 %, 후 %행 %', a.n, a.h, z.n, z.h;
  end if;
end $$;

drop table _sebu_before;
drop table if exists public.biz_sebu_fill;
drop table if exists public.biz_sebu_note;

-- 표 안내 목록
delete from public.db_table_guide where "이름" in ('biz_list_nae_src', 'biz_sebu_fill', 'biz_sebu_note');
insert into public.db_table_guide ("이름", "묶음", "단위", "기준_주의", "연결열", "쓰는곳", updated_at) values
 ('biz_sebu_patch', '1 지원사업·공고', '백만원',
  '잠긴 biz 의 세부사업 보충. 세부예산(biz 값이 빌 때만 씀)·세부예산근거·비고. 옛 biz_sebu_fill·biz_sebu_note 를 합침',
  'year+gubun+소관+세부사업명', 'biz_sebu 뷰', now())
on conflict do nothing;
update public.db_table_guide
   set "기준_주의" = '목록 원자료(시트 그대로). 단위 열로 구분: 세부(세부사업 시트, 2022년~), 내역(내역 기준 시트, 2023년~). 같은 단위만 골라 합산. 옛 biz_list_nae_src 를 합침',
       updated_at = now()
 where "이름" = 'biz_list_src';
