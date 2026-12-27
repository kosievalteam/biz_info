-- ※ 2026-12-27: biz_list_nae_src 는 biz_list_src 로 합쳐졌습니다("단위" 열: 세부/내역, supabase/merge_list_sebu_patch.sql).
--   biz_list_src 를 쓰는 아래 문장은 세부 시트 기준이므로 다시 쓸 때는 "단위" = '세부' 조건을 붙일 것.
-- =====================================================================
--  중앙부처 2022년 지원사업: 빠진 세부사업 보완 (2026-12-26, DB 적용 완료)
--
--  biz 에는 2022년 중앙부처 자료(세부 334개·내역 577행, 예산서 사업설명자료 기준)가 이미 있었습니다.
--  공식 목록 _2019년-2026년_중소기업지원사업(중앙부처, 지자체).xlsx 의 '2022년_중앙부처' 시트(세부 341개)와 대조하니
--  7개가 빠져 있었습니다. 2022년 사업설명자료(budget_sme)에 없는 사업들이라 그동안 들어가지 않았습니다.
--    재난안전산업육성지원(R&D) · 농식품기술융합창의인재양성(R&D) · 에너지진단보조 · 산업혁신기반구축(R&D) ·
--    사업장미세먼지관리사업 · 생활주변미세먼지관리사업 · 미세먼지사각지대해소및관리실증화기술개발사업(R&D)
--  나머지 334개는 사업명·예산이 목록과 모두 같습니다.
--
--  1) 목록 원자료 표 public.biz_list_src: 시트를 그대로 넣었습니다(연번·소관약칭·회계·세부분야·세부사업명·세부예산 백만원).
--     적재문은 이 파일에 없습니다(자료는 DB 에만).
--  2) 빠진 7개를 biz 에 새 행으로 추가(3에서 잠갔습니다).
--     · 사업명·분야·예산: 목록. 회계명·프로그램·단위사업: 열린재정(central_sebu_budget 2022, 국회확정이 목록 예산과 같음).
--     · 내역사업이 따로 없어 내역사업명·내역분야·내역예산은 세부사업과 같게 둡니다.
--     · 비고에 '2022년 사업설명자료 미확보…' 를 적어 둡니다. 예산서 파일이 없어 📄 는 없습니다.
--  결과: 2022년 중앙부처 세부 341개, 내역 584행, 예산 합계 37,443,893.8백만원(목록 합계와 같음).
-- =====================================================================

create table if not exists public.biz_list_src (
  id bigserial primary key,
  year integer not null,
  gubun text not null,
  "연번" integer,
  "소관약칭" text,
  "회계" text,
  "세부분야" text,
  "세부사업명" text not null,
  "세부예산" numeric,
  "원파일" text,
  loaded_at timestamptz not null default now(),
  unique (year, gubun, "연번")
);
comment on table public.biz_list_src is '중소기업 지원사업 목록 원자료(시트 그대로). 2022년 중앙부처는 세부사업 단위만 있음. 예산 백만원. 원파일: _2019년-2026년_중소기업지원사업(중앙부처, 지자체).xlsx';
alter table public.biz_list_src enable row level security;
drop policy if exists biz_list_src_read on public.biz_list_src;
create policy biz_list_src_read on public.biz_list_src for select to authenticated using (true);
revoke all on public.biz_list_src from anon, authenticated;
grant select on public.biz_list_src to authenticated;

-- 이름 비교용(띄어쓰기·가운뎃점 등 제거)과 소관 약칭 → biz 부처명(현재 이름). 쓰고 나서 지웁니다.
create or replace function public._nk0(s text) returns text language sql immutable as $$
  select regexp_replace(replace(replace(replace(coalesce(s, ''), E'\n', ''), '‧', '·'), '∙', '·'),
                        '[[:space:]·ㆍ･()\[\]/,.\-]', '', 'g') $$;
