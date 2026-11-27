-- 008_publish_ready_publishable_rls.sql
-- Publish-ready hardening:
-- 1. Member-only accounts (removes admin/board privilege paths)
-- 2. Strict owner-only student data privacy (opt-in required for any public display)
-- 3. Publishable-key safe RLS policies & security-definer RPCs (zero service_role key needed)

-- Normalize any legacy role rows to 'member' and disable admin/board helpers
update public.profiles set role = 'member' where role <> 'member';

alter table public.profiles drop constraint if exists profiles_role_check;
alter table public.profiles add constraint profiles_role_check check (role = 'member');

create or replace function public.is_board()
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select false;
$$;

create or replace function public.is_admin()
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select false;
$$;

-- 1. Profiles: strictly owner-only SELECT/INSERT/UPDATE (never expose private profile rows publicly)
drop policy if exists "profiles_select_own_or_board" on public.profiles;
drop policy if exists "profiles_admin_all" on public.profiles;
drop policy if exists "profiles_select_own" on public.profiles;
create policy "profiles_select_own" on public.profiles
  for select using (auth.uid() = id);

drop policy if exists "profiles_insert_own" on public.profiles;
create policy "profiles_insert_own" on public.profiles
  for insert with check (auth.uid() = id and role = 'member');

drop policy if exists "profiles_update_own" on public.profiles;
create policy "profiles_update_own" on public.profiles
  for update using (auth.uid() = id)
  with check (auth.uid() = id and role = 'member');

-- 2. Public Passport Leaderboard View (explicit opt-in display names + aggregate XP/badges ONLY)
create or replace view public.passport_public_leaderboard as
select
  p.id as user_id,
  p.display_name,
  coalesce(sum(x.xp_delta) filter (where x.status = 'verified'), 0)::int as xp_total,
  count(distinct b.badge_key)::int as badges_count
from public.profiles p
left join public.xp_transactions x on x.user_id = p.id
left join public.badges b on b.user_id = p.id
where p.show_on_leaderboard = true
group by p.id, p.display_name
order by xp_total desc, badges_count desc;

grant select on public.passport_public_leaderboard to anon, authenticated;

-- Mask public.standings view so non-opted-in names are never exposed via REST
create or replace view public.standings as
select
  reg.tournament_id,
  reg.id as registration_id,
  case
    when coalesce(p.show_on_leaderboard, false) then reg.full_name
    else 'Club Player'
  end as full_name,
  reg.category,
  coalesce(sum(
    case
      when g.white_registration_id = reg.id and g.result in ('1-0', 'bye', 'forfeit-black') then 1.0
      when g.black_registration_id = reg.id and g.result in ('0-1', 'forfeit-white') then 1.0
      when (g.white_registration_id = reg.id or g.black_registration_id = reg.id) and g.result = '1/2-1/2' then 0.5
      else 0.0
    end
  ), 0.0) as points,
  count(g.id) filter (where g.result <> 'pending') as games_played
from public.registrations reg
left join public.tournament_players tp on tp.registration_id = reg.id
left join public.profiles p on p.id = tp.user_id or (reg.member_id is not null and p.member_id = reg.member_id)
left join public.games g
  on g.tournament_id = reg.tournament_id
  and (g.white_registration_id = reg.id or g.black_registration_id = reg.id)
left join public.rounds rd on rd.id = g.round_id and rd.is_published = true
where reg.status = 'confirmed'
group by reg.tournament_id, reg.id, p.show_on_leaderboard, reg.full_name, reg.category;

-- 3. Public form INSERT-only policies (zero SELECT access for anon/authenticated)
drop policy if exists "membership_apps_anon_insert" on public.membership_applications;
create policy "membership_apps_anon_insert" on public.membership_applications
  for insert to anon, authenticated
  with check (consent = true and status = 'pending');

drop policy if exists "applications_anon_insert" on public.applications;
create policy "applications_anon_insert" on public.applications
  for insert to anon, authenticated
  with check (status = 'pending');

