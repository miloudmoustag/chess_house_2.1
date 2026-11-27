# Chess House Club — FST Béni Mellal (`Club CHESS HOUSE BM`)

Official trilingual (**FR** default, **EN**, **AR** with full RTL) web platform for **Chess House Club** at **Faculté des Sciences et Techniques de Béni Mellal (FST)**, **Université Sultan Moulay Slimane**, founded on **18 October 2025**.

Built to run on **Vercel Hobby (Free) + Supabase Free (URL + Publishable Key only) + Cloudflare Turnstile Free + Gemini API (`@google/genai`)**, with an automatic local preview parity layer (`server.ts` + in-memory store) when Supabase environment variables are not yet configured.

---

## 1. Architecture & Privacy Model

- **Frontend**: React 19 + Vite + TypeScript + Tailwind CSS v4 + `chess.js` + `vite-plugin-pwa`.
- **Member-Only Accounts & Strict Privacy**:
  - Every authenticated account is strictly a `member` (no web admin portal or cross-student data access).
  - Student profiles, phone numbers, faculties, identifiers, Chess.com ratings, and registrations are private to the authenticated owner (`auth.uid() = id`).
  - Public Hall of Fame leaderboards and tournament standings only display display names when a member explicitly opts in (`show_on_leaderboard = true`); otherwise entries remain anonymous (`Club Player`).
- **Publishable-Key Supabase Integration**:
  - Both client and server APIs connect using only the **Supabase Project URL** and **Publishable Key** (`SUPABASE_PUBLISHABLE_KEY` / `VITE_SUPABASE_PUBLISHABLE_KEY`, no `SERVICE_ROLE_KEY` required).
  - Protected eligibility checks and tournament registration run through Postgres `security definer` RPCs and strict Row-Level Security.
- **Backend (`/api/*`)**: 8 Vercel Serverless Functions (well under the **12-function Vercel Hobby cap**):
  1. `GET /api/config` — Public tournament info, live seats left, weekly session focus, dynamic events/league clubs, daily challenge, activity feed, and opt-in featured players.
  2. `POST /api/register` — Authenticated one-click `"I will be there"` tournament check & registration (`register_my_tournament_seat` RPC verifying fee payment, FST faculty, and inserting into `tournament_players`).
  3. `POST /api/apply` — Membership, Partner, and Inter-University League applications.
  4. `POST /api/contact` — Contact enquiries.
  5. `POST /api/coach` — Authenticated AI Chess Coach powered by `@google/genai` with a DB-backed `30 requests / user / day` quota.
  6. `GET /api/standings` — Public Open & Women Swiss pairings and Buchholz/Sonneborn-Berger standings (privacy-masked unless opted in).
  7. `GET/POST /api/passport` — Authenticated My Chess House dashboard & Chess House Passport gamification API (missions, badges, XP ledger, attendance history, match history, notifications, profile settings).
  8. `GET /api/keepalive` — Daily Vercel cron ping keeping Supabase active within the 7-day inactivity rule.
- **Database (`supabase/migrations/`)**: 8 ordered SQL migrations + `seed.sql`, strict Row-Level Security, `pg_trgm` + `unaccent` fuzzy Arabic/Latin matching.
- **Chess House Academy**: Lazy-loaded 8-week "backwards" curriculum (`week1.json`–`week8.json`: Endgames -> Middlegame -> Openings), 108 `chess.js`-validated tactical puzzles, Web Worker alpha-beta practice lab (3 strengths + endgame verdict), 5-category PGN mistake analyzer + heatmap + Weakness Radar, SM-2 spaced repetition, Guess-the-Move, client-side PDF cheat-sheets/certificates, and Socratic AI Coach.

---

## 2. Deployment Instructions (Vercel + Supabase + Turnstile + Gemini)

### Step 1 — Create Supabase Project & Run SQL Migrations
1. Create a free project at [supabase.com](https://supabase.com).
2. Open **SQL Editor** in your Supabase dashboard and run each file in order:
   - `supabase/migrations/001_extensions_and_helpers.sql`
   - `supabase/migrations/002_core_tables.sql`
   - `supabase/migrations/003_rls_policies.sql`
   - `supabase/migrations/004_register_player_rpc.sql`
   - `supabase/migrations/005_passport_and_dashboard.sql`
   - `supabase/migrations/006_google_auth_and_member_linking.sql`
   - `supabase/migrations/007_tournament_players.sql`
   - `supabase/migrations/008_publish_ready_publishable_rls.sql`
   - `supabase/seed.sql` (seeds the **30 November 2026** internal tournament, Passport XP defaults, and public settings).

### Step 2 — Import Club Members in Supabase Dashboard
1. Open **Supabase Table Editor -> `members` -> Import CSV** and upload your club roster formatted as `full_name,identifier,email,phone,department,faculty,fees_paid` (see `supabase/sample_members.csv`).
2. Triggers automatically normalize `name_key` so Google OAuth / email accounts match existing club members automatically.

### Step 3 — Create Cloudflare Turnstile Keys
1. Sign in at [dash.cloudflare.com](https://dash.cloudflare.com) -> **Turnstile** -> **Add Widget** (free tier).
2. Add your production domain (e.g. `*.vercel.app` and custom domain) plus `localhost`.
3. Copy the **Site Key** (`VITE_TURNSTILE_SITE_KEY`) and **Secret Key** (`TURNSTILE_SECRET_KEY`).

### Step 4 — Configure Gemini API Key & Model
1. Obtain a Gemini API key from Google AI Studio.
2. Set `GEMINI_API_KEY` (server-only) and optionally `GEMINI_MODEL` (defaults to `gemini-4-hydrogen`).

### Step 5 — Set Vercel Environment Variables & Deploy
1. Push this repository to GitHub/GitLab and import it into **Vercel (Hobby plan)**.
2. Add the environment variables from `.env.example` in **Vercel -> Project Settings -> Environment Variables**:
   - Client (`VITE_*`): `VITE_SUPABASE_URL`, `VITE_SUPABASE_PUBLISHABLE_KEY`, `VITE_TURNSTILE_SITE_KEY`
   - Server-only: `SUPABASE_URL`, `SUPABASE_PUBLISHABLE_KEY`, `TURNSTILE_SECRET_KEY`, `GEMINI_API_KEY`, `GEMINI_MODEL`, `CRON_SECRET`, `SHOW_PERSONAL_CONTACT` (`false`)
3. Deploy! Vercel builds with `npm run build` (`tsx scripts/validate-puzzles.ts && vite build`) and runs the daily `/api/keepalive` cron from `vercel.json`.

### Step 6 — Supabase Auth Redirect URLs & Google Sign-In
1. In **Supabase -> Authentication -> URL Configuration**, set **Site URL** to your production URL and add `https://your-domain.vercel.app/**` to **Redirect URLs**.
2. To enable **Continue with Google**: open **Supabase -> Authentication -> Providers -> Google**, enable it, and paste your Google OAuth Client ID and Secret from Google Cloud Console (set the Authorized Redirect URI in Google Cloud to `https://<your-project-ref>.supabase.co/auth/v1/callback`).
3. Replace placeholder assets in `/public/images/placeholders/*.svg` (update paths in `src/data/images.ts`) and `/public/docs/*.pdf` (see `src/data/docs.ts`).

---

## 3. Local Development

```bash
npm install
npm run build         # Validates all 108 puzzles + 8 week JSONs with chess.js, then builds Vite + PWA
npm run dev           # Starts Express + Vite dev server on port 3000 (local preview store if no Supabase env)
```
