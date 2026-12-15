-- Migración incremental idempotente de endurecimiento de seguridad para pinCoche
-- Ejecutar en Supabase SQL Editor sobre un proyecto que ya tenga schema.sql aplicado.

-- 1. Restricciones CHECK de integridad de datos
do $$
begin
  if not exists (
    select 1 from pg_constraint
    where conname = 'profiles_display_name_len_chk'
  ) then
    alter table public.profiles
      add constraint profiles_display_name_len_chk
      check (char_length(trim(display_name)) between 1 and 80) not valid;
    alter table public.profiles validate constraint profiles_display_name_len_chk;
  end if;

  if not exists (
    select 1 from pg_constraint
    where conname = 'profiles_avatar_url_https_chk'
  ) then
    alter table public.profiles
      add constraint profiles_avatar_url_https_chk
      check (
        avatar_url is null
        or (char_length(avatar_url) <= 500 and avatar_url ~ '^https://')
      ) not valid;
    alter table public.profiles validate constraint profiles_avatar_url_https_chk;
  end if;

  if not exists (
    select 1 from pg_constraint
    where conname = 'vehicles_icon_key_chk'
  ) then
    alter table public.vehicles
      add constraint vehicles_icon_key_chk
      check (icon_key in ('car', 'suv', 'moto', 'van', 'electric')) not valid;
    alter table public.vehicles validate constraint vehicles_icon_key_chk;
  end if;

  if not exists (
    select 1 from pg_constraint
    where conname = 'parking_locations_accuracy_chk'
  ) then
    alter table public.parking_locations
      add constraint parking_locations_accuracy_chk
      check (accuracy_m is null or (accuracy_m >= 0 and accuracy_m <= 10000)) not valid;
    alter table public.parking_locations validate constraint parking_locations_accuracy_chk;
  end if;
end;
$$;

-- 2. Triggers anti-abuso e invariantes
create or replace function public.validate_parking_location_before_insert()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  if new.parked_at > now() + interval '5 minutes' then
    raise exception 'La fecha de aparcamiento no es válida';
  end if;
  return new;
end;
$$;

drop trigger if exists trg_validate_parking_location on public.parking_locations;
create trigger trg_validate_parking_location
  before insert on public.parking_locations
  for each row
  execute function public.validate_parking_location_before_insert();

create or replace function public.prevent_vehicle_group_change()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  if new.group_id is distinct from old.group_id then
    raise exception 'No se puede cambiar el grupo de un vehículo';
  end if;
  return new;
end;
$$;

drop trigger if exists trg_prevent_vehicle_group_change on public.vehicles;
create trigger trg_prevent_vehicle_group_change
  before update on public.vehicles
  for each row
  execute function public.prevent_vehicle_group_change();

create or replace function public.prevent_last_admin_removal()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if old.role = 'admin'
     and exists (select 1 from public.family_groups where id = old.group_id)
     and exists (
       select 1
       from public.group_members gm
       where gm.group_id = old.group_id
         and gm.user_id <> old.user_id
     )
     and not exists (
       select 1
       from public.group_members gm
       where gm.group_id = old.group_id
         and gm.user_id <> old.user_id
         and gm.role = 'admin'
     ) then
    raise exception 'No puedes quitar al último administrador mientras haya otros miembros en el grupo';
  end if;
  return old;
end;
$$;

drop trigger if exists trg_prevent_last_admin_removal on public.group_members;
create trigger trg_prevent_last_admin_removal
  before delete on public.group_members
  for each row
  execute function public.prevent_last_admin_removal();

-- 3. Sanitización de perfiles al crear usuario
create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  raw_name text;
  safe_name text;
  raw_avatar text;
  safe_avatar text;
