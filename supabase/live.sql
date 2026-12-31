-- 라이브 덱: 진행은 조니딥 관리자만, 참여자는 코드로 지금 장표만 본다 (security.sql 실행 후 한 번 실행)
begin;
create table if not exists public."JD_live_sessions" (
  id uuid primary key default gen_random_uuid(),
  code text unique not null check (code ~ '^\d{4}$'),
  title text not null default '',
  season text not null default '',
  session_n int not null default 0,
  slides jsonb not null default '[]' check (jsonb_typeof(slides) = 'array' and jsonb_array_length(slides) <= 300),
  idx int not null default 0,
  shown_at timestamptz not null default now(),
  on_air boolean not null default false,
  shown_q uuid,
  created_at timestamptz not null default now()
);
create table if not exists public."JD_live_questions" (
  id uuid primary key default gen_random_uuid(),
  session_id uuid not null references public."JD_live_sessions"(id) on delete cascade,
  body text not null,
  name text not null default '',
  done boolean not null default false,
  created_at timestamptz not null default now()
);
create index if not exists jd_live_questions_sid on public."JD_live_questions"(session_id, created_at);
alter table public."JD_live_sessions" enable row level security;
alter table public."JD_live_questions" enable row level security;
revoke all on public."JD_live_sessions", public."JD_live_questions" from anon;
grant select, insert, update, delete on public."JD_live_sessions", public."JD_live_questions" to authenticated;
drop policy if exists jd_admin_all on public."JD_live_sessions";
create policy jd_admin_all on public."JD_live_sessions" for all to authenticated using (public.jd_is_admin()) with check (public.jd_is_admin());
drop policy if exists jd_admin_all on public."JD_live_questions";
create policy jd_admin_all on public."JD_live_questions" for all to authenticated using (public.jd_is_admin()) with check (public.jd_is_admin());

create or replace function public.jd_live_state(p_code text) returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object('title', s.title, 'season', s.season, 'on', s.on_air, 'idx', s.idx,
    'total', jsonb_array_length(s.slides), 'at', s.shown_at, 'now', now(),
    'slide', case when s.on_air then (s.slides -> s.idx) - 'note' end,
    'q', case when s.on_air then (select jsonb_build_object('body', q.body, 'name', q.name) from "JD_live_questions" q where q.id = s.shown_q) end)
  from "JD_live_sessions" s where s.code = p_code
$$;

create or replace function public.jd_live_ask(p_code text, p_body text, p_name text default '') returns boolean
language plpgsql security definer set search_path = public as $$
declare v_sid uuid; b text := btrim(coalesce(p_body, ''));
begin
  select id into v_sid from "JD_live_sessions" where code = p_code and on_air;
  if v_sid is null then raise exception 'closed'; end if;
  if length(b) not between 1 and 300 then raise exception 'bad body'; end if;
  if (select count(*) from "JD_live_questions" where session_id = v_sid) >= 300 then raise exception 'full'; end if;
  insert into "JD_live_questions"(session_id, body, name) values (v_sid, b, left(btrim(coalesce(p_name, '')), 20));
  return true;
end $$;

-- 장표 넘기기: 시각은 서버 기준 (타이머가 모든 화면에서 같게). RLS가 적용되어 관리자만 된다
create or replace function public.jd_live_go(p_id uuid, p_idx int) returns timestamptz
language sql security invoker set search_path = public as $$
  update "JD_live_sessions" set idx = greatest(0, least(jsonb_array_length(slides) - 1, p_idx)), shown_at = now(), on_air = true
  where id = p_id returning shown_at
$$;
revoke all on function public.jd_live_go(uuid, int) from public, anon;
grant execute on function public.jd_live_go(uuid, int) to authenticated;
grant execute on function public.jd_live_state(text), public.jd_live_ask(text, text, text) to anon, authenticated;
commit;
notify pgrst, 'reload schema';
