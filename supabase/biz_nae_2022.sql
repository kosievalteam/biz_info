-- ※ 2026-12-27: 3) 의 biz_sebu_note 는 biz_sebu_patch("비고" 열)로 옮겨졌습니다(supabase/merge_list_sebu_patch.sql).
-- =====================================================================
--  2022년 중앙부처 내역사업 보완 (2026-12-27, DB 적용 완료)
--
--  2022년 biz 행은 모두 잠겨 있어(data_lock_frozen) 고칠 수 없으므로, 보충 표 2개에 넣고
--  뷰 biz_nae 가 biz 위에 겹쳐 보여 줍니다. 웹앱의 내역 검색(naeyeok_search)은 biz 대신 biz_nae 를 읽습니다.
--
--  1) biz_nae_fix  : 내역 바로잡기·추가. 대체_id 가 있으면 그 biz 행의 내역사업명·내역예산을 바꿔 보여 주고,
--                    없으면 같은 세부사업에 새 내역 행을 더합니다(세부 단위 값은 그 세부의 첫 biz 행에서 가져옴,
--                    id 는 -fix.id 로 음수).
--  2) biz_nae_fill : 빈 내역목적·내역산출근거 채우기(biz 값이 비어 있을 때만 씀).
--                    2022년 예산서(sme_budget/2022)에서 그 내역의 단락만 뽑은 것입니다. 적재문은 이 파일에 없습니다
--                    (자료는 DB 에만, 67행: 목적 44·산출근거 27).
--                    빈칸은 목적 159·산출근거 399행이었는데, 나머지는 예산서에 그 내역만의 글이 없습니다
--                    (세부사업 하나로만 적은 사업설명자료 서식 180개 문서에는 산출근거 단락이 아예 없음).
--                    목적이 빈 내역은 웹앱이 세부목적·세부내용을 대신 보여 줍니다.
--  3) biz_sebu_note: 세부예산(2022년 현황조사 목록 값)이 예산서와 다른 4개 사업에 설명을 붙입니다.
-- =====================================================================

create table if not exists public.biz_nae_fix (
  id bigserial primary key,
  year integer not null,
  gubun text not null,
  "소관" text not null,
  "세부사업명" text not null,
  "대체_id" bigint unique,          -- 바꿔 보여 줄 biz.id (null 이면 새 내역)
  "내역사업명" text,                -- null 이면 biz 값 그대로
  "내역예산" numeric,               -- 백만원, null 이면 biz 값 그대로
  "비고" text not null,             -- 무엇을 왜 바꿨는지(내역비고 끝에 붙여 보여 줌)
  loaded_at timestamptz not null default now(),
  check ("대체_id" is not null or ("내역사업명" is not null and "내역예산" is not null))
);
comment on table public.biz_nae_fix is '잠긴 biz 내역의 바로잡기·추가(2022년 중앙부처). biz_nae 뷰가 겹쳐 보여 줌. supabase/biz_nae_2022.sql';

create table if not exists public.biz_nae_fill (
  biz_id bigint primary key,
  "내역목적" text,
  "내역산출근거" text,
  "출처" text not null,             -- 예산서키
  loaded_at timestamptz not null default now()
);
comment on table public.biz_nae_fill is '잠긴 biz 의 빈 내역목적·내역산출근거 보충(2022년 예산서에서 뽑음). biz_nae 뷰가 biz 값이 빌 때만 씀. supabase/biz_nae_2022.sql';

