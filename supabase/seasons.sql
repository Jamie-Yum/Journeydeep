-- 시즌 공통화: 시즌 10부터 같은 구조로 운영 (security.sql 실행 후 한 번 실행)
begin;

-- PIN 목록은 모든 시즌 비공개, 목표는 모든 시즌에서 멤버가 저장
drop policy if exists jd_public_read on public."JD_site_settings";
create policy jd_public_read on public."JD_site_settings"
  for select using (key <> 'members_v1' and key !~ '_member_pins$');
drop policy if exists jd_public_goals_insert on public."JD_site_settings";
create policy jd_public_goals_insert on public."JD_site_settings"
  for insert with check (key ~ '^s[0-9]+_goals$');
drop policy if exists jd_public_goals_update on public."JD_site_settings";
create policy jd_public_goals_update on public."JD_site_settings"
  for update using (key ~ '^s[0-9]+_goals$') with check (key ~ '^s[0-9]+_goals$');

create or replace function public.jd_season_pinmap(p_season text) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare
  num text := substring(p_season from '[0-9]+');
  pinmap jsonb := '{}';
  a record; f jsonb; nm text; ph text; ov text;
begin
  if num is null then return pinmap; end if;
  for a in select fields from public."JD_applications" where season ~ ('^시즌 ?' || num || '([^0-9]|$)') loop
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
  select value into ov from public."JD_site_settings" where key = 's' || num || '_member_pins';
  if ov is not null then
    begin pinmap := pinmap || ov::jsonb; exception when others then null; end;
  end if;
  return pinmap;
end $$;
revoke all on function public.jd_season_pinmap(text) from public, anon, authenticated;

create or replace function public.jd_season_members(p_season text) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare mv jsonb; s jsonb; pins jsonb := public.jd_season_pinmap(p_season); res jsonb;
begin
  select value::jsonb into mv from public."JD_site_settings" where key = 'members_v1';
  select e.v into s from jsonb_array_elements(coalesce(mv -> 'seasons', '[]'::jsonb)) as e(v)
    where substring(e.v ->> 'name' from '[0-9]+') = substring(p_season from '[0-9]+') limit 1;
  select coalesce(jsonb_agg(jsonb_build_object('name', m.v ->> 'name', 'has_pin', pins ? (m.v ->> 'name'))), '[]'::jsonb)
    into res from jsonb_array_elements(coalesce(s -> 'members', '[]'::jsonb)) as m(v);
  return res;
end $$;

create or replace function public.jd_season_check_pin(p_season text, p_name text, p_pin text) returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce(public.jd_season_pinmap(p_season) ->> p_name = p_pin, true)
$$;
grant execute on function public.jd_season_members(text), public.jd_season_check_pin(text, text, text) to anon, authenticated;

commit;
notify pgrst, 'reload schema';
