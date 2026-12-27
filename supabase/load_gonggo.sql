-- =====================================================================
--  biz_info: 공고정보 적재 함수 load_gonggo (2026-12-27)
--
--  PC 의 공고 수집 프로그램이 HTTPS 로 부르는 적재 함수입니다(load_lofin_sebu_exec 와 같은 방식).
--    POST https://<project>.supabase.co/rest/v1/rpc/load_gonggo
--    headers: apikey: <publishable key>,  Content-Type: application/json
--    body   : {"p_token": "<적재 토큰>", "p_rows": [ {공고 행}, ... ]}   (한 번에 2,000행까지)
--  토큰은 private.load_token(name = 'gonggo') 에 sha256 값만 보관합니다. 토큰 원문은 저장소·DB 어디에도 두지 않습니다.
--
--  행(p_rows 의 각 객체) 열 = gonggo 열 이름 그대로(id 제외):
--    year(사업 연도, 없으면 공고일의 연도), 소관, 세부사업명, 내역사업명, 관리사업, 공고명*, 세부분야, 내역분야,
--    수행기관, 신청기간, 공고일(YYYY-MM-DD), 공고ID*, 공고문, 매핑출처, 지원내용, 링크ID, 링크종류, 공고문키, 공고출처*(기업마당|IRIS)
--    (* 필수)  매핑출처: 미매핑 | 자동(높음) | 자동(보통) | 자동(낮음) | 확정(매핑목록) | 확정(수동). 세부사업명이 없으면 '미매핑'.
--  처리 규칙
--    · 형식이 틀린 행이 하나라도 있으면 묶음 전체를 거부합니다(몇 번째 행인지 오류 문구에 표시). 조용히 버리지 않습니다.
--    · (year, 공고ID, 소관, 세부사업명, 내역사업명) 이 이미 있는 행은 건너뜁니다(묶음 안의 중복도 한 번만).
--    · 사업 연결이 없는(미매핑) 행은 같은 연도·공고ID 행이 이미 있으면 건너뜁니다.
--    · gonggo 는 잠긴 표라 추가만 합니다. 이미 있는 행의 내용 변경(신청기간 수정 등)은 반영되지 않습니다.
--    · id 는 gonggo 의 자동 번호(identity)가 매깁니다. 동시 실행은 advisory lock 으로 한 번에 하나씩 처리합니다.
--    · 세부사업명이 biz 의 같은 연도·소관 세부사업명(띄어쓰기 무시)과 맞지 않아도 넣되, 결과의 name_unmatched 로 알려 줍니다.
--  실행마다 gonggo_load_log 에 한 줄 남깁니다.
--  ※ 한 번만 실행하는 용도입니다. (2026-12-27 DB 적용 완료)
-- =====================================================================

create table if not exists public.gonggo_load_log (
  id bigserial primary key,
  at timestamptz not null default now(),
  received integer not null,
  inserted integer not null,
  skipped_dup integer not null,
  skipped_unlinked integer not null,
  name_unmatched integer not null,
  max_gonggo_date text
);
comment on table public.gonggo_load_log is 'load_gonggo 실행 기록(받은 행·추가한 행·건너뛴 행). supabase/load_gonggo.sql';
alter table public.gonggo_load_log enable row level security;
drop policy if exists gonggo_load_log_read on public.gonggo_load_log;
create policy gonggo_load_log_read on public.gonggo_load_log for select to authenticated using (true);
revoke all on public.gonggo_load_log from anon, authenticated;
grant select on public.gonggo_load_log to authenticated;

create or replace function public.load_gonggo(p_token text, p_rows jsonb)
returns jsonb
language plpgsql
security definer
set search_path to ''
as $$
declare
  v_recv int; v_ins int := 0; v_dup int := 0; v_unl int := 0; v_unm int := 0;
  v_bad record; v_first bigint; v_last bigint; v_max text;
