-- =====================================================================
--  당해년도 추경: 광주·전남 사업 연결 (2026-12-27)
--
--  2026년 7월 광주·전남이 '전남광주통합특별시'로 통합되면서 chugyeong_doc /
--  chugyeong_budget 의 시도가 '전남광주통합특별시'로 변경되었습니다. 그러나 biz 의
--  소관은 기존 '광주'·'전남'이어서, chugyeong_date.sql 판 biz_chugyeong 은
--  시도명이 일치하지 않아 두 지역 사업이 전혀 연결되지 않았습니다.
--
--  이 판의 연결 규칙
--  · 시도가 전남광주통합특별시인 행은 원시도(광주·전남·통합)로 구분합니다.
--    광주 사업 = 원시도 광주(통합 전) + 통합(통합 후) 행, 전남 사업 = 원시도 전남 + 통합 행.
--  · 통합 후 예산서 명칭 끝의 '(광주)'·'(전남)' 표시는 제거하고 비교하며, 표시가 있으면
--    해당 지역 사업에만 연결합니다(표시가 없으면 두 지역 모두 후보).
--  · 차수 순서: 통합 전 회차 → 통합 후 회차. 추경회차 열은 해당 예산서 내 회차(정수) 그대로이고,
--    추경이력의 '차수'는 전남광주만 '광주 1'·'전남 2'·'통합 1'처럼 문자로 표기합니다
--    (웹앱은 이력의 마지막 차수 문자를 라벨로 사용합니다. index.html cgLabel).
--  · 매칭 우선순위: 단위사업이 같은 행(통합 후 행은 단위사업명이 바뀌어 같은 것으로 간주) 우선,
--    다음으로 늦은 차수. 다른 시도는 이전 판과 결과가 같습니다.
--  · 열 이름·순서·형식이 이전 판과 같으므로 biz_chugyeong_all, sebu_search 는 수정하지 않습니다.
--  · 확인(2026-12-27 적용 후): 2026년 광주 27개, 전남 25개 사업 연결. 다른 시도 행 수 변화 없음.
-- =====================================================================

create or replace view public.biz_chugyeong
with (security_invoker = true) as
with c as (
  select b."연도",
         case when b."시도" = '전남광주통합특별시' then b."원시도" else b."시도" end as "시도2",
         b."시도" = '전남광주통합특별시' as jg,
         b."원시도", b."단위사업", b."회차", b."예산액", b."증감", d."상태",
         coalesce(d."의결일", d."게시일") as "날짜",
         case when d."의결일" is not null then '의결' when d."게시일" is not null then '게시' end as "날짜구분",
         case when b."원시도" = '통합' then substring(b."명칭" from '\((광주|전남)\)\s*$') end as sfx,
         -- 차수 순서: 통합 전 회차 → 통합 후 회차
         case when b."원시도" = '통합' then 100 + b."회차" else b."회차" end as ord,
         regexp_replace(
           case when b."원시도" = '통합' then regexp_replace(b."명칭", '\s*\((광주|전남)\)\s*$', '') else b."명칭" end,
           '[[:space:]·ㆍ()\[\]/,.-]', '', 'g') as nk
    from public.chugyeong_budget b
    left join public.chugyeong_doc d on d.id = b.doc_id
   where b."구분" = '세부'
), s as (
  select year, "소관", "세부사업명", max("단위사업") as "단위사업",
         regexp_replace("세부사업명", '[[:space:]·ㆍ()\[\]/,.-]', '', 'g') as nk
    from public.biz
   where gubun = '지자체'
   group by year, "소관", "세부사업명"
), sc as (
  select s.year, s."소관", s."세부사업명", s."단위사업" as su, c.*
    from s
    join c on c."연도" = s.year and c.nk = s.nk
          and (c."시도2" = s."소관"
               or (s."소관" in ('광주', '전남') and c."시도2" = '통합' and (c.sfx is null or c.sfx = s."소관")))
), m as (
  -- 사업별 매칭 1건 선택 — 해당 매칭의 단위사업 기준으로 이력을 수집합니다
  select distinct on (year, "소관", "세부사업명")
         year, "소관", "세부사업명", "단위사업" as cu,
         "예산액", "증감", "회차", "상태", "날짜", "날짜구분"
    from sc
   order by year, "소관", "세부사업명",
            ("단위사업" is not distinct from su or "원시도" = '통합') desc, ord desc
), h as (
  -- 차수별 이력: 사업·차수별 1행(단위사업이 매칭과 같은 쪽 우선)
  select distinct on (sc.year, sc."소관", sc."세부사업명", sc.ord)
         sc.year, sc."소관", sc."세부사업명", sc.ord, sc.jg, sc."원시도", sc."회차",
         sc."예산액", sc."증감", sc."상태", sc."날짜", sc."날짜구분"
    from sc
    join m on m.year = sc.year and m."소관" = sc."소관" and m."세부사업명" = sc."세부사업명"
   order by sc.year, sc."소관", sc."세부사업명", sc.ord, (sc."단위사업" is not distinct from m.cu) desc
), hj as (
  select year, "소관", "세부사업명",
         json_agg(json_build_object(
           '차수', case when jg then to_json("원시도" || ' ' || "회차") else to_json("회차") end,
           '예산', round("예산액" / 1000.0, 3), '증감', round("증감" / 1000.0, 3),
           '상태', "상태", '날짜', "날짜", '날짜구분', "날짜구분") order by ord) as j
    from h
   group by year, "소관", "세부사업명"
)
select m.year, m."소관", m."세부사업명",
       round(m."예산액" / 1000.0, 3) as "당해추경",      -- 백만원
       round(m."증감"   / 1000.0, 3) as "추경증감",      -- 해당 차수의 증감, 백만원
       m."회차"  as "추경회차",
       m."상태"  as "추경상태",                           -- 확정 · 확정(추정) · 제출안
       m."날짜"  as "추경일",
       m."날짜구분" as "추경일구분",                      -- 의결 · 게시 · null
       hj.j      as "추경이력"
  from m
  left join hj on hj.year = m.year and hj."소관" = m."소관" and hj."세부사업명" = m."세부사업명";

revoke all on public.biz_chugyeong from anon, authenticated;
grant select on public.biz_chugyeong to authenticated;
