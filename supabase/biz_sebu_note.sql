-- ※ 2026-12-27: biz_sebu_note 는 biz_sebu_fill 과 함께 biz_sebu_patch 로 통합된 후 삭제되었습니다(supabase/merge_list_sebu_patch.sql).
--   biz_sebu_patch 는 수정 잠금 상태입니다(supabase/data_lock_v3_sebu_patch.sql). 이 파일은 기록용이며 재실행하지 않습니다.
-- =====================================================================
--  세부사업 보충 비고 (2026-12-26, DB 적용 완료)
--
--  잠긴 biz 를 수정하지 않고 세부사업 단위 비고를 추가하는 표. biz_sebu 뷰가 biz 비고·biz_sebu_fill 비고 뒤에 붙입니다.
--  첫 자료: 2022년 지자체 국비 누락이 확실한 4개(biz_2022.sql 의 "국비 누락 의심 12개" 참고).
--    추정 국비 = biz 세부예산 − 2022년 현황조사 목록 지방비. 2026년 지방재정365 세출현황 국비 비율과 일치.
--  biz_sebu 는 biz_sebu_fill.sql 판을 이어받습니다.
-- =====================================================================
create table if not exists public.biz_sebu_note (
  year integer not null,
  gubun text not null,
  "소관" text not null,
  "세부사업명" text not null,
  "비고" text not null,
  loaded_at timestamptz not null default now(),
  primary key (year, gubun, "소관", "세부사업명")
);
comment on table public.biz_sebu_note is '세부사업 보충 비고(잠긴 biz 대신). biz_sebu 뷰가 비고 끝에 붙임. supabase/biz_sebu_note.sql';
alter table public.biz_sebu_note enable row level security;
drop policy if exists biz_sebu_note_read on public.biz_sebu_note;
create policy biz_sebu_note_read on public.biz_sebu_note for select to authenticated using (true);
revoke all on public.biz_sebu_note from anon, authenticated;
grant select on public.biz_sebu_note to authenticated;

insert into public.biz_sebu_note (year, gubun, "소관", "세부사업명", "비고") values
 (2022, '지자체', '서울', '전통시장주차환경개선사업(주차장건립)',
  '국비 누락 추정: 국비 약 5,228백만원(71%)이 지방비로 적혀 있음. 근거: 2022년 현황조사 목록 지방비 2,091백만원, 2026년 지방재정365 국비 비율 71%'),
 (2022, '지자체', '서울', '전통시장주차환경개선사업(주차장이용보조)',
  '국비 누락 추정: 국비 약 170백만원(79%)이 지방비로 적혀 있음. 근거: 2022년 현황조사 목록 지방비 46백만원, 2026년 지방재정365 국비 비율 78%'),
 (2022, '지자체', '부산', '지역투자촉진',
  '국비 누락 추정: 국비 약 10,125백만원(45%)이 지방비로 적혀 있음. 근거: 2022년 현황조사 목록 지방비 12,375백만원, 2026년 지방재정365 국비 비율 46%'),
 (2022, '지자체', '충남', '소상공인육성지원',
  '국비 누락 추정: 국비 약 13,600백만원이 지방비로 적혀 있음(지역사랑상품권발행지원의 국비로 보임). 근거: 2022년 현황조사 목록 지방비 8,771백만원, 2026년 지방재정365 지역사랑상품권 국비 비율 85%')
on conflict (year, gubun, "소관", "세부사업명") do update set "비고" = excluded."비고", loaded_at = now();

-- 추가(2026-12-26): 국비 누락 가능성이 높은 1개
insert into public.biz_sebu_note (year, gubun, "소관", "세부사업명", "비고") values
 (2022, '지자체', '서울', '(예비)사회적기업지원(일자리창출)',
  '국비 누락 추정(가능성 높음, 확실하지 않음): 세부예산 8,284백만원 중 국비 약 4,793백만원(58%)이 지방비로 적혀 있거나 빠져 있음(biz 국비 0). 근거: 2022년 현황조사 목록 지방비 3,492백만원, 2026년 지방재정365 국비 비율 80%(비율 차이 있음)')
on conflict (year, gubun, "소관", "세부사업명") do update set "비고" = excluded."비고", loaded_at = now();

