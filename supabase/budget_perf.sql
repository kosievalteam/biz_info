-- =====================================================================
--  예산사업설명서 성과지표 (2026-12-22)
--
--  예산사업설명서 '4) 사업효과'의 성과지표 영역을 파싱해 저장합니다.
--  · 대상: 중기지원사업(biz 중앙부처) 2023~2026년 예산서 1,805건
--          + 2026년 397개 목록과 매칭되는 2027년 정부안 예산서 283건 (all_biz)
--  · 서식
--      A (2023~2026 예산서): 성과지표 | 구분 | 연도… | 목표치 산출근거 | 측정산식 | 자료수집방법 열로 구성된 표
--        (일부 R&D 사업은 가중치·성과분야 열이 추가됨)
--      B (2027 예산서): '○ 성과지표: 지표명' + 구분/연도 표(목표·실적·달성도) + '- 측정산식 :' 문단
--  · 파서: supabase/budget_perf_parse/ (hwpblocks.py = HWP 5.0·HWPX 문단/표 추출, perfparse.py = 성과지표 영역)
--    예산서 파일은 확장자가 .hwpx 이더라도 실제로는 HWP 5.0 바이너리인 경우가 많습니다(2023~2025년).
--  · 적재는 일회용 함수로 수행했으며 이 파일에는 DDL·뷰만 있습니다. 다시 실행할 수 있습니다(데이터 유지).
-- =====================================================================

create table if not exists public.budget_perf_doc (
  예산서키   text primary key,           -- Storage docs 버킷 키 (sme_budget/… 또는 all_budget/…, 2026-12-27 이전 budget/·allbiz/)
  year       int  not null,              -- 예산서 연도
  상태       text not null,              -- 지표있음 / 해당없음 / 영역없음
  사유       text,                       -- 영역없음 사유 (기금 사업설명서 서식 등)
  지표수     int  not null default 0,
  원문       text,                       -- 성과지표 영역 원문(표는 ' | ' 로 구분해 나열)
  parsed_at  timestamptz not null default now()
);
comment on table public.budget_perf_doc is
  '예산사업설명서 성과지표 영역 파싱 결과(문서 단위). 영역없음 = 사업효과 항목이 없는 서식(주로 기금 사업설명서). supabase/budget_perf.sql';

create table if not exists public.budget_perf_indicator (
  id         bigserial primary key,
  예산서키   text not null references public.budget_perf_doc(예산서키) on delete cascade,
  year       int  not null,              -- 예산서 연도
  순번       int  not null,              -- 문서 안 지표 순서
  지표명     text not null,
  단위       text,
  원지표명   text,                       -- 예산서 원문 그대로(줄바꿈 포함)
  형식       text,                       -- A / B
  가중치     text,
  성과분야   text,
  목표치근거 text,
  측정산식   text,
  자료수집   text,
  값         jsonb not null default '{}', -- {"2024":{"목표":"..","실적":"..","달성도":".."}, ...} 원문 그대로
  unique (예산서키, 순번)
);
comment on table public.budget_perf_indicator is
  '예산사업설명서 성과지표(지표 단위). 값 = 연도별 목표/실적/달성도 원문 문자열. supabase/budget_perf.sql';

alter table public.budget_perf_doc enable row level security;
alter table public.budget_perf_indicator enable row level security;
revoke all on public.budget_perf_doc, public.budget_perf_indicator from anon, authenticated;
grant select on public.budget_perf_doc, public.budget_perf_indicator to authenticated;
drop policy if exists "로그인 읽기" on public.budget_perf_doc;
create policy "로그인 읽기" on public.budget_perf_doc for select to authenticated using (true);
drop policy if exists "로그인 읽기" on public.budget_perf_indicator;
create policy "로그인 읽기" on public.budget_perf_indicator for select to authenticated using (true);

-- 문자열 → 숫자 변환(첫 번째 숫자 추출, 쉼표 제거, △/▲ 는 음수). '-', '신규', '추후작성' 등은 null
create or replace function public.perf_num(t text) returns numeric
language sql immutable set search_path = '' as $$
  select case when m is null then null
              else (case when t ~ '^\s*[△▲-]\s*[0-9]' then -1 else 1 end) * replace(m, ',', '')::numeric end
  from (select (regexp_match(coalesce(t, ''), '([0-9][0-9,]*\.?[0-9]*)'))[1] as m) s