begin
  raw_name := coalesce(
    new.raw_user_meta_data ->> 'full_name',
    new.raw_user_meta_data ->> 'name',
    split_part(coalesce(new.email, 'Usuario'), '@', 1)
  );
  safe_name := left(nullif(trim(raw_name), ''), 80);
  if safe_name is null then
    safe_name := 'Usuario';
  end if;

  raw_avatar := trim(coalesce(new.raw_user_meta_data ->> 'avatar_url', ''));
  if raw_avatar ~ '^https://' and char_length(raw_avatar) <= 500 then
    safe_avatar := raw_avatar;
  else
    safe_avatar := null;
  end if;

  insert into public.profiles (id, display_name, avatar_url)
  values (new.id, safe_name, safe_avatar)
  on conflict (id) do update
    set display_name = excluded.display_name,
        avatar_url = excluded.avatar_url;
  return new;
end;
$$;

-- 4. RPCs de invitación endurecidos (purga + longitud mínima de token + no gastar uso si ya es miembro)
create or replace function public.create_group_invite(
  target_group_id uuid,
  ttl_minutes int default 30,
  invite_max_uses int default 1
)
returns table (token text, expires_at timestamptz)
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  uid uuid := auth.uid();
  raw_token text;
  exp_time timestamptz;
begin
  if uid is null or not public.is_group_admin(target_group_id) then
    raise exception 'Solo un administrador del grupo puede crear invitaciones';
  end if;

  delete from public.group_invites as gi
  where gi.group_id = target_group_id
    and (gi.expires_at < now() or gi.uses_count >= gi.max_uses);

  raw_token := encode(gen_random_bytes(24), 'hex');
  exp_time := now() + make_interval(mins => greatest(5, least(ttl_minutes, 1440)));

  insert into public.group_invites (group_id, token_hash, created_by, expires_at, max_uses)
  values (
    target_group_id,
    encode(digest(convert_to(raw_token, 'UTF8'), 'sha256'), 'hex'),
    uid,
    exp_time,
    greatest(1, least(invite_max_uses, 10))
  );

  return query select raw_token, exp_time;
end;
$$;

create or replace function public.redeem_group_invite(raw_token text)
returns uuid
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  uid uuid := auth.uid();
  cleaned_token text;
  hashed text;
  inv record;
begin
  if uid is null then
    raise exception 'Debes iniciar sesión antes de unirte a un grupo';
  end if;

  cleaned_token := trim(coalesce(raw_token, ''));
  if char_length(cleaned_token) < 32 or char_length(cleaned_token) > 128 then
    raise exception 'Invitación no válida';
  end if;

  hashed := encode(digest(convert_to(cleaned_token, 'UTF8'), 'sha256'), 'hex');

  select *
  into inv
  from public.group_invites as gi
  where gi.token_hash = hashed
  for update;

  if not found then
    raise exception 'Invitación no válida';
  end if;

  if inv.expires_at < now() then
    raise exception 'La invitación ha caducado';
  end if;

  if inv.uses_count >= inv.max_uses then
    raise exception 'La invitación ya alcanzó el límite de usos';
  end if;

  if exists (
    select 1
    from public.group_members gm
    where gm.group_id = inv.group_id
      and gm.user_id = uid
  ) then
    return inv.group_id;
  end if;

  insert into public.group_members (group_id, user_id, role)
  values (inv.group_id, uid, 'member')
  on conflict (group_id, user_id) do nothing;

  update public.group_invites as gi
  set uses_count = gi.uses_count + 1
  where gi.id = inv.id;

  return inv.group_id;
end;
$$;

-- 5. Revocar privilegios al rol anónimo y restringir ejecución de funciones
revoke all on all tables in schema public from anon;
revoke all on all sequences in schema public from anon;

revoke all on function public.prune_parking_locations_after_insert() from public, anon, authenticated;
revoke all on function public.validate_parking_location_before_insert() from public, anon, authenticated;
revoke all on function public.prevent_vehicle_group_change() from public, anon, authenticated;
revoke all on function public.prevent_last_admin_removal() from public, anon, authenticated;
revoke all on function public.handle_new_user() from public, anon, authenticated;

revoke all on function public.is_group_member(uuid) from public, anon;
grant execute on function public.is_group_member(uuid) to authenticated;