-- 추가(2026-12-26): 내역이 잘못 연결된 것으로 추정되는 1개
insert into public.biz_sebu_note (year, gubun, "소관", "세부사업명", "비고") values
 (2022, '지자체', '광주', '지역혁신선도기업육성',
  '내역 잘못 연결 추정: 세부예산 286백만원에 내역 ''지역주력산업육성(국가직접지원)'' 3,100백만원이 붙어 있음(내역이 세부보다 큼). 이 내역은 2025·2026년에 ''지역산업공통사업'' 세부 소속이며, 2022년 현황조사 목록·biz에는 그 세부가 없음. 2022년 목록 지방비 86백만원')
on conflict (year, gubun, "소관", "세부사업명") do update set "비고" = excluded."비고", loaded_at = now();

-- 추가(2026-12-26): 국비 누락 여부를 확인하지 못한 서울 4개(2026년 자료 없음)
insert into public.biz_sebu_note (year, gubun, "소관", "세부사업명", "비고")
select v.* from (values
 (2022, '지자체', '서울', '(예비)사회적기업지원(사업개발비)',
  '금액 차이 확인 필요(국비 누락 여부 미확인): 2022년 현황조사 목록 지방비 913백만원이 biz 세부예산 3,042백만원(전액 지방비로 적힘)의 30%뿐임. 나머지 약 2,129백만원이 국비일 수 있으나 2026년 지방재정365에 이 사업이 없어 확인 못 함'),
 (2022, '지자체', '서울', '사회적기업사회보험료지원',
  '금액 차이 확인 필요(국비 누락 여부 미확인): 2022년 현황조사 목록 지방비 538백만원이 biz 세부예산 2,152백만원(전액 지방비로 적힘)의 25%뿐임. 나머지 약 1,614백만원이 국비일 수 있으나 2026년 지방재정365에 이 사업이 없어 확인 못 함'),
 (2022, '지자체', '서울', '전통시장노후전선정비사업',
  '금액 차이 확인 필요(국비 누락 여부 미확인): 2022년 현황조사 목록 지방비 593백만원이 biz 세부예산 2,140백만원(전액 지방비로 적힘)의 28%뿐임. 나머지 약 1,547백만원이 국비일 수 있으나 2026년 지방재정365에 이 사업이 없고, 2023~2025년 목록은 이 사업을 국비 0으로 적음'),
 (2022, '지자체', '서울', '전통시장화재알림시설설치사업',
  '금액 차이 확인 필요(국비 누락 여부 미확인): 2022년 현황조사 목록 지방비 167백만원이 biz 세부예산 827백만원(전액 지방비로 적힘)의 20%뿐임. 나머지 약 660백만원이 국비일 수 있으나 2026년 지방재정365에 이 사업이 없고, 2023~2025년 목록은 이 사업을 국비 0으로 적음')
) v(year, gubun, so, n, bigo)
where exists (select 1 from public.biz b where b.year = v.year and b.gubun = v.gubun and b."소관" = v.so and b."세부사업명" = v.n)
on conflict (year, gubun, "소관", "세부사업명") do update set "비고" = excluded."비고", loaded_at = now();

-- 추가(2026-12-26): 국비와 무관한 금액 차이가 있는 대전 2개(원인 미상)
insert into public.biz_sebu_note (year, gubun, "소관", "세부사업명", "비고")
select v.* from (values
 (2022, '지자체', '대전', '소셜벤처특화거리조성',
  '금액 차이 확인 필요(원인 미상): 2022년 현황조사 목록 지방비 3,187.268백만원이 biz 세부예산 3,431.018백만원보다 243.75백만원 적음. 국비 문제는 아닌 것으로 보임(biz에 국비 없음, 2026년 지방재정365에서도 국비 0)'),
 (2022, '지자체', '대전', '창업플랫폼조성',
  '금액 차이 확인 필요(원인 미상): 2022년 현황조사 목록 지방비 1,785.857백만원이 biz 세부예산 1,868.357백만원보다 82.5백만원 적음. 국비 문제는 아닌 것으로 보임(biz에 국비 없음, 2026년 지방재정365 후속사업 대전창업성장캠퍼스활성화도 국비 0)')
) v(year, gubun, so, n, bigo)
where exists (select 1 from public.biz b where b.year = v.year and b.gubun = v.gubun and b."소관" = v.so and b."세부사업명" = v.n)
on conflict (year, gubun, "소관", "세부사업명") do update set "비고" = excluded."비고", loaded_at = now();