drop policy if exists "contact_messages_anon_insert" on public.contact_messages;
create policy "contact_messages_anon_insert" on public.contact_messages
  for insert to anon, authenticated
  with check (consent = true);

-- 4. Passport & Study owner-scoped policies for Publishable Key + User JWT
drop policy if exists "xp_transactions_select_own_or_board" on public.xp_transactions;
drop policy if exists "xp_transactions_board_manage" on public.xp_transactions;
drop policy if exists "xp_transactions_select_own" on public.xp_transactions;
create policy "xp_transactions_select_own" on public.xp_transactions
  for select using (auth.uid() = user_id);

drop policy if exists "xp_transactions_insert_own" on public.xp_transactions;
create policy "xp_transactions_insert_own" on public.xp_transactions
  for insert with check (
    auth.uid() = user_id
    and status = 'verified'
    and activity_type in ('puzzles_batch', 'academy_week', 'mission_bonus')
    and xp_delta > 0
    and xp_delta <= 50
  );

drop policy if exists "attendance_select_own_or_board" on public.attendance_records;
drop policy if exists "attendance_board_manage" on public.attendance_records;
drop policy if exists "attendance_select_own" on public.attendance_records;
create policy "attendance_select_own" on public.attendance_records
  for select using (auth.uid() = user_id);

drop policy if exists "mission_claims_select_own_or_board" on public.mission_claims;
drop policy if exists "mission_claims_board_manage" on public.mission_claims;
drop policy if exists "mission_claims_select_own" on public.mission_claims;
create policy "mission_claims_select_own" on public.mission_claims
  for select using (auth.uid() = user_id);

drop policy if exists "mission_claims_insert_own" on public.mission_claims;
create policy "mission_claims_insert_own" on public.mission_claims
  for insert with check (
    auth.uid() = user_id
    and xp_awarded > 0
    and xp_awarded <= 50
  );

drop policy if exists "user_notifications_select_own" on public.user_notifications;
drop policy if exists "user_notifications_board_manage" on public.user_notifications;
create policy "user_notifications_select_own" on public.user_notifications
  for select using (auth.uid() = user_id);

drop policy if exists "coach_usage_owner" on public.coach_usage;
create policy "coach_usage_owner" on public.coach_usage
  for all using (auth.uid() = user_id)
  with check (auth.uid() = user_id);

drop policy if exists "tournament_players_board_all" on public.tournament_players;
drop policy if exists "tournament_players_owner_select" on public.tournament_players;
create policy "tournament_players_owner_select" on public.tournament_players
  for select using (auth.uid() = user_id);

-- 5. Security-Definer RPC: Aggregate Club Counts (Zero PII)
create or replace function public.get_public_club_snapshot()
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_active_members int;
  v_games_played int;
  v_tournament_reserved jsonb;
begin
  select count(*)::int into v_active_members
    from public.members
   where status = 'active';

  select count(*)::int into v_games_played
    from public.games
   where result <> 'pending';

  select coalesce(jsonb_object_agg(t.id::text, cnt), '{}'::jsonb)
    into v_tournament_reserved
    from (
      select tr.id,
             (
               select count(*)::int
                 from public.registrations r
                where r.tournament_id = tr.id
                  and r.status in ('confirmed', 'member_unpaid')
             ) as cnt
        from public.tournaments tr
    ) t;

  return jsonb_build_object(
    'active_members_count', coalesce(v_active_members, 0),
    'games_played_count', coalesce(v_games_played, 0),
    'tournament_reserved', coalesce(v_tournament_reserved, '{}'::jsonb)
  );
end;
$$;

grant execute on function public.get_public_club_snapshot() to anon, authenticated;

-- 6. Security-Definer RPC: Duplicate Membership Check (Returns boolean only, zero PII)
create or replace function public.check_duplicate_membership_application(
  p_name_key text,
  p_identifier text
)
returns boolean
language sql
security definer
set search_path = public
as $$
  select exists (
    select 1
      from public.membership_applications a
     where a.name_key = p_name_key
       and a.status <> 'rejected'
       and public.normalize_id(a.identifier) = public.normalize_id(p_identifier)
  );
