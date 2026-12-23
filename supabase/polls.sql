-- 조니딥 일정 조사
create table if not exists public."JD_polls" (
  id uuid primary key default gen_random_uuid(),
  title text not null,
  description text,
  start_date date not null,
  end_date date not null,
  mode text not null default 'named' check (mode in ('named', 'anonymous')),
  open boolean not null default true,
  created_at timestamptz not null default now()
);

create table if not exists public."JD_poll_responses" (
  id uuid primary key default gen_random_uuid(),
  poll_id uuid not null references public."JD_polls"(id) on delete cascade,
  name text,
  want date[] not null default '{}',
  cannot date[] not null default '{}',
  created_at timestamptz not null default now()
);

alter table public."JD_polls" enable row level security;
alter table public."JD_poll_responses" enable row level security;

drop policy if exists jd_admin_all on public."JD_polls";
drop policy if exists jd_public_read on public."JD_polls";
drop policy if exists jd_admin_all on public."JD_poll_responses";
drop policy if exists jd_public_insert on public."JD_poll_responses";

create policy jd_admin_all on public."JD_polls" for all to authenticated
  using (public.jd_is_admin()) with check (public.jd_is_admin());
create policy jd_public_read on public."JD_polls" for select using (true);

create policy jd_admin_all on public."JD_poll_responses" for all to authenticated
  using (public.jd_is_admin()) with check (public.jd_is_admin());
-- 응답은 누구나 제출만. 열린 조사만, 익명 조사는 이름 없이만.
create policy jd_public_insert on public."JD_poll_responses" for insert
  with check (exists (
    select 1 from public."JD_polls" p
    where p.id = poll_id and p.open
      and (p.mode = 'named' and coalesce(trim(name), '') <> '' or p.mode = 'anonymous' and name is null)
  ));
