-- 002_core_tables.sql
-- Chess House Club (FST Béni Mellal) — Core Schema, Indexes & Views

-- 1. Identity & Club
create table if not exists public.members (
  id uuid primary key default gen_random_uuid(),
  full_name text not null,
  name_key text not null default '',
  identifier text,
  email text,
  phone text,
  department text,
  status text not null default 'active' check (status in ('active', 'pending', 'alumni')),
  fees_paid boolean not null default false,
  season text not null default '2026/27',
  created_at timestamptz not null default now()
);

create trigger trg_members_name_key
  before insert or update on public.members
  for each row execute function public.set_name_key();

create index if not exists idx_members_name_key_trgm on public.members using gin (name_key gin_trgm_ops);
create index if not exists idx_members_status on public.members (status);

create table if not exists public.profiles (
  id uuid primary key references auth.users (id) on delete cascade,
  display_name text not null default 'Player',
  role text not null default 'member' check (role in ('member', 'board', 'admin')),
  member_id uuid references public.members (id) on delete set null,
  language text not null default 'fr' check (language in ('fr', 'en', 'ar')),
  show_on_leaderboard boolean not null default false,
  created_at timestamptz not null default now()
);

create index if not exists idx_profiles_member_id on public.profiles (member_id);
create index if not exists idx_profiles_role on public.profiles (role);

create table if not exists public.membership_applications (
  id uuid primary key default gen_random_uuid(),
  full_name text not null,
  name_key text not null default '',
  identifier text not null,
  email text not null,
  department text,
  level text default 'beginner',
  consent boolean not null default true,
  status text not null default 'pending' check (status in ('pending', 'approved', 'rejected')),
  created_at timestamptz not null default now()
);

create trigger trg_membership_apps_name_key
  before insert or update on public.membership_applications
  for each row execute function public.set_name_key();

create index if not exists idx_membership_apps_status on public.membership_applications (status);
create index if not exists idx_membership_apps_name_key on public.membership_applications (name_key);

create table if not exists public.board_members (
  id uuid primary key default gen_random_uuid(),
  season text not null,
  role jsonb not null,
  person_name text not null,
  sort_order int not null default 0,
  photo_slot text,
  created_at timestamptz not null default now()
);

create index if not exists idx_board_members_season on public.board_members (season, sort_order);

create table if not exists public.settings (
  key text primary key,
  value jsonb not null default '{}'::jsonb,
  is_public boolean not null default false,
  created_at timestamptz not null default now()
);

-- 2. Tournaments & Swiss Runner
create table if not exists public.tournaments (
  id uuid primary key default gen_random_uuid(),
  slug text unique not null,
  type text not null default 'in_person' check (type in ('in_person', 'online_interuni')),
  name jsonb not null,
  event_date timestamptz not null,
  venue jsonb not null,
  capacity int not null default 20,
  deadline timestamptz not null,
  is_open boolean not null default true,
  rounds int not null default 9,
  time_control text not null default '5+2',
  categories text[] not null default array['open', 'women'],
  fee numeric,
  status text not null default 'upcoming' check (status in ('upcoming', 'ongoing', 'completed', 'cancelled')),
  created_at timestamptz not null default now()
);

create index if not exists idx_tournaments_status on public.tournaments (status, event_date);

create table if not exists public.registrations (
  id uuid primary key default gen_random_uuid(),
  tournament_id uuid not null references public.tournaments (id) on delete cascade,
  member_id uuid references public.members (id) on delete set null,
  full_name text not null,
  name_key text not null default '',
  identifier text,
  contact text,
  category text not null default 'open' check (category in ('open', 'women')),
  status text not null default 'pending_not_member' check (status in ('confirmed', 'member_unpaid', 'pending_not_member', 'cancelled')),
  consent boolean not null default true,
  created_at timestamptz not null default now(),
  unique (tournament_id, name_key)
);

create trigger trg_registrations_name_key
  before insert or update on public.registrations
  for each row execute function public.set_name_key();

create index if not exists idx_registrations_tournament on public.registrations (tournament_id, status);
create index if not exists idx_registrations_member on public.registrations (member_id);