$$;

grant execute on function public.check_duplicate_membership_application(text, text) to anon, authenticated;

-- 7. Security-Definer RPC: Caller's Own Membership, Registrations & Privacy-Safe Match History
create or replace function public.get_my_passport_membership()
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_email text;
  v_profile public.profiles%rowtype;
  v_name_key text;
  v_member public.members%rowtype;
  v_membership_status text := 'not_registered';
  v_pending_app boolean := false;
  v_regs jsonb := '[]'::jsonb;
  v_matches jsonb := '[]'::jsonb;
begin
  if v_uid is null then
    return jsonb_build_object('error', 'unauthorized');
  end if;

  select u.email into v_email from auth.users u where u.id = v_uid;
  select * into v_profile from public.profiles p where p.id = v_uid;
  v_name_key := public.normalize_name(coalesce(v_profile.display_name, split_part(coalesce(v_email, ''), '@', 1)));

  if v_profile.member_id is not null then
    select * into v_member from public.members m where m.id = v_profile.member_id;
  end if;

  if v_member.id is null and v_email is not null and length(trim(v_email)) > 0 then
    select * into v_member
      from public.members m
     where lower(trim(m.email)) = lower(trim(v_email))
     order by m.created_at asc
     limit 1;
  end if;

  if v_member.id is null and length(v_name_key) >= 3 then
    select * into v_member
      from public.members m
     where m.name_key = v_name_key
     order by m.created_at asc
     limit 1;
  end if;

  if v_member.id is not null and v_profile.id is not null and v_profile.member_id is null then
    update public.profiles set member_id = v_member.id where id = v_uid;
  end if;

  if v_member.id is not null then
    v_membership_status := case when v_member.fees_paid then 'active_paid' else 'active_unpaid' end;
  elsif v_email is not null and length(trim(v_email)) > 0 then
    select exists (
      select 1
        from public.membership_applications ma
       where lower(trim(ma.email)) = lower(trim(v_email))
         and ma.status = 'pending'
    ) into v_pending_app;
    if v_pending_app then
      v_membership_status := 'pending_application';
    end if;
  end if;

  select coalesce(jsonb_agg(jsonb_build_object(
    'id', r.id,
    'tournamentId', r.tournament_id,
    'tournamentName', coalesce(t.name, '{"fr":"Tournoi","en":"Tournament","ar":"بطولة"}'::jsonb),
    'eventDate', coalesce(t.event_date::text, ''),
    'category', r.category,
    'status', r.status,
    'createdAt', r.created_at
  ) order by r.created_at desc), '[]'::jsonb)
  into v_regs
  from public.registrations r
  left join public.tournaments t on t.id = r.tournament_id
  left join public.tournament_players tp on tp.registration_id = r.id
  where tp.user_id = v_uid
     or (v_member.id is not null and r.member_id = v_member.id)
     or (length(v_name_key) >= 3 and r.name_key = v_name_key);

  with my_regs as (
    select r.id
      from public.registrations r
      left join public.tournament_players tp on tp.registration_id = r.id
     where tp.user_id = v_uid
        or (v_member.id is not null and r.member_id = v_member.id)
        or (length(v_name_key) >= 3 and r.name_key = v_name_key)
  )
  select coalesce(jsonb_agg(jsonb_build_object(
    'id', g.id,
    'tournamentName', coalesce(t.name, '{"fr":"Tournoi","en":"Tournament","ar":"بطولة"}'::jsonb),
    'roundNumber', coalesce(rd.round_number, 1),
    'board', g.board,
    'color', case when exists (select 1 from my_regs mr where mr.id = g.white_registration_id) then 'white' else 'black' end,
    'opponentName', case
      when g.black_registration_id is null then 'BYE'
      else coalesce(
        (
          select case when coalesce(op_prof.show_on_leaderboard, false) then op_reg.full_name else 'Club Player' end
            from public.registrations op_reg
            left join public.tournament_players op_tp on op_tp.registration_id = op_reg.id
            left join public.profiles op_prof on op_prof.id = op_tp.user_id or (op_reg.member_id is not null and op_prof.member_id = op_reg.member_id)
           where op_reg.id = case
             when exists (select 1 from my_regs mr where mr.id = g.white_registration_id) then g.black_registration_id
             else g.white_registration_id
           end
           limit 1
        ),
        'Club Player'
      )
    end,
    'result', g.result
  ) order by g.created_at desc), '[]'::jsonb)
  into v_matches
  from public.games g
  left join public.rounds rd on rd.id = g.round_id
  left join public.tournaments t on t.id = g.tournament_id
  where exists (select 1 from my_regs mr where mr.id = g.white_registration_id or mr.id = g.black_registration_id);

  return jsonb_build_object(
    'membership', jsonb_build_object(
      'status', v_membership_status,
      'department', coalesce(v_member.department, ''),
      'identifier', coalesce(v_member.identifier, ''),
      'season', coalesce(v_member.season, '2026/27'),
      'feesPaid', coalesce(v_member.fees_paid, false),
      'faculty', coalesce(nullif(v_profile.faculty, ''), nullif(v_member.faculty, ''), nullif(v_member.department, ''), ''),
      'phone', coalesce(nullif(v_profile.phone, ''), nullif(v_member.phone, ''), ''),
      'chessElo', coalesce(v_profile.chess_elo, v_member.chess_elo),
      'preferredPiece', coalesce(nullif(v_profile.preferred_piece, ''), nullif(v_member.preferred_piece, ''), 'p')
    ),
    'registrations', v_regs,
    'matchHistory', v_matches
  );
