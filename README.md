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
- **Database (`supabase/setup_supabase.sql`)**: Single idempotent SQL setup script compatible with your existing `public.profiles` roster (`id, first_name, last_name, phone, email, chess_elo, created_at, fees_states`), adding `faculty` (default `NULL`), `member_accounts`, trigger-protected `fees_states`, strict Row-Level Security, and `security definer` RPCs.
- **Chess House Academy**: Lazy-loaded 8-week "backwards" curriculum (`week1.json`–`week8.json`: Endgames -> Middlegame -> Openings), 108 `chess.js`-validated tactical puzzles, Web Worker alpha-beta practice lab (3 strengths + endgame verdict), 5-category PGN mistake analyzer + heatmap + Weakness Radar, SM-2 spaced repetition, Guess-the-Move, client-side PDF cheat-sheets/certificates, and Socratic AI Coach.

---

## 2. Deployment Instructions (Vercel + Supabase + Turnstile + Gemini)

### Step 1 — Run the Single Unified SQL Script in Supabase
1. Open **SQL Editor** in your Supabase project (`https://supabase.com/dashboard`).
2. Paste and run **`supabase/setup_supabase.sql`** once (it preserves your existing `public.profiles` rows, keeps `faculty` as `NULL` until each member edits it, protects `fees_states` so students cannot modify it, and creates all tables, RLS policies, triggers, and RPCs).

### Step 2 — Enable Email Verification Code (OTP) & Google Sign-In
1. **Email Verification Code**: In **Supabase → Authentication → Providers → Email**, make sure **Email** is enabled. Then go to **Authentication → Email Templates → Magic Link** and include `{{ .Token }}` in the email body (for example: `<p>Your Chess House verification code is: <strong>{{ .Token }}</strong></p>`) so students receive a 6-digit code they can type right into `/account`.
2. **Continue with Google**: Create an OAuth Client ID (Web application) in Google Cloud Console with Authorized redirect URI `https://<your-project-ref>.supabase.co/auth/v1/callback`, then paste the Client ID and Client Secret into **Supabase → Authentication → Providers → Google** and toggle it **On**.
3. **Redirect URLs**: In **Supabase → Authentication → URL Configuration**, set **Site URL** to your Vercel URL (e.g. `https://chess-house-2-1.vercel.app`) and add `https://chess-house-2-1.vercel.app/**` to **Redirect URLs**.

### Step 3 — Connect Vercel & Deploy
1. Import your GitHub repository into **Vercel (Hobby plan)**.
2. In **Vercel → Project Settings → Environment Variables**, add:
   - `VITE_SUPABASE_URL` = `https://<your-project-ref>.supabase.co`
   - `VITE_SUPABASE_PUBLISHABLE_KEY` = `sb_publishable_...`
   - `SUPABASE_URL` = `https://<your-project-ref>.supabase.co`
   - `SUPABASE_PUBLISHABLE_KEY` = `sb_publishable_...`
   - Optional: `VITE_TURNSTILE_SITE_KEY`, `TURNSTILE_SECRET_KEY`, `GEMINI_API_KEY`, `GEMINI_MODEL`, `CRON_SECRET`, `SHOW_PERSONAL_CONTACT` (`false`).
3. Click **Deploy** (or **Redeploy** after saving environment variables). Vercel builds with `npm run build` and runs `/api/*` automatically.


---

## 3. Local Development

```bash
npm install
npm run build         # Validates all 108 puzzles + 8 week JSONs with chess.js, then builds Vite + PWA
npm run dev           # Starts Express + Vite dev server on port 3000 (local preview store if no Supabase env)
```