create table if not exists public.rounds (
  id uuid primary key default gen_random_uuid(),
  tournament_id uuid not null references public.tournaments (id) on delete cascade,
  round_number int not null,
  category text not null default 'open' check (category in ('open', 'women')),
  is_published boolean not null default false,
  created_at timestamptz not null default now(),
  unique (tournament_id, round_number, category)
);

create index if not exists idx_rounds_tournament on public.rounds (tournament_id, round_number);

create table if not exists public.games (
  id uuid primary key default gen_random_uuid(),
  round_id uuid not null references public.rounds (id) on delete cascade,
  tournament_id uuid not null references public.tournaments (id) on delete cascade,
  board int not null,
  white_registration_id uuid not null references public.registrations (id) on delete cascade,
  black_registration_id uuid references public.registrations (id) on delete cascade,
  result text not null default 'pending' check (result in ('1-0', '0-1', '1/2-1/2', 'bye', 'forfeit-white', 'forfeit-black', 'pending')),
  created_at timestamptz not null default now()
);

create index if not exists idx_games_round on public.games (round_id, board);
create index if not exists idx_games_tournament on public.games (tournament_id);

-- Public-safe registration status view (no PII leaked)
create or replace view public.registration_status as
select
  r.id,
  r.tournament_id,
  r.category,
  r.status as stored_status,
  case
    when r.status = 'confirmed' then 'confirmed'
    when m.id is not null and m.status = 'active' and m.fees_paid then 'eligible_to_confirm'
    when m.id is not null and m.status = 'active' and not m.fees_paid then 'member_unpaid'
    else r.status
  end as effective_status,
  r.created_at
from public.registrations r
left join public.members m on m.id = r.member_id or m.name_key = r.name_key;

-- Public standings view (display names + points only, no emails/phones/identifiers)
create or replace view public.standings as
select
  reg.tournament_id,
  reg.id as registration_id,
  reg.full_name,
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
left join public.games g
  on g.tournament_id = reg.tournament_id
  and (g.white_registration_id = reg.id or g.black_registration_id = reg.id)
left join public.rounds rd on rd.id = g.round_id and rd.is_published = true
where reg.status = 'confirmed'
group by reg.tournament_id, reg.id, reg.full_name, reg.category;

-- 3. Public Content
create table if not exists public.events (
  id uuid primary key default gen_random_uuid(),
  slug text unique not null,
  event_type text not null default 'milestone',
  event_date timestamptz not null,
  is_past boolean not null default false,
  is_published boolean not null default true,
  title jsonb not null,
  summary jsonb not null,
  location jsonb not null,
  image_slot text,
  created_at timestamptz not null default now()
);

create table if not exists public.news_posts (
  id uuid primary key default gen_random_uuid(),
  is_published boolean not null default true,
  title jsonb not null,
  excerpt jsonb not null,
  body jsonb not null,
  created_at timestamptz not null default now()
);

create table if not exists public.gallery_items (
  id uuid primary key default gen_random_uuid(),
  category text not null default 'sessions',
  image_slot text not null,
  caption jsonb not null,
  is_published boolean not null default true,
  created_at timestamptz not null default now()
);

create table if not exists public.faq_items (
  id uuid primary key default gen_random_uuid(),
  sort_order int not null default 0,
  question jsonb not null,
  answer jsonb not null,
  is_published boolean not null default true,
  created_at timestamptz not null default now()
);

create table if not exists public.documents (
  id uuid primary key default gen_random_uuid(),
  file_path text not null,
  language_label text not null,
  title jsonb not null,
  description jsonb not null,
  is_published boolean not null default true,
  created_at timestamptz not null default now()
);

create table if not exists public.partners (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  tier text not null,
  logo_slot text,
  website_url text,
  is_published boolean not null default true,
  created_at timestamptz not null default now()
);

create table if not exists public.clubs (
  id uuid primary key default gen_random_uuid(),
  club_name text not null,
  university text not null,
  city text not null,
  points int not null default 0,
  editions_played int not null default 0,
  is_published boolean not null default true,
  created_at timestamptz not null default now()
);

