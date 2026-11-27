-- 004_register_player_rpc.sql
-- Transactional tournament registration, membership approval, and pending player promotion.

create or replace function public.register_player(
  p_tournament_id uuid,
  p_full_name text,
  p_identifier text,
  p_contact text,
  p_category text default 'open',
  p_consent boolean default true
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_t public.tournaments%rowtype;
  v_name_key text;
  v_id_norm text;
  v_confirmed_count int;
  v_existing public.registrations%rowtype;
  v_member public.members%rowtype;
  v_reg_status text;
  v_reg_id uuid;
begin
  v_name_key := public.normalize_name(p_full_name);
  v_id_norm := public.normalize_id(p_identifier);

  if p_consent is not true or length(v_name_key) < 3 or p_category not in ('open', 'women') then
    return jsonb_build_object('status', 'invalid');
  end if;

  -- Lock tournament row for capacity consistency
  select * into v_t from public.tournaments where id = p_tournament_id for update;
  if not found then
    return jsonb_build_object('status', 'invalid');
  end if;

  -- Check closed or past deadline
  if v_t.is_open is not true or v_t.status in ('completed', 'cancelled') or now() > v_t.deadline then
    return jsonb_build_object('status', 'closed');
  end if;

  -- Check duplicate registration
  select * into v_existing
    from public.registrations
   where tournament_id = p_tournament_id
     and name_key = v_name_key
     and status <> 'cancelled';
  if found then
    return jsonb_build_object('status', 'already_registered', 'registration_id', v_existing.id);
  end if;

  -- Check capacity (confirmed + member_unpaid count toward reserved boards)
  select count(*) into v_confirmed_count
    from public.registrations
   where tournament_id = p_tournament_id
     and status in ('confirmed', 'member_unpaid');

  if v_confirmed_count >= v_t.capacity then
    return jsonb_build_object('status', 'full');
  end if;

  -- Match member by exact name_key or trigram similarity >= 0.6
  select * into v_member
    from public.members
   where status = 'active'
     and (
       name_key = v_name_key
       or similarity(name_key, v_name_key) >= 0.6
     )
   order by (name_key = v_name_key) desc, similarity(name_key, v_name_key) desc
   limit 1;

  -- If member has a stored identifier, require identifier match
  if found and v_member.identifier is not null and length(trim(v_member.identifier)) > 0 then
    if public.normalize_id(v_member.identifier) <> v_id_norm then
      v_member.id := null;
    end if;
  end if;

  if v_member.id is not null then
    if v_member.fees_paid then
      v_reg_status := 'confirmed';
    else
      v_reg_status := 'member_unpaid';
    end if;
  else
    v_reg_status := 'pending_not_member';
  end if;

  insert into public.registrations (
    tournament_id, member_id, full_name, name_key, identifier, contact, category, status, consent
  ) values (
    p_tournament_id, v_member.id, trim(p_full_name), v_name_key, nullif(trim(p_identifier), ''), nullif(trim(p_contact), ''), p_category, v_reg_status, p_consent
  )
  returning id into v_reg_id;

  return jsonb_build_object(
    'status', v_reg_status,
    'registration_id', v_reg_id,
    'seats_left', greatest(0, v_t.capacity - v_confirmed_count - case when v_reg_status in ('confirmed', 'member_unpaid') then 1 else 0 end)
  );
end;
$$;

-- One-click membership application approval
create or replace function public.approve_membership_application(p_application_id uuid)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_app public.membership_applications%rowtype;
  v_member_id uuid;
begin
  if not public.is_board() then
    raise exception 'Unauthorized';
  end if;

  select * into v_app from public.membership_applications where id = p_application_id for update;
  if not found then
    raise exception 'Application not found';
  end if;

  insert into public.members (full_name, identifier, email, department, status, fees_paid)
  values (v_app.full_name, v_app.identifier, v_app.email, v_app.department, 'active', true)
  returning id into v_member_id;

  update public.membership_applications set status = 'approved' where id = p_application_id;
  return v_member_id;
end;
$$;

-- Promote a pending tournament registration after membership is verified
create or replace function public.promote_pending_registration(p_registration_id uuid)
returns boolean
language plpgsql
security definer
set search_path = public
as $$
declare
  v_reg public.registrations%rowtype;
  v_t public.tournaments%rowtype;
  v_count int;
begin
  if not public.is_board() then
    raise exception 'Unauthorized';
  end if;

  select * into v_reg from public.registrations where id = p_registration_id for update;
  if not found then
    return false;
  end if;

  select * into v_t from public.tournaments where id = v_reg.tournament_id for update;
  select count(*) into v_count from public.registrations where tournament_id = v_t.id and status = 'confirmed';
  if v_count >= v_t.capacity then
    raise exception 'Tournament capacity reached';
  end if;

  update public.registrations set status = 'confirmed' where id = p_registration_id;
  return true;
end;
$$;