create or replace function public._so_full(s text) returns text language sql immutable as $$
  select case s when '고용부' then '고용노동부' when '과기부' then '과학기술정보통신부' when '국토부' then '국토교통부'
    when '금융위' then '금융위원회' when '농식품부' then '농림축산식품부' when '문체부' then '문화체육관광부'
    when '방사청' then '방위사업청' when '방통위' then '방송미디어통신위원회' when '산업부' then '산업통상부'
    when '식약처' then '식품의약품안전처' when '중기부' then '중소벤처기업부' when '특허청' then '지식재산처'
    when '해수부' then '해양수산부' when '행안부' then '행정안전부' when '환경부' then '기후에너지환경부'
    when '기재부' then '기획재정부' else s end $$;

with miss as (
  select l.* from public.biz_list_src l
   where l.year = 2022 and l.gubun = '중앙부처'
     and not exists (select 1 from public.biz b where b.year = 2022 and b.gubun = '중앙부처'
                       and public._nk0(b."세부사업명") = public._nk0(l."세부사업명"))
), c as (
  select distinct on (public._nk0("세부사업명")) public._nk0("세부사업명") k, "회계명", "프로그램명", "단위사업명"
    from public.central_sebu_budget where "회계연도" = 2022
   order by public._nk0("세부사업명"), "국회확정" desc nulls last
)
insert into public.biz (year, gubun, "소관", "회계명", "세부분야", "세부사업명", "세부예산",
                        "내역분야", "내역사업명", "내역예산", "프로그램", "단위사업", "비고")
select 2022, '중앙부처', public._so_full(m."소관약칭"),
       coalesce(c."회계명", case m."회계" when '일반' then '일반회계' when '특별' then '특별회계' when '기금' then '기금' end),
       m."세부분야", m."세부사업명", m."세부예산",
       m."세부분야", m."세부사업명", m."세부예산", c."프로그램명", c."단위사업명",
       '2022년 사업설명자료 미확보: 사업명·분야·예산은 2022년 현황조사 목록, 회계·프로그램·단위사업은 열린재정 기준'
  from miss m left join c on c.k = public._nk0(m."세부사업명")
 order by m."연번";

refresh materialized view public.perf_link;
drop function public._so_full(text);
drop function public._nk0(text);

-- 3) 추가한 7개도 데이터 잠금(2026-12-26 DB 적용 완료). 이제 2022년 중앙부처 584행 모두 수정·삭제 불가.
insert into public.data_lock_frozen(tbl, key)
select 'biz', b.id::text from public.biz b
 where b.year = 2022 and b.gubun = '중앙부처' and b."비고" like '2022년 사업설명자료 미확보%'
on conflict do nothing;

-- 4) 지자체 2022 목록('2022년_지자체' 시트, 1,256개, 금액=세부사업 지방비 백만원)도 biz_list_src 에 넣었습니다(gubun 지자체, 회계 없음).
--    biz 2022 지자체(세부 1,183개)와 대조: biz 사업은 모두 목록에 있음, 목록에만 있는 사업 73개(지방비 218,254백만원).
--    금액: 997개 세부예산과 같음, 135개는 목록=지방비·biz 세부예산=국비+지방비(정의 차이), 40개는 어느 쪽과도 다름
--    (28개는 biz 내역 합계가 세부예산보다 작음, 9개는 biz 에 국비가 나뉘어 있지 않음).

-- 5) 목록에만 있던 지자체 73개를 biz 에 추가(2026-12-26 DB 적용 완료, biz id 13254~13326, 6에서 잠금).
--    사업명·분야·지방비만 있으므로 세부예산=내역예산=지방비, 내역사업명=세부사업명, 국비·회계·사업설명은 비움.
--    결과: 2022년 지자체 세부 1,256개(목록과 같음), 내역 1,760행.
create or replace function public._nk0(s text) returns text language sql immutable as $$
  select regexp_replace(replace(replace(replace(coalesce(s, ''), E'\n', ''), '‧', '·'), '∙', '·'), '[[:space:]·ㆍ･()\[\]/,.\-]', '', 'g') $$;
