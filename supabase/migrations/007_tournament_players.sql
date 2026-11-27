-- 007_tournament_players.sql
-- Dedicated table storing verified tournament participants and their profile snapshot.

create table if not exists public.tournament_players (
  id uuid primary key default gen_random_uuid(),
  tournament_id uuid not null references public.tournaments (id) on delete cascade,
  registration_id uuid references public.registrations (id) on delete set null,
  user_id uuid references auth.users (id) on delete set null,
  member_id uuid references public.members (id) on delete set null,
  full_name text not null,
  email text not null default '',
  phone text not null default '',
  identifier text not null default '',
  faculty text not null default '',
  category text not null default 'open' check (category in ('open', 'women')),
  chess_elo int,
  preferred_piece text not null default 'p',
  created_at timestamptz not null default now()
);

create unique index if not exists idx_tournament_players_tournament_user
  on public.tournament_players (tournament_id, user_id)
  where user_id is not null;

create unique index if not exists idx_tournament_players_tournament_reg
  on public.tournament_players (tournament_id, registration_id)
  where registration_id is not null;

create index if not exists idx_tournament_players_tournament_created
  on public.tournament_players (tournament_id, created_at desc);

alter table public.tournament_players enable row level security;

drop policy if exists tournament_players_board_all on public.tournament_players;
create policy tournament_players_board_all on public.tournament_players
  for all using (public.is_board()) with check (public.is_board());

drop policy if exists tournament_players_owner_select on public.tournament_players;
create policy tournament_players_owner_select on public.tournament_players
  for select using (auth.uid() = user_id);