do $$ declare t text; begin
  foreach t in array array['biz_nae_fix', 'biz_nae_fill'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('drop policy if exists %I on public.%I', t || '_read', t);
    execute format('create policy %I on public.%I for select to authenticated using (true)', t || '_read', t);
    execute format('revoke all on public.%I from anon, authenticated', t);
    execute format('grant select on public.%I to authenticated', t);
  end loop;
end $$;

-- 1) 내역 바로잡기·추가 (근거: 2022년 예산서, 그것이 비었거나 내역 금액이 없으면 2023년 예산서의 '2022년 계획액(당초)')
insert into public.biz_nae_fix (year, gubun, "소관", "세부사업명", "대체_id", "내역사업명", "내역예산", "비고")
select 2022, '중앙부처', b."소관", b."세부사업명", v.rid, v.nm, v.amt, v.note
  from (values
    -- 방송장비: 2022년 예산서 파일이 빈 문서. 내역예산 124,200 은 1,242 의 잘못(세부예산 1,822 = 1,242 + 580)
    (11220::bigint, null::bigint, null::text, 1242::numeric,
     '내역예산 124,200 → 1,242백만원으로 바로잡음(2023년 예산서의 2022년 당초 계획액. 2022년 예산서 파일은 빈 문서)'),
    (null, 11220, '공공방송장비시장활성화기반조성', 580,
     '빠진 내역 추가(2023년 예산서의 2022년 당초 계획액 580백만원)'),
    -- HACCP: 2022년 예산서 '지원 금액(2022예산)' 표의 HACCP 인증지원 2,500 (목록 세부예산도 2,500)
    (11498, null, null, 2500,
     '내역예산 2,700 → 2,500백만원으로 바로잡음(2022년 예산서 지원 금액 표의 2022년 예산)'),
    -- 산업혁신기반구축(R&D): 2022년 사업설명자료가 없어 세부사업 한 줄이던 것을 2023년 예산서의 2022년 본예산 내역 3개로 나눔
    (13250, null, '산업혁신기반구축', 157017,
     '세부사업 한 줄을 내역 3개로 나눔(2023년 예산서의 2022년 본예산): 이 행 167,217 → 157,017백만원'),
    (null, 13250, '대학혁신기반센터(UIC)', 4800,
     '내역 추가(2023년 예산서의 2022년 본예산 4,800백만원)'),
    (null, 13250, '산업혁신기술지원플랫폼구축', 5400,
     '내역 추가(2023년 예산서의 2022년 본예산 5,400백만원)'),
    -- 에너지진단보조: 2022년 본예산 9,400 은 모두 건물에너지진단정보DB구축(2023년 예산서). 2023년 biz 내역명과 같게
    (13249, null, '건물에너지진단정보DB구축', null,
     '내역사업명 에너지진단보조 → 건물에너지진단정보DB구축(2023년 예산서의 2022년 본예산 9,400백만원이 모두 이 내역)')
  ) v(rid, tmpl, nm, amt, note)
  join public.biz b on b.id = coalesce(v.rid, v.tmpl)
 where not exists (select 1 from public.biz_nae_fix x
                    where x."세부사업명" = b."세부사업명" and x."비고" = v.note);

-- 2) biz_nae_fill: 적재문 없음(위 설명 참고).

-- 3) 세부예산이 예산서와 다른 사업 설명 (biz_sebu 뷰가 비고 끝에 붙임)
insert into public.biz_sebu_note (year, gubun, "소관", "세부사업명", "비고") values
 (2022, '중앙부처', '농림축산식품부', '스마트팜ICT기자재국가표준확산지원',
  '세부예산 4,100백만원은 2022년 현황조사 목록 값(2021년 본예산과 같음). 2022년 예산서 확정 예산은 5,000백만원으로 내역 6개 합계와 같음'),
 (2022, '중앙부처', '산업통상부', '해외플랜트진출확대',
  '세부예산 500백만원은 2022년 현황조사 목록 값. 2022년 예산서 세부사업 총액은 8,667백만원(내역 9개)이고, 실린 내역 조선해양기자재수출역량강화 930백만원은 예산서 값'),
 (2022, '중앙부처', '식품의약품안전처', '의약품품질고도화',
  '세부예산 150백만원은 2022년 현황조사 목록 값. 2022년 예산서 세부사업 총액은 7,975백만원. 내역 의약품허가특허연계제도운영 767백만원은 2023년 예산과 같은 값으로, 2022년 예산서(사업설명 발췌본)에는 내역 금액이 없어 확인하지 못함'),
 (2022, '중앙부처', '식품의약품안전처', 'HACCP제도활성화',
  '세부예산 2,500백만원은 2022년 현황조사 목록 값으로 HACCP 인증지원 내역 금액과 같음. 2022년 예산서 세부사업 총액은 5,971백만원')
on conflict (year, gubun, "소관", "세부사업명") do update set "비고" = excluded."비고", loaded_at = now();