create table if not exists public.interuni_editions (
  id uuid primary key default gen_random_uuid(),
  edition_number int not null,
  title jsonb not null,
  event_date timestamptz not null,
  clubs_count int not null default 24,
  students_count int not null default 220,
  platform_url text,
  is_published boolean not null default true,
  created_at timestamptz not null default now()
);

create table if not exists public.interuni_results (
  id uuid primary key default gen_random_uuid(),
  edition_id uuid not null references public.interuni_editions (id) on delete cascade,
  club_id uuid not null references public.clubs (id) on delete cascade,
  rank int not null,
  score numeric not null default 0,
  created_at timestamptz not null default now()
);

create index if not exists idx_interuni_results_edition on public.interuni_results (edition_id, rank);

-- 4. Messages & Enquiries (no public read)
create table if not exists public.contact_messages (
  id uuid primary key default gen_random_uuid(),
  full_name text not null,
  email text not null,
  subject text not null,
  message text not null,
  consent boolean not null default true,
  created_at timestamptz not null default now()
);

create table if not exists public.applications (
  id uuid primary key default gen_random_uuid(),
  type text not null check (type in ('partner', 'interuni_club')),
  organisation text not null,
  contact_name text not null,
  email text not null,
  payload jsonb not null default '{}'::jsonb,
  status text not null default 'pending' check (status in ('pending', 'approved', 'rejected')),
  created_at timestamptz not null default now()
);

create index if not exists idx_applications_type_status on public.applications (type, status);

-- 5. Study Platform ("Chess House Academy")
create table if not exists public.study_progress (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  week_number int not null check (week_number between 1 and 8),
  mastery text not null default 'seen' check (mastery in ('unseen', 'seen', 'practiced', 'solid', 'mastered')),
  slides_viewed text[] not null default '{}',
  exercises_solved text[] not null default '{}',
  updated_at timestamptz not null default now(),
  created_at timestamptz not null default now(),
  unique (user_id, week_number)
);

create index if not exists idx_study_progress_user on public.study_progress (user_id);

create table if not exists public.drill_attempts (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  drill_id text not null,
  success boolean not null default false,
  moves_count int not null default 0,
  created_at timestamptz not null default now()
);

create index if not exists idx_drill_attempts_user on public.drill_attempts (user_id, created_at desc);

create table if not exists public.mistakes (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  category text not null check (category in ('blunder_hanging', 'tactical_oversight', 'king_safety', 'endgame_technique', 'opening_development')),
  square text not null,
  fen text not null,
  played_san text,
  best_san text,
  cp_loss int not null default 0,
  created_at timestamptz not null default now()
);

create index if not exists idx_mistakes_user on public.mistakes (user_id, category);

create table if not exists public.srs_cards (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  card_key text not null,
  fen text not null,
  solution_san text not null,
  prompt text not null,
  category text not null,
  source text not null,
  interval_days int not null default 1,
  ease_factor numeric not null default 2.5,
  repetitions int not null default 0,
  due_date date not null default current_date,
  created_at timestamptz not null default now(),
  unique (user_id, card_key)
);

create index if not exists idx_srs_cards_due on public.srs_cards (user_id, due_date);

create table if not exists public.puzzle_attempts (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  puzzle_id text not null,
  motif text not null,
  solved boolean not null default false,
  created_at timestamptz not null default now()
);

create index if not exists idx_puzzle_attempts_user on public.puzzle_attempts (user_id, motif);

create table if not exists public.badges (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  badge_key text not null,
  awarded_at timestamptz not null default now(),
  created_at timestamptz not null default now(),
  unique (user_id, badge_key)
);

create table if not exists public.coach_usage (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  usage_date date not null default current_date,
  request_count int not null default 0,
  created_at timestamptz not null default now(),
  unique (user_id, usage_date)
);

create index if not exists idx_coach_usage_user_date on public.coach_usage (user_id, usage_date);

-- Aggregated view for instructor dashboard (no individual mistake FENs exposed)
create or replace view public.study_class_summary as
select
  sp.week_number,
  count(distinct sp.user_id) as learners_count,
  count(distinct sp.user_id) filter (where sp.mastery in ('solid', 'mastered')) as solid_count
from public.study_progress sp
group by sp.week_number
order by sp.week_number;