end;
$$;

grant execute on function public.get_my_passport_membership() to authenticated;

-- 8. Security-Definer RPC: Authenticated 1-Click "I will be there" Tournament Registration
create or replace function public.register_my_tournament_seat(
  p_tournament_id text,
  p_category text default 'open',
  p_faculty text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_email text;
  v_t public.tournaments%rowtype;
  v_profile public.profiles%rowtype;
  v_member public.members%rowtype;
  v_display_name text;
  v_name_key text;
  v_submitted_faculty text := coalesce(trim(p_faculty), '');
  v_effective_faculty text;
  v_fac_norm text;
  v_is_fst boolean := false;
  v_existing_tp public.tournament_players%rowtype;
  v_existing_reg public.registrations%rowtype;
  v_reserved_count int;
  v_reg_id uuid;
  v_tp_id uuid;
  v_cat text := case when p_category = 'women' then 'women' else 'open' end;
  v_final_name text;
  v_final_email text;
  v_final_phone text;
  v_final_identifier text;
  v_final_elo int;
  v_final_piece text;
begin
  if v_uid is null then
    return jsonb_build_object('status', 'auth_required');
  end if;

  if p_tournament_id ~* '^[0-9a-f-]{36}$' then
    select * into v_t from public.tournaments where id = p_tournament_id::uuid for update;
  else
    select * into v_t from public.tournaments where slug = p_tournament_id for update;
  end if;

  if not found then
    return jsonb_build_object('status', 'invalid');
  end if;

  if v_t.is_open is not true or v_t.status in ('completed', 'cancelled') or now() > v_t.deadline then
    return jsonb_build_object('status', 'closed');
  end if;

  select u.email into v_email from auth.users u where u.id = v_uid;
  select * into v_profile from public.profiles p where p.id = v_uid;

  v_display_name := coalesce(nullif(trim(v_profile.display_name), ''), split_part(coalesce(v_email, 'Member'), '@', 1), 'Member');
  v_name_key := public.normalize_name(v_display_name);

  if v_profile.member_id is not null then
    select * into v_member from public.members where id = v_profile.member_id and status = 'active';
  end if;
  if v_member.id is null and v_email is not null and length(trim(v_email)) > 0 then
    select * into v_member from public.members where lower(trim(email)) = lower(trim(v_email)) and status = 'active' limit 1;
  end if;
  if v_member.id is null and length(v_name_key) >= 3 then
    select * into v_member from public.members where name_key = v_name_key and status = 'active' limit 1;
  end if;

  if v_member.id is not null and (v_profile.id is null or v_profile.member_id is null) then
    insert into public.profiles (id, display_name, role, member_id)
    values (v_uid, v_display_name, 'member', v_member.id)
    on conflict (id) do update set member_id = coalesce(public.profiles.member_id, excluded.member_id);
  end if;

  if length(v_submitted_faculty) > 0 then
    insert into public.profiles (id, display_name, role, faculty)
    values (v_uid, v_display_name, 'member', v_submitted_faculty)
    on conflict (id) do update set faculty = excluded.faculty, updated_at = now();

    if v_member.id is not null and coalesce(trim(v_member.faculty), '') = '' then
      update public.members set faculty = v_submitted_faculty where id = v_member.id;
    end if;
  end if;

  v_effective_faculty := coalesce(
    nullif(v_submitted_faculty, ''),
    nullif(trim(v_profile.faculty), ''),
    nullif(trim(v_member.faculty), ''),
    ''
  );

  if v_effective_faculty = '' then
    return jsonb_build_object('status', 'missing_faculty');
  end if;

  if v_member.id is null or v_member.fees_paid is not true then
    return jsonb_build_object('status', 'fee_unpaid', 'faculty', v_effective_faculty);
  end if;

  v_fac_norm := lower(unaccent(v_effective_faculty));
  v_is_fst := v_fac_norm ~ '(^|[^a-z])fst([^a-z]|$)'
    or v_fac_norm like '%faculte des sciences et techniques%'
    or v_effective_faculty like '%كلية العلوم والتقنيات%';

  if not v_is_fst then
    return jsonb_build_object('status', 'not_fst', 'faculty', v_effective_faculty);
  end if;

  v_final_name := coalesce(nullif(trim(v_member.full_name), ''), v_display_name);
  v_name_key := public.normalize_name(v_final_name);
  v_final_email := coalesce(nullif(trim(v_email), ''), nullif(trim(v_member.email), ''), '');
  v_final_phone := coalesce(nullif(trim(v_profile.phone), ''), nullif(trim(v_member.phone), ''), '');
  v_final_identifier := coalesce(trim(v_member.identifier), '');
  v_final_elo := coalesce(v_profile.chess_elo, v_member.chess_elo);
  v_final_piece := coalesce(nullif(trim(v_profile.preferred_piece), ''), nullif(trim(v_member.preferred_piece), ''), 'p');

  select * into v_existing_tp
    from public.tournament_players
   where tournament_id = v_t.id
     and user_id = v_uid
   limit 1;

  select * into v_existing_reg
    from public.registrations
   where tournament_id = v_t.id
     and (member_id = v_member.id or name_key = v_name_key)
     and status <> 'cancelled'
   limit 1;

  select count(*)::int into v_reserved_count
    from public.registrations
   where tournament_id = v_t.id
     and status in ('confirmed', 'member_unpaid');

  if v_existing_tp.id is not null or v_existing_reg.id is not null then
    if v_existing_tp.id is null and v_existing_reg.id is not null then
      insert into public.tournament_players (
        tournament_id, registration_id, user_id, member_id, full_name, email, phone, identifier, faculty, category, chess_elo, preferred_piece
      ) values (
        v_t.id, v_existing_reg.id, v_uid, v_member.id, v_final_name, v_final_email, v_final_phone, v_final_identifier, v_effective_faculty, v_cat, v_final_elo, v_final_piece
      )
      returning id into v_tp_id;
    else
      v_tp_id := v_existing_tp.id;
    end if;

    return jsonb_build_object(
      'status', 'already_registered',
      'registration_id', coalesce(v_existing_reg.id, v_existing_tp.registration_id),
      'tournament_player_id', v_tp_id,
      'seats_left', greatest(0, v_t.capacity - v_reserved_count),
      'venue', v_t.venue,
      'event_date', v_t.event_date,
      'tournament_name', v_t.name,
      'faculty', v_effective_faculty
    );
  end if;

  if v_reserved_count >= v_t.capacity then
    return jsonb_build_object('status', 'full');
  end if;

  insert into public.registrations (
    tournament_id, member_id, full_name, name_key, identifier, contact, category, status, consent
  ) values (
    v_t.id, v_member.id, v_final_name, v_name_key, nullif(v_final_identifier, ''), nullif(coalesce(nullif(v_final_email, ''), v_final_phone), ''), v_cat, 'confirmed', true
  )
  returning id into v_reg_id;

  insert into public.tournament_players (
    tournament_id, registration_id, user_id, member_id, full_name, email, phone, identifier, faculty, category, chess_elo, preferred_piece
  ) values (
    v_t.id, v_reg_id, v_uid, v_member.id, v_final_name, v_final_email, v_final_phone, v_final_identifier, v_effective_faculty, v_cat, v_final_elo, v_final_piece
  )
  returning id into v_tp_id;

  return jsonb_build_object(
    'status', 'confirmed',
    'registration_id', v_reg_id,
    'tournament_player_id', v_tp_id,
    'seats_left', greatest(0, v_t.capacity - (v_reserved_count + 1)),
    'venue', v_t.venue,
    'event_date', v_t.event_date,
    'tournament_name', v_t.name,
    'faculty', v_effective_faculty
  );
end;
$$;

grant execute on function public.register_my_tournament_seat(text, text, text) to authenticated;

-- 9. Security-Definer RPC: Privacy-Safe Public Standings & Published Rounds
create or replace function public.get_public_tournament_standings(
  p_tournament_slug text default 'internal-rapid-nov-2026'
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_t_id uuid;
  v_players jsonb;
  v_rounds jsonb;
  v_games jsonb;
begin
  if p_tournament_slug ~* '^[0-9a-f-]{36}$' then
    select id into v_t_id from public.tournaments where id = p_tournament_slug::uuid;
  else
    select id into v_t_id from public.tournaments where slug = p_tournament_slug;
  end if;

  if v_t_id is null then
    return jsonb_build_object('tournament_id', null, 'players', '[]'::jsonb, 'rounds', '[]'::jsonb, 'games', '[]'::jsonb);
  end if;

  with numbered_regs as (
    select
      r.id,
      r.category,
      r.created_at,
      case
        when coalesce(p.show_on_leaderboard, false) then r.full_name
        else 'Club Player #' || row_number() over (order by r.created_at asc)
      end as public_name
    from public.registrations r
    left join public.tournament_players tp on tp.registration_id = r.id
    left join public.profiles p on p.id = tp.user_id or (r.member_id is not null and p.member_id = r.member_id)
    where r.tournament_id = v_t_id
      and r.status = 'confirmed'
  )
  select coalesce(jsonb_agg(jsonb_build_object(
    'id', id,
    'full_name', public_name,
    'category', category
  ) order by created_at asc), '[]'::jsonb)
  into v_players
  from numbered_regs;

  select coalesce(jsonb_agg(jsonb_build_object(
    'id', rd.id,
    'tournament_id', rd.tournament_id,
    'round_number', rd.round_number,
    'category', rd.category,
    'is_published', rd.is_published
  ) order by rd.round_number asc), '[]'::jsonb)
  into v_rounds
  from public.rounds rd
  where rd.tournament_id = v_t_id
    and rd.is_published = true;

  select coalesce(jsonb_agg(jsonb_build_object(
    'id', g.id,
    'round_id', g.round_id,
    'tournament_id', g.tournament_id,
    'board', g.board,
    'white_registration_id', g.white_registration_id,
    'black_registration_id', g.black_registration_id,
    'result', g.result
  ) order by g.board asc), '[]'::jsonb)
  into v_games
  from public.games g
  join public.rounds rd on rd.id = g.round_id
  where g.tournament_id = v_t_id
    and rd.is_published = true;

  return jsonb_build_object(
    'tournament_id', v_t_id,
    'players', v_players,
    'rounds', v_rounds,
    'games', v_games
  );
end;
$$;

grant execute on function public.get_public_tournament_standings(text) to anon, authenticated;