revoke all on function public.is_group_admin(uuid) from public, anon;
grant execute on function public.is_group_admin(uuid) to authenticated;

revoke all on function public.create_family_group_with_vehicle(text, text, text, text) from public, anon;
grant execute on function public.create_family_group_with_vehicle(text, text, text, text) to authenticated;

revoke all on function public.create_group_invite(uuid, int, int) from public, anon;
grant execute on function public.create_group_invite(uuid, int, int) to authenticated;

revoke all on function public.redeem_group_invite(text) from public, anon;
grant execute on function public.redeem_group_invite(text) to authenticated;

-- 6. Asegurar políticas explícitas `to authenticated`
drop policy if exists "profiles_select_group" on public.profiles;
create policy "profiles_select_group" on public.profiles
  for select to authenticated
  using (
    auth.uid() = id
    or exists (
      select 1
      from public.group_members gm1
      join public.group_members gm2 on gm1.group_id = gm2.group_id
      where gm1.user_id = auth.uid()
        and gm2.user_id = profiles.id
    )
  );

drop policy if exists "profiles_update_own" on public.profiles;
create policy "profiles_update_own" on public.profiles
  for update to authenticated
  using (auth.uid() = id)
  with check (auth.uid() = id);

drop policy if exists "groups_select_member" on public.family_groups;
create policy "groups_select_member" on public.family_groups
  for select to authenticated
  using (public.is_group_member(id));

drop policy if exists "groups_update_admin" on public.family_groups;
create policy "groups_update_admin" on public.family_groups
  for update to authenticated
  using (public.is_group_admin(id))
  with check (public.is_group_admin(id));

drop policy if exists "groups_delete_admin" on public.family_groups;
create policy "groups_delete_admin" on public.family_groups
  for delete to authenticated
  using (public.is_group_admin(id));

drop policy if exists "members_select_group" on public.group_members;
create policy "members_select_group" on public.group_members
  for select to authenticated
  using (public.is_group_member(group_id));

drop policy if exists "members_delete_admin_or_self" on public.group_members;
create policy "members_delete_admin_or_self" on public.group_members
  for delete to authenticated
  using (public.is_group_admin(group_id) or user_id = auth.uid());

drop policy if exists "invites_select_admin" on public.group_invites;
create policy "invites_select_admin" on public.group_invites
  for select to authenticated
  using (public.is_group_admin(group_id));

drop policy if exists "invites_delete_admin" on public.group_invites;
create policy "invites_delete_admin" on public.group_invites
  for delete to authenticated
  using (public.is_group_admin(group_id));

drop policy if exists "vehicles_select_member" on public.vehicles;
create policy "vehicles_select_member" on public.vehicles
  for select to authenticated
  using (public.is_group_member(group_id));

drop policy if exists "vehicles_insert_member" on public.vehicles;
create policy "vehicles_insert_member" on public.vehicles
  for insert to authenticated
  with check (public.is_group_member(group_id));

drop policy if exists "vehicles_update_member" on public.vehicles;
create policy "vehicles_update_member" on public.vehicles
  for update to authenticated
  using (public.is_group_member(group_id))
  with check (public.is_group_member(group_id));

drop policy if exists "vehicles_delete_admin" on public.vehicles;
create policy "vehicles_delete_admin" on public.vehicles
  for delete to authenticated
  using (public.is_group_admin(group_id));

drop policy if exists "parking_select_member" on public.parking_locations;
create policy "parking_select_member" on public.parking_locations
  for select to authenticated
  using (
    exists (
      select 1
      from public.vehicles v
      where v.id = parking_locations.vehicle_id
        and public.is_group_member(v.group_id)
    )
  );

drop policy if exists "parking_insert_member" on public.parking_locations;
create policy "parking_insert_member" on public.parking_locations
  for insert to authenticated
  with check (
    exists (
      select 1
      from public.vehicles v
      where v.id = parking_locations.vehicle_id
        and public.is_group_member(v.group_id)
    )
  );
