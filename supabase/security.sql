-- 조니딥 Supabase 보안 설정
-- Supabase 대시보드 → SQL Editor에서 통째로 실행
-- 실행 전: 아래 '여기에-관리자-이메일' 을 관리자 계정 이메일로 바꿀 것 (이 파일에는 저장하지 말 것)

-- ── 1. 관리자 목록 ────────────────────────────────
create table if not exists public.jd_admins (email text primary key);
alter table public.jd_admins enable row level security;
insert into public.jd_admins (email) values (lower('여기에-관리자-이메일')) on conflict do nothing;

create or replace function public.jd_is_admin() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from public.jd_admins
    where email = lower(coalesce(auth.jwt() ->> 'email', ''))
  )
$$;
grant execute on function public.jd_is_admin() to anon, authenticated;

-- ── 2. 기존 정책 제거 + RLS 켜기 ──────────────────
do $$
declare r record;
begin
  for r in
    select schemaname, tablename, policyname from pg_policies
    where schemaname = 'public' and tablename in (
      'JD_site_settings','JD_session_messages','JD_programs','JD_gallery','JD_books',
      'JD_applications','JD_recommended_authors','JD_columns','JD_reflections','JD_proposals')
  loop
    execute format('drop policy %I on %I.%I', r.policyname, r.schemaname, r.tablename);
  end loop;
end $$;

alter table public."JD_site_settings"       enable row level security;
alter table public."JD_session_messages"    enable row level security;
alter table public."JD_programs"            enable row level security;
alter table public."JD_gallery"             enable row level security;
alter table public."JD_books"               enable row level security;
alter table public."JD_applications"        enable row level security;
alter table public."JD_recommended_authors" enable row level security;
alter table public."JD_columns"             enable row level security;
alter table public."JD_reflections"         enable row level security;
alter table public."JD_proposals"           enable row level security;

-- ── 3. 관리자는 모든 테이블 전체 권한 ──────────────
do $$
declare t text;
begin
  foreach t in array array[
    'JD_site_settings','JD_session_messages','JD_programs','JD_gallery','JD_books',
    'JD_applications','JD_recommended_authors','JD_columns','JD_reflections','JD_proposals']
  loop
    execute format(
      'create policy jd_admin_all on public.%I for all to authenticated using (public.jd_is_admin()) with check (public.jd_is_admin())', t);
  end loop;
end $$;

-- ── 4. 홈페이지 공개 데이터: 누구나 읽기만 ─────────
create policy jd_public_read on public."JD_programs"            for select using (true);
create policy jd_public_read on public."JD_gallery"             for select using (true);
create policy jd_public_read on public."JD_books"               for select using (true);
create policy jd_public_read on public."JD_recommended_authors" for select using (true);
create policy jd_public_read on public."JD_columns"             for select using (true);
create policy jd_public_read on public."JD_proposals"           for select using (true);

-- 사이트 설정: 회원·회비, PIN 목록만 비공개
create policy jd_public_read on public."JD_site_settings"
  for select using (key not in ('members_v1', 's9_member_pins'));
-- 커뮤니티 목표(s9_goals)는 멤버가 직접 저장
create policy jd_public_goals_insert on public."JD_site_settings"
  for insert with check (key = 's9_goals');
create policy jd_public_goals_update on public."JD_site_settings"
  for update using (key = 's9_goals') with check (key = 's9_goals');

-- ── 5. 커뮤니티: 질문·기분 등록, 성찰 등록 ─────────
create policy jd_public_read on public."JD_session_messages" for select using (true);
create policy jd_public_insert on public."JD_session_messages"
  for insert with check (type in ('question_book', 'question_work', 'question_feeling', 'mood'));
create policy jd_public_mood_update on public."JD_session_messages"
  for update using (type = 'mood') with check (type = 'mood');

create policy jd_public_read   on public."JD_reflections" for select using (true);
create policy jd_public_insert on public."JD_reflections" for insert with check (true);

