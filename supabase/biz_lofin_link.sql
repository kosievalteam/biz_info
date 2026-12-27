-- =====================================================================
--  biz_info: 지자체 지원사업(biz) ↔ 지방재정365 사업개요(lofin_sebu_gaeyo) 연결 (2026-12-27, 2026년 지자체)
--
--  biz 는 잠겨 있어 손대지 않고, 연결 표 biz_lofin_link 와 뷰 biz_gaeyo 를 새로 둡니다.
--  연결 규칙(2026년 지자체 2,069행)
--    1) 코드        : biz."지방재정365" = '자치단체코드|세부사업코드|연도|기준일' 의 앞 두 값이
--                     lofin_sebu_gaeyo (회계연도, 자치단체코드, 세부사업코드) 와 같음 → 1,765행
--    2) 전남광주 통합: 2026-07-01 광주(2900000)·전남(4600000) 본청이 전남광주(6100000)로 합쳐져
--                     개요는 새 자치단체코드로만 수집됨. 세부사업코드는 그대로이므로 6100000 + 같은 세부사업코드 → 301행
--                     (개요 쪽 사업명 끝에 ' (광주)'·' (전남)' 이 붙음)
--    3) 수작업      : 전북 중소기업육성자금지원 3행(지방재정365 값 없음). 2026-03-10 예산현액 18,290백만원이 biz 세부예산과
--                     같고 사업목적이 맞는 '중소기업육성기금을 활용한 정책자금 이차보전 지원'(6450000200930544)으로 연결 → 3행
--  ※ 사업명 표기 차이(띄어쓰기, &middot;, '(제주시)' 등) 87행은 코드가 같으므로 그대로 연결합니다.
--  ※ 한 번만 실행하는 용도입니다. (2026-12-27 DB 적용 완료)
-- =====================================================================

create table if not exists public.biz_lofin_link (
  biz_id bigint primary key,            -- biz.id (biz 는 잠긴 표라 외래키는 걸지 않음)
  "회계연도" integer not null,
  "자치단체코드" text not null,
  "세부사업코드" text not null,
  "연결방법" text not null check ("연결방법" in ('코드', '코드(전남광주 통합)', '수작업')),
  "근거" text,
  loaded_at timestamptz not null default now()
);
create index if not exists biz_lofin_link_code_idx on public.biz_lofin_link ("회계연도", "자치단체코드", "세부사업코드");
comment on table public.biz_lofin_link is '지자체 지원사업(biz.id) ↔ 지방재정365 사업개요(lofin_sebu_gaeyo) 연결. 2026년 지자체. 뷰 biz_gaeyo 가 씀. supabase/biz_lofin_link.sql';
alter table public.biz_lofin_link enable row level security;
drop policy if exists biz_lofin_link_read on public.biz_lofin_link;
create policy biz_lofin_link_read on public.biz_lofin_link for select to authenticated using (true);
revoke all on public.biz_lofin_link from anon, authenticated;
grant select on public.biz_lofin_link to authenticated;

insert into public.biz_lofin_link (biz_id, "회계연도", "자치단체코드", "세부사업코드", "연결방법")
select b.id, 2026, g."자치단체코드", g."세부사업코드",
       case when g."자치단체코드" = split_part(b."지방재정365", '|', 1) then '코드' else '코드(전남광주 통합)' end
  from public.biz b
  join lateral (
        select g."자치단체코드", g."세부사업코드"
          from public.lofin_sebu_gaeyo g
         where g."회계연도" = 2026 and g."세부사업코드" = split_part(b."지방재정365", '|', 2)
           and (g."자치단체코드" = split_part(b."지방재정365", '|', 1)
                or (split_part(b."지방재정365", '|', 1) in ('2900000', '4600000') and g."자치단체코드" = '6100000'))
         order by (g."자치단체코드" = split_part(b."지방재정365", '|', 1)) desc
         limit 1) g on true
 where b.year = 2026 and b.gubun = '지자체'
on conflict (biz_id) do nothing;

insert into public.biz_lofin_link (biz_id, "회계연도", "자치단체코드", "세부사업코드", "연결방법", "근거")
select b.id, 2026, '4500000', '6450000200930544', '수작업',
       '지방재정365 값 없음. 2026-03-10 예산현액 18,290백만원 = biz 세부예산, 사업목적(중소기업 경영안정·창업 촉진 정책자금) 일치'
  from public.biz b
 where b.year = 2026 and b.gubun = '지자체' and b."소관" = '전북' and b."세부사업명" = '중소기업육성자금지원'
   and coalesce(b."지방재정365", '') = ''
on conflict (biz_id) do nothing;

do $$ begin
  if exists (select 1 from public.biz_lofin_link k where not exists (
       select 1 from public.lofin_sebu_gaeyo g where g."회계연도" = k."회계연도" and g."자치단체코드" = k."자치단체코드" and g."세부사업코드" = k."세부사업코드")) then
    raise exception '개요에 없는 연결이 있음';
  end if;
end $$;

create or replace view public.biz_gaeyo with (security_invoker = true) as
select b.id as biz_id, b.year, b.gubun, b."소관", b."세부사업명", b."내역사업명",
       k."자치단체코드", k."세부사업코드", k."연결방법",
       g."지역", g."자치단체", g."회계", g."세부사업명" as "개요_세부사업명", g."분야", g."부문",
       g."실국", g."부서", g."정책사업", g."단위사업", g."사업목적", g."사업시작일", g."사업종료일",
       g."총사업비", g."사업규모", g."사업내용", g."지원형태", g."지원조건", g."사업위치", g."시행주체",
       g."추진근거", g."추진경위", g."추진계획", g."개요있음", g."조회기준일"
  from public.biz b
  join public.biz_lofin_link k on k.biz_id = b.id
  join public.lofin_sebu_gaeyo g
    on g."회계연도" = k."회계연도" and g."자치단체코드" = k."자치단체코드" and g."세부사업코드" = k."세부사업코드";
comment on view public.biz_gaeyo is '지자체 지원사업(biz 내역 행)마다 지방재정365 사업개요를 붙인 뷰. 총사업비 단위 원(biz 예산은 백만원). supabase/biz_lofin_link.sql';
revoke all on public.biz_gaeyo from anon, authenticated;
grant select on public.biz_gaeyo to authenticated;

insert into public.db_table_guide ("이름", "묶음", "단위", "기준_주의", "연결열", "쓰는곳", updated_at) values
 ('biz_lofin_link', '1 지원사업·공고', '-',
  '지자체 지원사업(biz.id) ↔ 지방재정365 사업개요 연결(2026년 지자체 2,069행). 연결방법: 코드 | 코드(전남광주 통합: 광주·전남 → 6100000) | 수작업',
  'biz_id → biz.id, 회계연도+자치단체코드+세부사업코드 → lofin_sebu_gaeyo', 'biz_gaeyo 뷰', now()),
 ('biz_gaeyo', '1 지원사업·공고', '원(총사업비)',
  'biz 지자체 내역 행마다 지방재정365 사업개요(사업목적·사업내용·지원형태·추진근거 등)를 붙인 뷰. 세부사업 단위로 보려면 세부사업명으로 묶을 것',
  'biz_id → biz.id', '-', now())
on conflict do nothing;