insert into public.biz (year, gubun, "소관", "세부분야", "세부사업명", "세부예산",
                        "내역분야", "내역사업명", "내역예산", "지방비", "비고")
select 2022, '지자체', l."소관약칭", l."세부분야", l."세부사업명", l."세부예산",
       l."세부분야", l."세부사업명", l."세부예산", l."세부예산",
       '2022년 현황조사 목록에만 있는 사업: 사업명·분야·지방비(백만원)만 있음(국비·내역·사업설명 미확보)'
  from public.biz_list_src l
 where l.year = 2022 and l.gubun = '지자체'
   and not exists (select 1 from public.biz b where b.year = 2022 and b.gubun = '지자체'
                     and b."소관" = l."소관약칭" and public._nk0(b."세부사업명") = public._nk0(l."세부사업명"))
 order by l."연번";
drop function public._nk0(text);

-- 6) 추가한 지자체 73개도 데이터 잠금(2026-12-26 DB 적용 완료). 이제 2022년 biz 2,344행(중앙부처 584·지자체 1,760) 모두 잠김.
insert into public.data_lock_frozen(tbl, key)
select 'biz', b.id::text from public.biz b
 where b.year = 2022 and b.gubun = '지자체' and b."비고" like '2022년 현황조사 목록에만%'
on conflict do nothing;

-- 참고: 2023년 대조(2026-12-26). 같은 xlsx 의 2023년 시트 4개를 원자료 표에 넣었습니다(DB 에만).
--   · biz_list_src 에 국비·지방비 열 추가. 2022년 지자체는 지방비 열로 옮기고 세부예산은 비움.
--   · '2023년_중앙부처'(530)·'2023년_지자체'(1,116) → biz_list_src, '(내역 기준)' 시트 918·1,782행 → 새 표 biz_list_nae_src
--     (금액 백만원, 지자체 천원 시트는 1000으로 나눔. 로그인 읽기만 허용).
--   · 결과: biz 2023년과 완전히 같음 — 세부·내역 개수, 사업명, 회계명, 세부·내역 분야, 세부·내역 예산, 내역 국비·지방비 모두 일치.
--     중앙부처 소관은 biz 가 현재 부처명(기재부 기후대응기금 사업은 실제 부처)으로 바뀌어 있을 뿐입니다.
--   · 지자체 277개 사업은 목록 자체에서 내역 합계가 세부 국비·지방비보다 작습니다(중소기업 지원 내역만 실림).
--     biz 의 국비·지방비는 내역 합계라 목록 내역 시트와 같습니다.

-- 참고: 2024~2026년 대조(2026-12-26). 같은 xlsx 의 2024·2025·'26년' 시트 12개를 원자료 표에 넣었습니다(DB 에만).
--   · biz_list_src 에 '행번'(시트 안 순서) 열을 더해 고유키를 (year, gubun, 행번)으로 바꿈
--     (2025년_지자체 시트는 연번이 시·도마다 1부터 다시 시작). 시트 끝의 빈 행과 숫자의 천 단위 쉼표는 정리.
--   · 결과: 내역 기준 시트와 biz 가 행 수·사업명·분야·세부/내역 예산·국비·지방비까지 모두 같음. 예외는 다음뿐.
--     - 2026 중앙부처 창업생태계활성화지원: 목록은 내역 1개(AX창업허브 33,362)만, biz 는 내역 3개 더
--       (제조창업활성화·스타트업 파크·지역창업특화지원, 합 35,928 → 세부예산 69,290 과 맞음). biz 쪽이 더 완전.
--     - 2026 지자체 울산 '테크노파크 생산장비 고도화 지원사': 목록 세부 시트부터 이름 끝이 잘림(내역 시트는 '…지원사업').
--       biz 는 세부 시트 이름을 따름(잠긴 행이라 그대로).
--     - 회계명: 2025년 시트에는 회계 열이 없고, 2026년은 '일반/특별/기금' 약칭. biz 는 정식 이름(기금은 계정까지).
--       2026 지자체 몇 건은 약칭과 biz 회계가 서로 다름(예: 부산 원자력산업육성지원 일반 ↔ 원자력발전지역개발특별회계).
--     - 같은 시·도에 같은 이름 세부사업이 2개인 경우(2025 경기 중소기업운전자금지원·창업및경쟁력강화자금지원,
--       2026 경북 지역지식재산창출지원사업) biz 는 두 행을 다 갖고 있으나 세부사업 탭에서는 한 줄로 합쳐 보임.
--     - 지자체 세부 국비·지방비가 내역 합계보다 큰 사업은 2023년과 같은 이유(목록 내역 시트에 중소기업 지원 내역만 실림).

