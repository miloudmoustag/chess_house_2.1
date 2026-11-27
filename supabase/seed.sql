-- seed.sql
-- Initial Chess House Club data: 30 Nov 2026 tournament, board 2026/27 & 2025/26,
-- events, FAQ, gallery slots, partners, 24-club league stats, and 5 sample members.

-- 1. Public Settings
insert into public.settings (key, value, is_public) values
  ('club_stats', '{"clubsReached": 24, "iuccUniversities": 22, "iuccStudents": 220, "weeklySessions": 2}'::jsonb, true),
  ('monday_assignment', '{"weekNumber": 1, "note": "Endgames first — King activity & basic checkmates"}'::jsonb, true),
  ('entry_fee', '{"amount": null}'::jsonb, true),
  ('show_personal_contact', '{"enabled": false}'::jsonb, true),
  ('announcement_banner', '{"enabled": false, "text": {"fr": "", "en": "", "ar": ""}}'::jsonb, true),
  ('xp_rewards', '{"session": 20, "puzzles_5": 15, "tournament": 30, "organize_event": 40, "academy_week": 25, "tournament_win": 50}'::jsonb, true)
on conflict (key) do nothing;

-- 2. Next Seeded Tournament (30 November 2026)
insert into public.tournaments (
  slug, type, name, event_date, venue, capacity, deadline, is_open, rounds, time_control, categories, fee, status
) values (
  'internal-rapid-nov-2026',
  'in_person',
  '{"fr": "Tournoi Interne — Novembre 2026", "en": "Internal Tournament — November 2026", "ar": "البطولة الداخلية — نونبر 2026"}'::jsonb,
  '2026-11-30T12:00:00+01:00',
  '{"fr": "Cour du Bloc A, FST Béni Mellal", "en": "Block A Courtyard, FST Béni Mellal", "ar": "ساحة البلوك A، كلية العلوم والتقنيات ببني ملال"}'::jsonb,
  20,
  '2026-11-29T18:00:00+01:00',
  true,
  9,
  '5+2',
  array['open', 'women'],
  null,
  'upcoming'
) on conflict (slug) do nothing;

-- 3. Board 2026/27 & 2025/26
insert into public.board_members (season, role, person_name, sort_order, photo_slot) values
  ('2026/27', '{"fr":"Président","en":"President","ar":"الرئيس"}'::jsonb, 'Miloud Moustage', 1, 'board-miloud'),
  ('2026/27', '{"fr":"Vice-Présidente","en":"Vice-President","ar":"نائبة الرئيس"}'::jsonb, 'Douae Bouuda', 2, 'board-douae'),
  ('2026/27', '{"fr":"Secrétaire Général","en":"Secretary General","ar":"الكاتب العام"}'::jsonb, 'Ayoub Elataoui', 3, 'board-ayoub'),
  ('2026/27', '{"fr":"Trésorier","en":"Treasurer","ar":"أمين المال"}'::jsonb, 'Khalid Elmouhi', 4, 'board-khalid'),
  ('2026/27', '{"fr":"Responsable Événements","en":"Events Officer","ar":"مسؤول الأنشطة"}'::jsonb, 'Haitam Daoud', 5, 'board-haitam'),
  ('2026/27', '{"fr":"Responsable Communication","en":"Communication Officer","ar":"مسؤول التواصل"}'::jsonb, 'Youssef Hamdan', 6, 'board-youssef'),
  ('2026/27', '{"fr":"Responsable Média","en":"Media Officer","ar":"مسؤولة الإعلام"}'::jsonb, 'Doha Douhabi', 7, 'board-doha'),
  ('2025/26', '{"fr":"Président","en":"President","ar":"الرئيس"}'::jsonb, 'Oussama Idlil', 1, null),
  ('2025/26', '{"fr":"Trésorier","en":"Treasurer","ar":"أمين المال"}'::jsonb, 'Miloud Moustage', 2, null),
  ('2025/26', '{"fr":"Activités","en":"Activities","ar":"الأنشطة"}'::jsonb, 'Mohamed Farsaoui', 3, null);

-- 4. Sample Members (for testing name matching & unpaid fee popup)
insert into public.members (full_name, identifier, email, phone, department, status, fees_paid, season) values
  ('Miloud Moustage', 'CNE2025001', 'miloudmoustage@gmail.com', '0634262883', 'Génie Informatique', 'active', true, '2026/27'),
  ('Douae Bouuda', 'CNE2025002', 'douae.example@usms.ac.ma', '0600000002', 'Biologie & Chimie', 'active', true, '2026/27'),
  ('Ayoub Elataoui', 'CNE2025003', 'ayoub.example@usms.ac.ma', '0600000003', 'Mathématiques Appliquées', 'active', true, '2026/27'),
  ('Khalid Elmouhi', 'CNE2025004', 'khalid.example@usms.ac.ma', '0600000004', 'Physique', 'active', true, '2026/27'),
  ('Salma Benali', 'CNE2025005', 'salma.example@usms.ac.ma', '0600000005', 'MIP', 'active', false, '2026/27');

-- 5. Events
insert into public.events (slug, event_type, event_date, is_past, title, summary, location, image_slot) values
  ('tournoi-interne-novembre-2026', 'tournament', '2026-11-30T12:00:00+01:00', false,
    '{"fr":"Tournoi Interne — Novembre 2026","en":"Internal Tournament — November 2026","ar":"البطولة الداخلية — نونبر 2026"}'::jsonb,
    '{"fr":"9 rondes (5+2) sur 20 échiquiers, Open & Féminin.","en":"9 rounds (5+2), 20 boards, Open & Women.","ar":"9 جولات (5+2) على 20 رقعة، فئة مفتوحة وإناث."}'::jsonb,
    '{"fr":"Cour du Bloc A, FST Béni Mellal","en":"Block A Courtyard, FST Béni Mellal","ar":"ساحة البلوك A"}'::jsonb,
    'event-tournament-nov'),
  ('chess-cinema-octobre-2026', 'cinema', '2026-10-30T17:30:00+01:00', true,
    '{"fr":"Chess Cinema — Soirée Cinéma Halloween","en":"Chess Cinema — Halloween Movie Night","ar":"سينما الشطرنج — أمسية هالوين"}'::jsonb,
    '{"fr":"Projection sur le thème des échecs ouverte aux étudiants.","en":"Chess-themed movie screening open to university students.","ar":"عرض فيلم حول الشطرنج مفتوح لطلبة الجامعة."}'::jsonb,
    '{"fr":"FST Béni Mellal","en":"FST Béni Mellal","ar":"كلية العلوم والتقنيات ببني ملال"}'::jsonb,
    'event-cinema')
on conflict (slug) do nothing;

-- 6. Inter-University Clubs
insert into public.clubs (club_name, university, city, points, editions_played) values
  ('Chess House Club', 'FST Béni Mellal (USMS)', 'Béni Mellal', 148, 6),
  ('ENSA Rabat Chess', 'Université Mohammed V', 'Rabat', 142, 6),
  ('EMI Knights', 'École Mohammadia d’Ingénieurs', 'Rabat', 136, 6),
  ('FST Settat Chess', 'Université Hassan I', 'Settat', 129, 6),
  ('EHTP Gambit', 'EHTP Casablanca', 'Casablanca', 124, 6);
