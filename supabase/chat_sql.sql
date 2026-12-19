-- =====================================================================
--  챗봇(사업돋보기 도우미)용 읽기 전용 SQL 실행 함수  (2026-12-19)
--
--  Edge Function `biz-chat` 이 **로그인한 사용자의 토큰으로** 부릅니다.
--   · SECURITY INVOKER — 부른 사람 권한 그대로 돌아갑니다. RLS 가 그대로 걸리고,
--     화면에서 볼 수 없는 자료는 챗봇도 볼 수 없습니다.
--   · STABLE + 바깥 SELECT 로 감싸서 실행 — INSERT/UPDATE/DELETE/DDL 이 들어가면
--     Postgres 가 거부합니다(쓰기 CTE 는 하위질의에 둘 수 없음).
--   · 세미콜론으로 이은 여러 문장, SELECT/WITH 가 아닌 문장은 받지 않습니다.
--   · 돌려주는 행 수는 최대 p_limit(기본 200, 최대 500)행입니다.
--   · 실행 시간은 authenticated 역할의 statement_timeout(Supabase 기본 8초)을 따릅니다.
--
--  다시 실행해도 됩니다(create or replace).
-- =====================================================================

create or replace function public.chat_sql(p_sql text, p_limit integer default 200)
returns jsonb
language plpgsql
stable
security invoker
set search_path = public, extensions
as $$
declare
  v_sql  text;
  v_lim  int := least(greatest(coalesce(p_limit, 200), 1), 500);
  v_rows jsonb;
  v_n    int;
begin
  if auth.uid() is null then
    raise exception '로그인이 필요합니다.' using errcode = '42501';
  end if;

  v_sql := btrim(coalesce(p_sql, ''));
  v_sql := regexp_replace(v_sql, ';\s*$', '');          -- 끝의 세미콜론 하나는 봐줍니다

  if v_sql = '' then
    raise exception 'SQL 이 비어 있습니다.';
  end if;
  if position(';' in v_sql) > 0 then
    raise exception '한 번에 SELECT 문 하나만 실행할 수 있습니다.';
  end if;
  if v_sql !~* '^\s*(select|with)\M' then
    raise exception 'SELECT(또는 WITH … SELECT) 문만 실행할 수 있습니다.';
  end if;
  --  읽기 전용이라도 서버를 붙잡거나 바깥과 통신하는 함수는 막습니다.
  if v_sql ~* '\m(pg_sleep\w*|pg_read\w*|pg_ls\w*|pg_stat_file|lo_\w+|dblink\w*|http\w*|set_config|pg_terminate_backend|pg_cancel_backend|pg_advisory\w*|dl_take|chat_log_add|chat_take|upsert_\w+|apply_\w+)\s*\('
  then
    raise exception '이 함수는 챗봇 조회에서 쓸 수 없습니다.';
  end if;

  execute format(
    'select coalesce(jsonb_agg(t), ''[]''::jsonb), count(*)::int from (select * from (%s) q limit %s) t',
    v_sql, v_lim + 1)
  into v_rows, v_n;

  if v_n > v_lim then
    v_rows := v_rows - v_lim;                             -- 한 줄 더 읽은 것은 잘림 표시에만 씁니다
  end if;

  return jsonb_build_object(
    'rows', v_rows,
    'n', least(v_n, v_lim),
    'truncated', v_n > v_lim);
end;
$$;

revoke all on function public.chat_sql(text, integer) from public, anon;
grant execute on function public.chat_sql(text, integer) to authenticated;

comment on function public.chat_sql(text, integer) is
  '챗봇(biz-chat Edge Function)용 읽기 전용 SELECT 실행. SECURITY INVOKER 라 RLS 가 그대로 적용됨. supabase/chat_sql.sql';