-- ── 6. 신청서: 누구나 제출만, 열람은 관리자만 ──────
create policy jd_public_insert on public."JD_applications" for insert with check (true);

-- ── 7. 커뮤니티 PIN: 목록 대신 확인 결과만 ──────────
create or replace function public.jd_s9_pinmap() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare
  pinmap jsonb := '{}';
  a record; f jsonb; nm text; ph text; ov text;
begin
  for a in select fields from public."JD_applications" where season like '시즌 9%' loop
    begin
      f := a.fields::text::jsonb;
      if jsonb_typeof(f) = 'string' then f := (f #>> '{}')::jsonb; end if;
      nm := trim(regexp_replace(
              coalesce(nullif(f ->> '성함', ''), nullif(f ->> '성함을 알려주세요.', ''), nullif(f ->> '이름', ''), ''),
              '\s*[\(（].*?[\)）]', '', 'g'));
      ph := regexp_replace(coalesce(f ->> '전화번호', ''), '\D', '', 'g');
      if nm <> '' and length(ph) >= 4 then
        pinmap := pinmap || jsonb_build_object(nm, right(ph, 4));
      end if;
    exception when others then null;
    end;
  end loop;
  select value into ov from public."JD_site_settings" where key = 's9_member_pins';
  if ov is not null then
    begin pinmap := pinmap || ov::jsonb; exception when others then null; end;
  end if;
  return pinmap;
end $$;
revoke all on function public.jd_s9_pinmap() from public, anon, authenticated;

-- 멤버 이름 목록 + PIN 필요 여부
create or replace function public.jd_s9_members() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare mv jsonb; s jsonb; pins jsonb := public.jd_s9_pinmap(); out jsonb := '[]';
begin
  select value::jsonb into mv from public."JD_site_settings" where key = 'members_v1';
  select e.v into s from jsonb_array_elements(coalesce(mv -> 'seasons', '[]'::jsonb)) as e(v)
    where e.v ->> 'name' like '%9%' limit 1;
  select coalesce(jsonb_agg(jsonb_build_object('name', m.v ->> 'name', 'has_pin', pins ? (m.v ->> 'name'))), '[]'::jsonb)
    into out from jsonb_array_elements(coalesce(s -> 'members', '[]'::jsonb)) as m(v);
  return out;
end $$;
grant execute on function public.jd_s9_members() to anon, authenticated;

-- PIN 맞는지 확인 (PIN이 없는 멤버는 항상 true)
create or replace function public.jd_s9_check_pin(p_name text, p_pin text) returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce(public.jd_s9_pinmap() ->> p_name = p_pin, true)
$$;
grant execute on function public.jd_s9_check_pin(text, text) to anon, authenticated;

-- ── 8. 이미지 저장소: 읽기는 공개, 올리기·지우기는 관리자만 ──
do $$
declare r record;
begin
  for r in
    select policyname from pg_policies
    where schemaname = 'storage' and tablename = 'objects'
      and (coalesce(qual, '') ilike '%jd-images%' or coalesce(with_check, '') ilike '%jd-images%')
  loop
    execute format('drop policy %I on storage.objects', r.policyname);
  end loop;
end $$;

create policy jd_images_read on storage.objects
  for select using (bucket_id = 'jd-images');
create policy jd_images_admin_insert on storage.objects
  for insert to authenticated with check (bucket_id = 'jd-images' and public.jd_is_admin());
create policy jd_images_admin_update on storage.objects
  for update to authenticated using (bucket_id = 'jd-images' and public.jd_is_admin());
create policy jd_images_admin_delete on storage.objects
  for delete to authenticated using (bucket_id = 'jd-images' and public.jd_is_admin());

-- ── 9. 확인용: 저장소에 남아 있는 다른 정책 (버킷 구분 없이 열어둔 정책이 있으면 알려줄 것) ──
select policyname, cmd, roles, qual, with_check
from pg_policies where schemaname = 'storage' and tablename = 'objects'
order by policyname;
