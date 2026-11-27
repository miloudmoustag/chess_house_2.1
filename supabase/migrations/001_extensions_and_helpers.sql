-- 001_extensions_and_helpers.sql
-- Chess House Club (FST Béni Mellal) — Extensions & Normalization Helpers

create extension if not exists unaccent;
create extension if not exists pg_trgm;
create extension if not exists pgcrypto;

-- Normalize names identically to src/lib/normalize.ts:
-- lowercase, unaccent, normalize Arabic letter variants, strip punctuation, sort tokens alphabetically.
create or replace function public.normalize_name(raw text)
returns text
language plpgsql
immutable
as $$
declare
  cleaned text;
  tokens text[];
begin
  if raw is null then
    return '';
  end if;

  cleaned := lower(unaccent(trim(raw)));
  -- Remove Arabic tashkeel / tatweel
  cleaned := regexp_replace(cleaned, '[\u064B-\u065F\u0670\u0640]', '', 'g');
  -- Normalize Arabic Alef, Teh Marbuta, Alef Maksura, Hamza forms
  cleaned := regexp_replace(cleaned, '[أإآٱ]', 'ا', 'g');
  cleaned := replace(cleaned, 'ة', 'ه');
  cleaned := replace(cleaned, 'ى', 'ي');
  cleaned := replace(cleaned, 'ؤ', 'و');
  cleaned := replace(cleaned, 'ئ', 'ي');
  -- Strip punctuation, keep letters/digits/spaces
  cleaned := regexp_replace(cleaned, '[^[:alnum:]\s\u0600-\u06FF]+', ' ', 'g');
  cleaned := trim(regexp_replace(cleaned, '\s+', ' ', 'g'));

  if cleaned = '' then
    return '';
  end if;

  select array_agg(tok order by tok)
    into tokens
    from regexp_split_to_table(cleaned, '\s+') as tok
   where tok <> '';

  return coalesce(array_to_string(tokens, ' '), '');
end;
$$;

-- Normalize student ID or Moroccan phone numbers (+212 / 00212 -> 0)
create or replace function public.normalize_id(raw text)
returns text
language plpgsql
immutable
as $$
declare
  s text;
begin
  if raw is null then
    return '';
  end if;
  s := lower(regexp_replace(trim(raw), '[\s\-().+]+', '', 'g'));
  if left(s, 5) = '00212' then
    s := '0' || substr(s, 6);
  elsif left(s, 3) = '212' and length(s) >= 12 then
    s := '0' || substr(s, 4);
  end if;
  return s;
end;
$$;

-- Trigger helper to keep name_key synchronized on insert/update
create or replace function public.set_name_key()
returns trigger
language plpgsql
as $$
begin
  if new.full_name is not null then
    new.name_key := public.normalize_name(new.full_name);
  end if;
  return new;
end;
$$;

-- Role helpers for RLS (SECURITY DEFINER with fixed search_path)
create or replace function public.is_board()
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1 from public.profiles
    where id = auth.uid()
      and role in ('board', 'admin')
  );
$$;

create or replace function public.is_admin()
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1 from public.profiles
    where id = auth.uid()
      and role = 'admin'
  );
$$;