begin
  if not exists (select 1 from private.load_token
                  where name = 'gonggo'
                    and token_sha256 = encode(sha256(convert_to(coalesce(p_token, ''), 'UTF8')), 'hex')) then
    raise exception 'invalid token' using errcode = '42501';
  end if;
  if p_rows is null or jsonb_typeof(p_rows) <> 'array' then
    raise exception 'p_rows 는 JSON 배열이어야 합니다' using errcode = '22023';
  end if;
  v_recv := jsonb_array_length(p_rows);
  if v_recv > 2000 then
    raise exception '한 번에 2,000행까지 보낼 수 있습니다(받은 행 %)', v_recv using errcode = '22023';
  end if;

  perform pg_advisory_xact_lock(hashtext('public.load_gonggo'));

  drop table if exists pg_temp._gg_in;
  create temp table _gg_in on commit drop as
  select x.ord::int as rn,
         coalesce(r.year, case when r."공고일" ~ '^\d{4}-' then left(r."공고일", 4)::int end) as year,
         nullif(btrim(r."소관"), '') as "소관", nullif(btrim(r."세부사업명"), '') as "세부사업명",
         nullif(btrim(r."내역사업명"), '') as "내역사업명", nullif(btrim(r."관리사업"), '') as "관리사업",
         nullif(btrim(r."공고명"), '') as "공고명", nullif(btrim(r."세부분야"), '') as "세부분야",
         nullif(btrim(r."내역분야"), '') as "내역분야", nullif(btrim(r."수행기관"), '') as "수행기관",
         nullif(btrim(r."신청기간"), '') as "신청기간", nullif(btrim(r."공고일"), '') as "공고일",
         nullif(btrim(r."공고ID"), '') as "공고ID", nullif(btrim(r."공고문"), '') as "공고문",
         nullif(btrim(r."매핑출처"), '') as "매핑출처", nullif(btrim(r."지원내용"), '') as "지원내용",
         nullif(btrim(r."링크ID"), '') as "링크ID", nullif(btrim(r."링크종류"), '') as "링크종류",
         nullif(btrim(r."공고문키"), '') as "공고문키", nullif(btrim(r."공고출처"), '') as "공고출처"
    from jsonb_array_elements(p_rows) with ordinality as x(e, ord)
    cross join lateral jsonb_to_record(x.e) as r(
         year int, "소관" text, "세부사업명" text, "내역사업명" text, "관리사업" text, "공고명" text,
         "세부분야" text, "내역분야" text, "수행기관" text, "신청기간" text, "공고일" text, "공고ID" text,
         "공고문" text, "매핑출처" text, "지원내용" text, "링크ID" text, "링크종류" text, "공고문키" text, "공고출처" text);

  update pg_temp._gg_in set "매핑출처" = '미매핑' where "세부사업명" is null and "매핑출처" is null;

  select rn, case
      when "공고ID" is null then '공고ID 없음'
      when "공고명" is null then '공고명 없음'
      when "공고출처" is null or "공고출처" not in ('기업마당', 'IRIS') then '공고출처는 기업마당 또는 IRIS'
      when "공고일" is not null and "공고일" !~ '^\d{4}-\d{2}-\d{2}$' then '공고일은 YYYY-MM-DD'
      when year is null or year not between 2022 and 2100 then '사업 연도(year) 없음 또는 범위 밖'
      when "세부사업명" is null and "내역사업명" is not null then '내역사업명만 있고 세부사업명 없음'
      when "세부사업명" is null and "매핑출처" <> '미매핑' then '세부사업명이 없으면 매핑출처는 미매핑'
      when "세부사업명" is not null and coalesce("매핑출처", '') not in
           ('자동(높음)', '자동(보통)', '자동(낮음)', '확정(매핑목록)', '확정(수동)') then '매핑출처 값이 올바르지 않음'
    end as why
    into v_bad
    from pg_temp._gg_in
   where "공고ID" is null or "공고명" is null or "공고출처" is null or "공고출처" not in ('기업마당', 'IRIS')
      or year is null or year not between 2022 and 2100
      or ("공고일" is not null and "공고일" !~ '^\d{4}-\d{2}-\d{2}$')
      or ("세부사업명" is null and ("내역사업명" is not null or "매핑출처" <> '미매핑'))
      or ("세부사업명" is not null and coalesce("매핑출처", '') not in
           ('자동(높음)', '자동(보통)', '자동(낮음)', '확정(매핑목록)', '확정(수동)'))
   order by rn limit 1;
  if found then
    raise exception '%번째 행: % (묶음 전체를 넣지 않았습니다)', v_bad.rn, v_bad.why using errcode = '22023';
  end if;

  --  건너뛸 행 표시: 0 = 넣음, 1 = 같은 행 있음(DB 또는 묶음 앞쪽), 2 = 미매핑인데 같은 연도·공고ID 가 이미 있음
  alter table pg_temp._gg_in add column skip int not null default 0;
  update pg_temp._gg_in i set skip = 1
   where exists (select 1 from public.gonggo g
                  where g.year = i.year and g."공고ID" = i."공고ID"
                    and coalesce(g."소관", '') = coalesce(i."소관", '')
                    and coalesce(g."세부사업명", '') = coalesce(i."세부사업명", '')
                    and coalesce(g."내역사업명", '') = coalesce(i."내역사업명", ''))
      or exists (select 1 from pg_temp._gg_in j
                  where j.rn < i.rn and j.year = i.year and j."공고ID" = i."공고ID"
                    and coalesce(j."소관", '') = coalesce(i."소관", '')
                    and coalesce(j."세부사업명", '') = coalesce(i."세부사업명", '')
                    and coalesce(j."내역사업명", '') = coalesce(i."내역사업명", ''));
  update pg_temp._gg_in i set skip = 2
   where skip = 0 and i."세부사업명" is null
     and (exists (select 1 from public.gonggo g where g.year = i.year and g."공고ID" = i."공고ID")
          or exists (select 1 from pg_temp._gg_in j where j.year = i.year and j."공고ID" = i."공고ID"
                                                      and j."세부사업명" is not null and j.skip = 0));

  with ins as (
  insert into public.gonggo (year, "소관", "세부사업명", "내역사업명", "관리사업", "공고명", "세부분야", "내역분야",
                             "수행기관", "신청기간", "공고일", "공고ID", "공고문", "매핑출처", "지원내용", "링크ID",
                             "링크종류", "공고문키", "공고출처")
  select year, "소관", "세부사업명", "내역사업명", "관리사업", "공고명",
         "세부분야", "내역분야", "수행기관", "신청기간", "공고일", "공고ID", "공고문", "매핑출처", "지원내용",
         "링크ID", "링크종류", "공고문키", "공고출처"
    from pg_temp._gg_in where skip = 0 order by rn
  returning id)
  select count(*), min(id), max(id) into v_ins, v_first, v_last from ins;

  select count(*) filter (where skip = 1), count(*) filter (where skip = 2),
         count(*) filter (where skip = 0 and "세부사업명" is not null and not exists (
            select 1 from public.biz b where b.year = i.year and b."소관" = i."소관"
                                         and replace(b."세부사업명", ' ', '') = replace(i."세부사업명", ' ', ''))),
         max("공고일") filter (where skip = 0)
    into v_dup, v_unl, v_unm, v_max
    from pg_temp._gg_in i;

  insert into public.gonggo_load_log (received, inserted, skipped_dup, skipped_unlinked, name_unmatched, max_gonggo_date)
  values (v_recv, v_ins, v_dup, v_unl, v_unm, v_max);

  return jsonb_build_object('received', v_recv, 'inserted', v_ins, 'skipped_dup', v_dup,
                            'skipped_unlinked', v_unl, 'name_unmatched', v_unm, 'max_gonggo_date', v_max,
                            'first_id', v_first, 'last_id', v_last);
end;
$$;
comment on function public.load_gonggo(text, jsonb) is '공고정보 적재(PC 수집 프로그램용, 토큰 필요, 새 행만 추가). supabase/load_gonggo.sql';
revoke all on function public.load_gonggo(text, jsonb) from public;
grant execute on function public.load_gonggo(text, jsonb) to anon, authenticated, service_role;

insert into public.db_table_guide ("이름", "묶음", "단위", "기준_주의", "연결열", "쓰는곳", updated_at) values
 ('gonggo_load_log', '1 지원사업·공고', '건',
  'load_gonggo(공고 적재 함수) 실행 기록. 받은 행·추가한 행·중복으로 건너뛴 행·이름이 biz 와 안 맞는 행 수. 적재가 멈췄는지 확인할 때 봄',
  '-', 'load_gonggo', now())
on conflict do nothing;
