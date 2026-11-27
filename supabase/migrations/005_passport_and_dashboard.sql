-- 005_passport_and_dashboard.sql
-- Chess House Club — My Chess House Dashboard, Chess House Passport XP Ledger,
-- Verified Attendance Records, Missions Claims, and Member Notifications.

-- 1. Extend profiles with permitted member fields (rating & XP remain strictly separate)
alter table public.profiles
  add column if not exists bio text not null default '',
  add column if not exists favorite_opening text not null default '',
  add column if not exists updated_at timestamptz not null default now();

-- 2. Immutable / Auditable XP Transactions Ledger
-- Unique partial index guarantees no activity source_key can be awarded twice while verified.
create table if not exists public.xp_transactions (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  source_key text not null,
  activity_type text not null check (
    activity_type in (
      'training_session',
      'puzzles_batch',
      'tournament_participation',
      'event_organization',
      'academy_week',
      'tournament_win',
      'mission_bonus',
      'admin_adjustment'
    )
  ),
  xp_delta int not null,
  description text not null,
  verified_by uuid references auth.users (id) on delete set null,
  status text not null default 'verified' check (status in ('verified', 'revoked')),
  created_at timestamptz not null default now()
);

create unique index if not exists uq_xp_verified_user_source
  on public.xp_transactions (user_id, source_key)
  where status = 'verified';

create index if not exists idx_xp_transactions_user_created
  on public.xp_transactions (user_id, created_at desc);

-- 3. Verified Club Attendance & Event Helper Records
create table if not exists public.attendance_records (
  id uuid primary key default gen_random_uuid(),
  member_id uuid references public.members (id) on delete set null,
  user_id uuid references auth.users (id) on delete cascade,
  session_date date not null,
  session_type text not null check (
    session_type in ('monday_training', 'thursday_play', 'event_helper', 'special')
  ),
  notes text not null default '',
  verified_by uuid references auth.users (id) on delete set null,
  created_at timestamptz not null default now(),
  unique (user_id, session_date, session_type)
);

create index if not exists idx_attendance_user_date
  on public.attendance_records (user_id, session_date desc);

-- 4. Mission Claims (Daily, Weekly, Seasonal)
create table if not exists public.mission_claims (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  mission_key text not null,
  period_key text not null,
  xp_awarded int not null default 0,
  claimed_at timestamptz not null default now(),
  unique (user_id, mission_key, period_key)
);

create index if not exists idx_mission_claims_user
  on public.mission_claims (user_id, claimed_at desc);

-- 5. Member Notifications
create table if not exists public.user_notifications (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  title jsonb not null,
  body jsonb not null,
  type text not null default 'info' check (type in ('xp', 'badge', 'tournament', 'membership', 'info')),
  is_read boolean not null default false,
  created_at timestamptz not null default now()
);

create index if not exists idx_user_notifications_user
  on public.user_notifications (user_id, is_read, created_at desc);

-- 6. Enable RLS & Configure Strict Policies
alter table public.xp_transactions enable row level security;
alter table public.attendance_records enable row level security;
alter table public.mission_claims enable row level security;
alter table public.user_notifications enable row level security;

-- XP Transactions: Users may read only their own ledger; only server/board writes.
drop policy if exists "xp_transactions_select_own_or_board" on public.xp_transactions;
create policy "xp_transactions_select_own_or_board" on public.xp_transactions
  for select using (auth.uid() = user_id or public.is_board());

drop policy if exists "xp_transactions_board_manage" on public.xp_transactions;
create policy "xp_transactions_board_manage" on public.xp_transactions
  for all using (public.is_board()) with check (public.is_board());

-- Attendance Records: Users may read own records; board/admin manages.
drop policy if exists "attendance_select_own_or_board" on public.attendance_records;
create policy "attendance_select_own_or_board" on public.attendance_records
  for select using (auth.uid() = user_id or public.is_board());

drop policy if exists "attendance_board_manage" on public.attendance_records;
create policy "attendance_board_manage" on public.attendance_records
  for all using (public.is_board()) with check (public.is_board());

-- Mission Claims: Users may read own claims; server/board manages inserts.
drop policy if exists "mission_claims_select_own_or_board" on public.mission_claims;
create policy "mission_claims_select_own_or_board" on public.mission_claims
  for select using (auth.uid() = user_id or public.is_board());

drop policy if exists "mission_claims_board_manage" on public.mission_claims;
create policy "mission_claims_board_manage" on public.mission_claims
  for all using (public.is_board()) with check (public.is_board());

-- User Notifications: Users can read & mark their own notifications as read.
drop policy if exists "user_notifications_select_own" on public.user_notifications;
create policy "user_notifications_select_own" on public.user_notifications
  for select using (auth.uid() = user_id or public.is_board());

drop policy if exists "user_notifications_update_own" on public.user_notifications;
create policy "user_notifications_update_own" on public.user_notifications
  for update using (auth.uid() = user_id)
  with check (auth.uid() = user_id);

drop policy if exists "user_notifications_board_manage" on public.user_notifications;
create policy "user_notifications_board_manage" on public.user_notifications
  for all using (public.is_board()) with check (public.is_board());

-- Safe public Passport leaderboard view (opt-in display names + XP total only, no private ledger details)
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