-- 4) 뷰: biz 열 그대로 + 보충 반영. 열 순서는 biz 와 같고 끝에 "내역보충"(바꾼 까닭)이 붙습니다.
create or replace view public.biz_nae with (security_invoker = true) as
select b.id, b.year, b.gubun, b."소관", b."회계명", b."세부분야", b."세부사업명", b."세부예산",
       b."내역분야", b."통계목",
       coalesce(x."내역사업명", b."내역사업명") as "내역사업명",
       coalesce(x."내역예산", b."내역예산") as "내역예산",
       b."국비", b."지방비", b."세부목적", b."수혜대상",
       coalesce(nullif(btrim(b."내역목적"), ''), f."내역목적") as "내역목적",
       b."세부지원", b."내역지원", b."세부기간", b."내역기간", b."세부추진기관", b."내역추진기관",
       b."프로그램", b."단위사업", b."근거법령", b."지원규모", b."예산서",
       b."지원분야대분류", b."지원분야중분류", b."지원분야소분류", b."지원산업", b."성과평가", b."평가등급",
       coalesce(nullif(btrim(b."내역산출근거"), ''), f."내역산출근거") as "내역산출근거",
       b."전전년결산", b."전년본예산", b."전년추경", b."예산증감액", b."기능", b."세부내용", b."지방재정365",
       b."공고지원내용", b."비고",
       nullif(concat_ws(' / ', b."내역비고", x."비고",
              case when f.biz_id is not null and (nullif(btrim(b."내역목적"), '') is null and f."내역목적" is not null
                                                  or nullif(btrim(b."내역산출근거"), '') is null and f."내역산출근거" is not null)
                   then '목적·산출근거 일부는 2022년 예산서에서 보충' end), '') as "내역비고",
       b."예산서키", b."공고지원대상",
       nullif(concat_ws(' / ', x."비고", case when f.biz_id is not null then '내역목적·산출근거 보충: ' || f."출처" end), '') as "내역보충"
  from public.biz b
  left join public.biz_nae_fix x on x."대체_id" = b.id
  left join public.biz_nae_fill f on f.biz_id = b.id
union all
select -x.id, t.year, t.gubun, t."소관", t."회계명", t."세부분야", t."세부사업명", t."세부예산",
       t."내역분야", null, x."내역사업명", x."내역예산", null, null, t."세부목적", t."수혜대상",
       null, t."세부지원", null, t."세부기간", null, t."세부추진기관", null,
       t."프로그램", t."단위사업", t."근거법령", t."지원규모", t."예산서",
       t."지원분야대분류", t."지원분야중분류", t."지원분야소분류", t."지원산업", t."성과평가", t."평가등급",
       null, t."전전년결산", t."전년본예산", t."전년추경", t."예산증감액", t."기능", t."세부내용", t."지방재정365",
       t."공고지원내용", t."비고", x."비고", t."예산서키", t."공고지원대상", x."비고"
  from public.biz_nae_fix x
  join lateral (select * from public.biz b
                 where b.year = x.year and b.gubun = x.gubun and b."소관" = x."소관" and b."세부사업명" = x."세부사업명"
                 order by b.id limit 1) t on true
 where x."대체_id" is null;
comment on view public.biz_nae is 'biz + 내역 보충(biz_nae_fix 바로잡기·추가, biz_nae_fill 목적·산출근거). naeyeok_search 가 읽음. supabase/biz_nae_2022.sql';
revoke all on public.biz_nae from anon, authenticated;
grant select on public.biz_nae to authenticated;

-- 5) naeyeok_search: 본문은 그대로 두고 읽는 곳만 biz → biz_nae (eval_report.sql·perf_grade.sql 판 기준)
do $$ declare d text; begin
  d := pg_get_functiondef('public.naeyeok_search(integer[],text,text[],text[],text[],text,boolean,boolean,boolean,text,boolean,integer,integer)'::regprocedure);
  if position('from public.biz b' in d) > 0 then
    execute replace(d, 'from public.biz b', 'from public.biz_nae b');
  elsif position('from public.biz_nae b' in d) = 0 then
    raise exception 'naeyeok_search 본문에서 from public.biz b 를 찾지 못함';
  end if;
end $$;
