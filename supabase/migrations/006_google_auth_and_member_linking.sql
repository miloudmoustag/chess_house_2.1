-- 006_google_auth_and_member_linking.sql
-- Adds Chess.com Elo / phone / preferred piece fields and automatically links
-- Google OAuth & email accounts to existing club members by email or name.

alter table public.members
  add column if not exists chess_elo int,
  add column if not exists preferred_piece text not null default 'p',
  add column if not exists faculty text not null default '';

alter table public.membership_applications
  add column if not exists phone text not null default '',
  add column if not exists chess_elo int,
  add column if not exists preferred_piece text not null default 'p',
  add column if not exists faculty text not null default '';

alter table public.profiles
  add column if not exists phone text not null default '',
  add column if not exists chess_elo int,
  add column if not exists preferred_piece text not null default 'p',
  add column if not exists faculty text not null default '';

-- Helper trigger: automatically create/sync public.profiles and link member_id
-- whenever an auth.users record is created (via Google OAuth, Magic Link, or Admin pre-provisioning).
create or replace function public.handle_auth_user_member_link()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_display_name text;
  v_name_key text;
  v_member_id uuid;
  v_phone text;
  v_elo int;
  v_piece text;
  v_faculty text;
begin
  v_display_name := coalesce(
    nullif(trim(new.raw_user_meta_data->>'display_name'), ''),
    nullif(trim(new.raw_user_meta_data->>'full_name'), ''),
    nullif(trim(new.raw_user_meta_data->>'name'), ''),
    split_part(coalesce(new.email, 'Member'), '@', 1)
  );
  v_name_key := public.normalize_name(v_display_name);
  v_phone := coalesce(trim(new.raw_user_meta_data->>'phone'), '');
  v_faculty := coalesce(trim(new.raw_user_meta_data->>'faculty'), '');
  v_piece := coalesce(nullif(trim(new.raw_user_meta_data->>'preferred_piece'), ''), 'p');
  if v_piece not in ('p', 'n', 'b', 'r', 'q', 'k') then
    v_piece := 'p';
  end if;

  begin
    v_elo := nullif(trim(new.raw_user_meta_data->>'chess_elo'), '')::int;
  exception when others then
    v_elo := null;
  end;

  -- Match existing club member by email first, then normalized full name
  if new.email is not null and length(trim(new.email)) > 0 then
    select m.id into v_member_id
    from public.members m
    where lower(trim(m.email)) = lower(trim(new.email))
    order by m.created_at asc
    limit 1;
  end if;

  if v_member_id is null and length(v_name_key) >= 3 then
    select m.id into v_member_id
    from public.members m
    where m.name_key = v_name_key
    order by m.created_at asc
    limit 1;
  end if;

  insert into public.profiles (id, display_name, role, member_id, phone, chess_elo, preferred_piece, faculty)
  values (new.id, v_display_name, 'member', v_member_id, v_phone, v_elo, v_piece, v_faculty)
  on conflict (id) do update
    set member_id = coalesce(public.profiles.member_id, excluded.member_id),
        display_name = case
          when public.profiles.display_name in ('Player', '') then excluded.display_name
          else public.profiles.display_name
        end,
        phone = case when public.profiles.phone = '' then excluded.phone else public.profiles.phone end,
        faculty = case when public.profiles.faculty = '' then excluded.faculty else public.profiles.faculty end,
        chess_elo = coalesce(public.profiles.chess_elo, excluded.chess_elo),
        updated_at = now();

  return new;
end;
$$;

drop trigger if exists on_auth_user_created_link_member on auth.users;
create trigger on_auth_user_created_link_member
  after insert or update of email, raw_user_meta_data on auth.users
  for each row execute function public.handle_auth_user_member_link();

-- Backfill member_id for any existing profiles matching active members by email or name
update public.profiles p
set member_id = m.id
from auth.users u
join public.members m
  on (u.email is not null and lower(trim(m.email)) = lower(trim(u.email)))
  or (m.name_key <> '' and m.name_key = public.normalize_name(coalesce(u.raw_user_meta_data->>'full_name', u.raw_user_meta_data->>'name', '')))
where p.id = u.id
  and p.member_id is null;