$$;

-- 연도별 값 (지표 × 대상연도당 한 행)
create or replace view public.budget_perf_value with (security_invoker = true) as
select i.id as 지표id, i.예산서키, i.year as 예산서연도, i.순번, i.지표명, i.단위,
       y.key::int as 대상연도,
       y.value->>'목표' as 목표, y.value->>'실적' as 실적, y.value->>'달성도' as 달성도,
       public.perf_num(y.value->>'목표') as 목표값,
       public.perf_num(y.value->>'실적') as 실적값,
       public.perf_num(y.value->>'달성도') as 달성도값
from public.budget_perf_indicator i, jsonb_each(i.값) y
where y.key ~ '^\d{4}$';

-- 세부사업 연결: 2023~2026 = biz(중앙부처) 예산서키, 2027 = all_biz 예산서키
create or replace view public.budget_perf_sebu with (security_invoker = true) as
with s as (
  select distinct year, 소관, 세부사업명, 예산서키 from public.biz
  where gubun = '중앙부처' and 예산서키 is not null
  union
  select year, 소관, 세부사업명, 예산서키 from public.all_biz
  where year = 2027 and 예산서키 in (select 예산서키 from public.budget_perf_doc where year = 2027)
)
select s.year, s.소관, s.세부사업명, d.상태, d.지표수,
       i.순번, i.지표명, i.단위, i.측정산식, i.목표치근거, i.자료수집, i.가중치, i.성과분야, i.값,
       s.예산서키
from s join public.budget_perf_doc d on d.예산서키 = s.예산서키
left join public.budget_perf_indicator i on i.예산서키 = s.예산서키;

-- 세부사업 상세 화면용: 같은 소관·세부사업명(띄어쓰기·기호 무시)의 예산서별 성과지표.
--  2023~2026 = biz 의 예산서키, 2027 = 2026년 central_chugyeong 매칭(allbiz_2027_id)의 정부안 예산서.
--  반환: [{y, key, st, inds:[{n, name, unit, vals, formula, basis, src, w, area}]}] (연도 내림차순)
create or replace function public.budget_perf_for(p_somewon text, p_sebu text)
returns jsonb language sql stable security invoker set search_path = '' as $$
  with k as (select regexp_replace(lower(p_sebu), '[^0-9a-z가-힣]', '', 'g') as nk),
  keys as (
    select distinct b.예산서키 as key
    from public.biz b, k
    where b.gubun = '중앙부처' and b.소관 = p_somewon and b.예산서키 is not null
      and regexp_replace(lower(b.세부사업명), '[^0-9a-z가-힣]', '', 'g') = k.nk
    union
    select x.key from (
      select a.예산서키 as key, row_number() over (order by (c.소관 = p_somewon) desc) as rn
      from public.central_chugyeong c join public.all_biz a on a.id = c.allbiz_2027_id, k
      where c.year = 2026 and a.예산서키 is not null
        and regexp_replace(lower(c.세부사업명), '[^0-9a-z가-힣]', '', 'g') = k.nk
    ) x where x.rn = 1
  )
  select coalesce(jsonb_agg(d order by (d->>'y')::int desc), '[]'::jsonb) from (
    select jsonb_build_object('y', pd.year, 'key', pd.예산서키, 'st', pd.상태,
      'inds', coalesce((select jsonb_agg(jsonb_build_object('n', i.순번, 'name', i.지표명, 'unit', i.단위, 'vals', i.값,
                         'formula', i.측정산식, 'basis', i.목표치근거, 'src', i.자료수집, 'w', i.가중치, 'area', i.성과분야)
                        order by i.순번)
                       from public.budget_perf_indicator i where i.예산서키 = pd.예산서키), '[]'::jsonb)) as d
    from public.budget_perf_doc pd join keys on keys.key = pd.예산서키
    where pd.상태 <> '영역없음'
  ) s
$$;
revoke all on function public.budget_perf_for(text, text) from public, anon;
grant execute on function public.budget_perf_for(text, text) to authenticated;