-- 참고: 2022년 지자체 금액 차이 확인(2026-12-26). 목록(세부 지방비)과 biz(세부예산·내역 국비/지방비)가 다른 사업:
--   · 내역 일부만 수록 26개: 목록 지방비 ≤ biz 세부예산 − 국비이고 biz 내역 합계가 세부예산보다 작음 → 정상(2023년과 같은 구조).
--   · biz 국비 누락 의심 12개: biz 국비 0인데 biz 지방비가 목록 지방비보다 큼(서울 사회적기업·전통시장 6, 부산·충남 등).
--     광주 지역혁신선도기업육성은 내역(3,100)이 세부예산(286)보다 큼.
--   · biz 국비 일부만 2개: 세종 마을기업컨설팅등지원, 경남 지역주도형청년일자리사업(내역 합계 > 세부예산).
--   · 목록 지방비 = biz 세부예산인데 biz 는 국비가 있다고 한 7개(경기 균특 2, 충북 2, 전북 1, 제주 2) → 목록이 총액을 적었을 가능성.
--   · biz 세부예산 비어 있음: 경기·경북 20개(44행). 세부사업 탭 예산 칸이 빈칸. 잠긴 행이라 손대지 않음.

-- 참고: 2022년 지자체 "biz 국비 누락 의심" 12개 확인(2026-12-26). 목록에는 지방비만 있어
--   2026년 지방재정365 세부사업별 세출현황(lofin_sebu_exec, 2026-12-19, 시도 본청)의 국비 비율과 맞춰 봄.
--   추정 국비 = biz 세부예산 − 목록 지방비.
--   · 국비 누락 확실(2026년 국비 비율과 일치) 4개:
--       서울 전통시장주차환경개선(주차장건립) 추정 국비 5,228(71.4%) ↔ 2026년 71.4%
--       서울 전통시장주차환경개선(주차장이용보조) 170(78.9%) ↔ 2026년 78.4%
--       부산 지역투자촉진 10,125(45.0%) ↔ 2026년 45.9%
--       충남 소상공인육성지원 13,600 ↔ 지역사랑상품권발행지원(19,700)의 국비로 보임(2026년 국비 85%)
--   · 국비 누락 가능성 높음 1개: 서울 (예비)사회적기업지원(일자리창출) 추정 국비 4,792.5(57.9%), 2026년 79.5%
--   · 2026년 자료 없음(사업 종료) 4개: 서울 (예비)사회적기업지원(사업개발비)·사회적기업사회보험료지원·
--       전통시장노후전선정비사업·전통시장화재알림시설설치사업. 목록 지방비가 biz 의 20~30%로 위와 같은 모양이나,
--       2023~2025년 목록은 노후전선·화재알림을 국비 0으로 적어 단정 못 함.
--   · 국비 문제 아님 2개: 대전 소셜벤처특화거리조성·창업플랫폼조성(2026년에도 국비 0). 차이 243.75·82.5 는 원인 미상.
--   · 내역 잘못 붙음 1개: 광주 지역혁신선도기업육성(세부예산 286)에 내역 '지역주력산업육성(국가직접지원)' 3,100 이 붙음.
--       이 내역은 2025·2026년에 '지역산업공통사업' 세부 소속이고, 2022년 목록·biz 에는 그 세부가 없음.
--   잠긴 행이라 biz 는 고치지 않음.
