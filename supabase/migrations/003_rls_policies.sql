-- 003_rls_policies.sql
-- Enable Row Level Security on every table with zero public access to PII tables.

alter table public.profiles enable row level security;
alter table public.members enable row level security;
alter table public.membership_applications enable row level security;
alter table public.board_members enable row level security;
alter table public.settings enable row level security;
alter table public.tournaments enable row level security;
alter table public.registrations enable row level security;
alter table public.rounds enable row level security;
alter table public.games enable row level security;
alter table public.events enable row level security;
alter table public.news_posts enable row level security;
alter table public.gallery_items enable row level security;
alter table public.faq_items enable row level security;
alter table public.documents enable row level security;
alter table public.partners enable row level security;
alter table public.clubs enable row level security;
alter table public.interuni_editions enable row level security;
alter table public.interuni_results enable row level security;
alter table public.contact_messages enable row level security;
alter table public.applications enable row level security;
alter table public.study_progress enable row level security;
alter table public.drill_attempts enable row level security;
alter table public.mistakes enable row level security;
alter table public.srs_cards enable row level security;
alter table public.puzzle_attempts enable row level security;
alter table public.badges enable row level security;
alter table public.coach_usage enable row level security;

-- Profiles: user reads/updates own profile (cannot self-promote role), board reads all
create policy "profiles_select_own_or_board" on public.profiles
  for select using (auth.uid() = id or public.is_board() or show_on_leaderboard = true);

create policy "profiles_insert_own" on public.profiles
  for insert with check (auth.uid() = id and role = 'member');

create policy "profiles_update_own" on public.profiles
  for update using (auth.uid() = id)
  with check (auth.uid() = id and role = (select role from public.profiles where id = auth.uid()));

create policy "profiles_admin_all" on public.profiles
  for all using (public.is_admin());

-- Members, Registrations, Membership Applications, Contact Messages, Applications:
-- ZERO public/anon policies. Only board/admin (and server service-role) may read/write.
create policy "members_board_all" on public.members
  for all using (public.is_board()) with check (public.is_board());

create policy "registrations_board_all" on public.registrations
  for all using (public.is_board()) with check (public.is_board());

create policy "membership_apps_board_all" on public.membership_applications
  for all using (public.is_board()) with check (public.is_board());

create policy "contact_messages_board_read" on public.contact_messages
  for select using (public.is_board());

create policy "applications_board_all" on public.applications
  for all using (public.is_board()) with check (public.is_board());

-- Public content tables: published rows readable by anyone, writable by board/admin
create policy "board_members_public_read" on public.board_members for select using (true);
create policy "board_members_board_write" on public.board_members for all using (public.is_board()) with check (public.is_board());

create policy "settings_public_read" on public.settings for select using (is_public = true or public.is_board());
create policy "settings_board_write" on public.settings for all using (public.is_board()) with check (public.is_board());

create policy "tournaments_public_read" on public.tournaments for select using (true);
create policy "tournaments_board_write" on public.tournaments for all using (public.is_board()) with check (public.is_board());

create policy "rounds_public_read" on public.rounds for select using (is_published = true or public.is_board());
create policy "rounds_board_write" on public.rounds for all using (public.is_board()) with check (public.is_board());

create policy "games_public_read" on public.games
  for select using (
    exists (select 1 from public.rounds r where r.id = games.round_id and r.is_published = true)
    or public.is_board()
  );
create policy "games_board_write" on public.games for all using (public.is_board()) with check (public.is_board());

create policy "events_public_read" on public.events for select using (is_published = true or public.is_board());
create policy "events_board_write" on public.events for all using (public.is_board()) with check (public.is_board());

create policy "news_public_read" on public.news_posts for select using (is_published = true or public.is_board());
create policy "news_board_write" on public.news_posts for all using (public.is_board()) with check (public.is_board());

create policy "gallery_public_read" on public.gallery_items for select using (is_published = true or public.is_board());
create policy "gallery_board_write" on public.gallery_items for all using (public.is_board()) with check (public.is_board());

create policy "faq_public_read" on public.faq_items for select using (is_published = true or public.is_board());
create policy "faq_board_write" on public.faq_items for all using (public.is_board()) with check (public.is_board());

create policy "documents_public_read" on public.documents for select using (is_published = true or public.is_board());
create policy "documents_board_write" on public.documents for all using (public.is_board()) with check (public.is_board());

create policy "partners_public_read" on public.partners for select using (is_published = true or public.is_board());
create policy "partners_board_write" on public.partners for all using (public.is_board()) with check (public.is_board());

create policy "clubs_public_read" on public.clubs for select using (is_published = true or public.is_board());
create policy "clubs_board_write" on public.clubs for all using (public.is_board()) with check (public.is_board());

create policy "interuni_editions_public_read" on public.interuni_editions for select using (is_published = true or public.is_board());
create policy "interuni_editions_board_write" on public.interuni_editions for all using (public.is_board()) with check (public.is_board());

create policy "interuni_results_public_read" on public.interuni_results for select using (true);
create policy "interuni_results_board_write" on public.interuni_results for all using (public.is_board()) with check (public.is_board());

-- Study tables: strict owner-only access
create policy "study_progress_owner" on public.study_progress
  for all using (auth.uid() = user_id) with check (auth.uid() = user_id);

create policy "drill_attempts_owner" on public.drill_attempts
  for all using (auth.uid() = user_id) with check (auth.uid() = user_id);

create policy "mistakes_owner" on public.mistakes
  for all using (auth.uid() = user_id) with check (auth.uid() = user_id);

create policy "srs_cards_owner" on public.srs_cards
  for all using (auth.uid() = user_id) with check (auth.uid() = user_id);

create policy "puzzle_attempts_owner" on public.puzzle_attempts
  for all using (auth.uid() = user_id) with check (auth.uid() = user_id);

create policy "badges_owner" on public.badges
  for all using (auth.uid() = user_id) with check (auth.uid() = user_id);

create policy "coach_usage_owner" on public.coach_usage
  for select using (auth.uid() = user_id);