-- 추가(2026-12-26): 목록은 세부예산 전액을 지방비로 기재했으나 biz 에는 국비가 있는 7개(목록 쪽 오류 추정)
insert into public.biz_sebu_note (year, gubun, "소관", "세부사업명", "비고")
select v.* from (values
 (2022, '지자체', '경기', '마을기업육성(지정)(균특/지원)',
  '재원 구분 다름(목록 쪽 오류 추정): 2022년 현황조사 목록은 740백만원 전액을 지방비로 적었으나 biz에는 전액 국비로 적혀 있음. 사업명의 ''균특''(국가균형발전특별회계 보조)으로 보아 목록이 국비를 지방비 칸에 적은 것으로 보임'),
 (2022, '지자체', '경기', '사회적기업일자리창출지원(균특/지원)',
  '재원 구분 다름(목록 쪽 오류 추정): 2022년 현황조사 목록은 9,625백만원 전액을 지방비로 적었으나 biz에는 전액 국비로 적혀 있음. 사업명의 ''균특''(국가균형발전특별회계 보조)으로 보아 목록이 국비를 지방비 칸에 적은 것으로 보임'),
 (2022, '지자체', '전북', '청정연료전환지원사업(지원)',
  '재원 구분 다름(목록 쪽 오류 추정): 2022년 현황조사 목록은 170백만원 전액을 지방비로 적었으나 biz에는 전액 국비로 적혀 있음. 목록이 국비를 지방비 칸에 적은 것으로 보임'),
 (2022, '지자체', '충북', '식품소재및반가공산업육성',
  '재원 구분 다름(목록 쪽 오류 추정): 2022년 현황조사 목록은 세부예산 459백만원 전액을 지방비로 적었으나 biz에는 국비 353백만원·지방비 106백만원으로 나뉘어 있음. 목록이 국비를 지방비 칸에 포함한 것으로 보임'),
 (2022, '지자체', '충북', '전통시장주차환경개선사업(건립)',
  '재원 구분 다름·금액 확인 필요: 2022년 현황조사 목록은 세부예산 2,382.66백만원 전액을 지방비로 적었으나 biz 내역에는 국비 2,526.48백만원·지방비 421.08백만원(합계 2,947.56백만원)이 있어 내역 합계가 세부예산보다 564.9백만원 큼'),
 (2022, '지자체', '제주', '사회적기업사업개발(제주시)',
  '재원 구분 다름(목록 쪽 오류 추정): 2022년 현황조사 목록은 세부예산 823백만원 전액을 지방비로 적었으나 biz 내역에는 국비 623백만원만 있음(나머지 200백만원은 내역 없음). 목록이 국비를 지방비 칸에 포함한 것으로 보임'),
 (2022, '지자체', '제주', '사회적기업사업개발(서귀포시)',
  '재원 구분 다름(목록 쪽 오류 추정): 2022년 현황조사 목록은 세부예산 320백만원 전액을 지방비로 적었으나 biz 내역에는 국비 250백만원만 있음(나머지 70백만원은 내역 없음). 목록이 국비를 지방비 칸에 포함한 것으로 보임')
) v(year, gubun, so, n, bigo)
where exists (select 1 from public.biz b where b.year = v.year and b.gubun = v.gubun and b."소관" = v.so and b."세부사업명" = v.n)
on conflict (year, gubun, "소관", "세부사업명") do update set "비고" = excluded."비고", loaded_at = now();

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
    nullif(concat_ws(' / ', max(b."비고"), max(f."비고"), max(n."비고")), '') AS "비고",
    sum(b."국비") AS "국비합",
    sum(b."지방비") AS "지방비합",
    max(b."지방재정365") AS "지방재정365"
   FROM biz b
   LEFT JOIN biz_sebu_fill f
     ON b."세부예산" IS NULL AND f.year = b.year AND f.gubun = b.gubun
    AND f."소관" = b."소관" AND f."세부사업명" = b."세부사업명"
   LEFT JOIN biz_sebu_note n
     ON n.year = b.year AND n.gubun = b.gubun AND n."소관" = b."소관" AND n."세부사업명" = b."세부사업명"
  GROUP BY b.year, b.gubun, b."소관", b."세부사업명", coalesce(b."세부예산", f."세부예산");
