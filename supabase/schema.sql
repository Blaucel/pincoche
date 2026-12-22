-- Esquema completo para pinCoche en Supabase (PostgreSQL + RLS + Realtime)
-- Ejecutar en Supabase SQL Editor.

create extension if not exists pgcrypto with schema extensions;

-- 1. Perfiles de usuario (sin datos de ubicación)
create table if not exists public.profiles (
  id uuid primary key references auth.users (id) on delete cascade,
  display_name text not null default 'Usuario'
    check (char_length(trim(display_name)) between 1 and 80),
  avatar_url text
    check (
      avatar_url is null
      or (char_length(avatar_url) <= 500 and avatar_url ~ '^https://')
    ),
  created_at timestamptz not null default now()
);

-- 2. Grupos familiares
create table if not exists public.family_groups (
  id uuid primary key default gen_random_uuid(),
  name text not null check (char_length(trim(name)) between 1 and 80),
  created_by uuid not null references auth.users (id) on delete cascade,
  created_at timestamptz not null default now()
);

-- 3. Miembros de grupo
create table if not exists public.group_members (
  group_id uuid not null references public.family_groups (id) on delete cascade,
  user_id uuid not null references auth.users (id) on delete cascade,
  role text not null default 'member' check (role in ('admin', 'member')),
  joined_at timestamptz not null default now(),
  primary key (group_id, user_id)
);

-- 4. Invitaciones QR temporales (solo se almacena hash SHA-256 del token)
create table if not exists public.group_invites (
  id uuid primary key default gen_random_uuid(),
  group_id uuid not null references public.family_groups (id) on delete cascade,
  token_hash text not null unique,
  created_by uuid not null references auth.users (id) on delete cascade,
  expires_at timestamptz not null,
  max_uses int not null default 1 check (max_uses >= 1 and max_uses <= 20),
  uses_count int not null default 0,
  created_at timestamptz not null default now()
);

-- 5. Vehículos del grupo
create table if not exists public.vehicles (
  id uuid primary key default gen_random_uuid(),
  group_id uuid not null references public.family_groups (id) on delete cascade,
  name text not null check (char_length(trim(name)) between 1 and 60),
  color_hex text not null default '#0D9488' check (color_hex ~ '^#[0-9A-Fa-f]{6}$'),
  icon_key text not null default 'car'
    check (icon_key in ('car', 'suv', 'minivan', 'van', 'truck', 'moto', 'scooter', 'kickscooter', 'bike', 'electric')),
  created_at timestamptz not null default now()
);

-- 6. Últimos 5 estacionamientos por vehículo (solo coordenadas + vehicle_id)
create table if not exists public.parking_locations (
  id uuid primary key default gen_random_uuid(),
  vehicle_id uuid not null references public.vehicles (id) on delete cascade,
  latitude double precision not null check (latitude between -90 and 90),
  longitude double precision not null check (longitude between -180 and 180),
  accuracy_m real check (accuracy_m is null or (accuracy_m >= 0 and accuracy_m <= 10000)),
  source text not null default 'auto' check (source in ('auto', 'manual')),
  parked_at timestamptz not null default now()
);

create index if not exists idx_parking_locations_vehicle_time
  on public.parking_locations (vehicle_id, parked_at desc, id desc);

-- 7. Logs de diagnóstico sincronizados en fase alfa (privados por usuario, sin límite hasta borrado manual)
create table if not exists public.device_debug_logs (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  device_label text not null check (char_length(trim(device_label)) between 1 and 80),
  app_version text not null default '0.4.0' check (char_length(app_version) <= 32),
  logs_text text not null default '',
  updated_at timestamptz not null default now(),
  unique (user_id, device_label)
);

-- Trigger: mantener estrictamente los últimos 5 estacionamientos por vehículo
create or replace function public.prune_parking_locations_after_insert()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  delete from public.parking_locations
  where id in (
    select id
    from public.parking_locations
    where vehicle_id = new.vehicle_id
    order by parked_at desc, id desc
    offset 5
  );
  return null;
end;
$$;

drop trigger if exists trg_prune_parking_locations on public.parking_locations;
create trigger trg_prune_parking_locations
  after insert on public.parking_locations
  for each row
  execute function public.prune_parking_locations_after_insert();

-- Trigger: impedir fechas de aparcamiento futuras que congelen el último registro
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

-- Trigger: deduplicar registros automáticos muy cercanos de acompañantes que viajan juntos
create or replace function public.deduplicate_recent_parking_before_insert()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  dup_record record;
  dlat double precision;
  dlon double precision;
  distance_m double precision;
begin
  if new.source <> 'auto' then
    return new;
  end if;

  for dup_record in
    select id, latitude, longitude, accuracy_m, parked_at
    from public.parking_locations
    where vehicle_id = new.vehicle_id
      and source = 'auto'
      and abs(extract(epoch from (parked_at - new.parked_at))) <= 600
    order by parked_at desc, id desc
    limit 5
  loop
    dlat := radians(dup_record.latitude - new.latitude);
    dlon := radians(dup_record.longitude - new.longitude);
    distance_m := 6371000.0 * 2.0 * asin(
      sqrt(
        least(
          1.0,
          greatest(
            0.0,
            sin(dlat / 2.0) * sin(dlat / 2.0) +
            cos(radians(new.latitude)) * cos(radians(dup_record.latitude)) *
            sin(dlon / 2.0) * sin(dlon / 2.0)
          )
        )
      )
    );

    if distance_m <= 100.0 then
      -- Conservar las coordenadas con mejor precisión GPS y eliminar el registro duplicado
      if dup_record.accuracy_m is not null
         and (new.accuracy_m is null or dup_record.accuracy_m < new.accuracy_m) then
        new.latitude := dup_record.latitude;
        new.longitude := dup_record.longitude;
        new.accuracy_m := dup_record.accuracy_m;
      end if;
      new.parked_at := greatest(dup_record.parked_at, new.parked_at);

      delete from public.parking_locations where id = dup_record.id;
    end if;
  end loop;

  return new;
end;
$$;

drop trigger if exists trg_zz_deduplicate_recent_parking on public.parking_locations;
create trigger trg_zz_deduplicate_recent_parking
  before insert on public.parking_locations
  for each row
  execute function public.deduplicate_recent_parking_before_insert();

-- Trigger: impedir cambiar de grupo un vehículo existente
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

-- Trigger: evitar dejar un grupo sin administradores mientras queden otros miembros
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

-- Trigger: crear perfil automáticamente al registrarse con OAuth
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

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created
  after insert on auth.users
  for each row
  execute function public.handle_new_user();

-- Funciones auxiliares RLS
create or replace function public.is_group_member(target_group_id uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1
    from public.group_members gm
    where gm.group_id = target_group_id
      and gm.user_id = auth.uid()
  );
$$;

create or replace function public.is_group_admin(target_group_id uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1
    from public.group_members gm
    where gm.group_id = target_group_id
      and gm.user_id = auth.uid()
      and gm.role = 'admin'
  );
$$;

-- RPC: crear grupo familiar + membresía admin + primer vehículo en una transacción
create or replace function public.create_family_group_with_vehicle(
  group_name text,
  vehicle_name text,
  color_hex text default '#0D9488',
  icon_key text default 'car'
)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  uid uuid := auth.uid();
  new_group_id uuid;
begin
  if uid is null then
    raise exception 'No autenticado';
  end if;

  insert into public.family_groups (name, created_by)
  values (trim(group_name), uid)
  returning id into new_group_id;

  insert into public.group_members (group_id, user_id, role)
  values (new_group_id, uid, 'admin');

  insert into public.vehicles (group_id, name, color_hex, icon_key)
  values (
    new_group_id,
    trim(vehicle_name),
    coalesce(color_hex, '#0D9488'),
    coalesce(icon_key, 'car')
  );

  return new_group_id;
end;
$$;

-- RPC: generar invitación temporal para QR (purgando antes caducadas o agotadas)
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

-- RPC: canjear token leído desde un QR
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

-- Activar Row-Level Security en TODAS las tablas (cero acceso anónimo)
alter table public.profiles enable row level security;
alter table public.family_groups enable row level security;
alter table public.group_members enable row level security;
alter table public.group_invites enable row level security;
alter table public.vehicles enable row level security;
alter table public.parking_locations enable row level security;
alter table public.device_debug_logs enable row level security;

-- Revocar privilegios al rol anónimo y restringir ejecución de funciones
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

-- Políticas profiles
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

-- Políticas family_groups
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

-- Políticas group_members
drop policy if exists "members_select_group" on public.group_members;
create policy "members_select_group" on public.group_members
  for select to authenticated
  using (public.is_group_member(group_id));

drop policy if exists "members_delete_admin_or_self" on public.group_members;
create policy "members_delete_admin_or_self" on public.group_members
  for delete to authenticated
  using (public.is_group_admin(group_id) or user_id = auth.uid());

-- Políticas group_invites (solo admins ven o borran invitaciones de su grupo)
drop policy if exists "invites_select_admin" on public.group_invites;
create policy "invites_select_admin" on public.group_invites
  for select to authenticated
  using (public.is_group_admin(group_id));

drop policy if exists "invites_delete_admin" on public.group_invites;
create policy "invites_delete_admin" on public.group_invites
  for delete to authenticated
  using (public.is_group_admin(group_id));

-- Políticas vehicles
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

-- Políticas parking_locations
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

-- Políticas device_debug_logs (solo el propio usuario ve/actualiza sus logs)
drop policy if exists "debug_logs_select_own" on public.device_debug_logs;
create policy "debug_logs_select_own" on public.device_debug_logs
  for select to authenticated
  using (user_id = auth.uid());

drop policy if exists "debug_logs_insert_own" on public.device_debug_logs;
create policy "debug_logs_insert_own" on public.device_debug_logs
  for insert to authenticated
  with check (user_id = auth.uid());

drop policy if exists "debug_logs_update_own" on public.device_debug_logs;
create policy "debug_logs_update_own" on public.device_debug_logs
  for update to authenticated
  using (user_id = auth.uid())
  with check (user_id = auth.uid());

drop policy if exists "debug_logs_delete_own" on public.device_debug_logs;
create policy "debug_logs_delete_own" on public.device_debug_logs
  for delete to authenticated
  using (user_id = auth.uid());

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

-- Políticas device_debug_logs (solo el propio usuario ve/actualiza sus logs)
drop policy if exists "debug_logs_select_own" on public.device_debug_logs;
create policy "debug_logs_select_own" on public.device_debug_logs
  for select to authenticated
  using (user_id = auth.uid());

drop policy if exists "debug_logs_insert_own" on public.device_debug_logs;
create policy "debug_logs_insert_own" on public.device_debug_logs
  for insert to authenticated
  with check (user_id = auth.uid());

drop policy if exists "debug_logs_update_own" on public.device_debug_logs;
create policy "debug_logs_update_own" on public.device_debug_logs
  for update to authenticated
  using (user_id = auth.uid())
  with check (user_id = auth.uid());

drop policy if exists "debug_logs_delete_own" on public.device_debug_logs;
create policy "debug_logs_delete_own" on public.device_debug_logs
  for delete to authenticated
  using (user_id = auth.uid());

-- Realtime para sincronización instantánea entre familiares
do $$
begin
  if not exists (
    select 1
    from pg_publication_tables
    where pubname = 'supabase_realtime'
      and schemaname = 'public'
      and tablename = 'parking_locations'
  ) then
    alter publication supabase_realtime add table public.parking_locations;
  end if;

  if not exists (
    select 1
    from pg_publication_tables
    where pubname = 'supabase_realtime'
      and schemaname = 'public'
      and tablename = 'vehicles'
  ) then
    alter publication supabase_realtime add table public.vehicles;
  end if;
end;
$$;

-- RPC: transferir rol de administrador a otro miembro del grupo
create or replace function public.transfer_group_admin(
  target_group_id uuid,
  new_admin_user_id uuid
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  uid uuid := auth.uid();
begin
  if uid is null then
    raise exception 'No autenticado';
  end if;

  if not public.is_group_admin(target_group_id) then
    raise exception 'Solo un administrador puede transferir la administración';
  end if;

  if new_admin_user_id is null or new_admin_user_id = uid then
    raise exception 'Selecciona otro miembro del grupo';
  end if;

  if not exists (
    select 1
    from public.group_members gm
    where gm.group_id = target_group_id
      and gm.user_id = new_admin_user_id
  ) then
    raise exception 'El usuario seleccionado no pertenece al grupo';
  end if;

  update public.group_members
  set role = 'admin'
  where group_id = target_group_id
    and user_id = new_admin_user_id;

  update public.group_members
  set role = 'member'
  where group_id = target_group_id
    and user_id = uid;
end;
$$;

revoke all on function public.transfer_group_admin(uuid, uuid) from public, anon;
grant execute on function public.transfer_group_admin(uuid, uuid) to authenticated;

-- RPC: eliminar cuenta propia de forma segura sin destruir grupos compartidos
create or replace function public.delete_my_account()
returns void
language plpgsql
security definer
set search_path = public, auth
as $$
declare
  uid uuid := auth.uid();
  grp record;
  successor_id uuid;
begin
  if uid is null then
    raise exception 'No autenticado';
  end if;

  for grp in
    select gm.group_id, gm.role
    from public.group_members gm
    where gm.user_id = uid
  loop
    select gm.user_id into successor_id
    from public.group_members gm
    where gm.group_id = grp.group_id
      and gm.user_id <> uid
    order by (case when gm.role = 'admin' then 0 else 1 end), gm.joined_at asc
    limit 1;

    if successor_id is null then
      delete from public.family_groups where id = grp.group_id;
    else
      if grp.role = 'admin' and not exists (
        select 1
        from public.group_members gm
        where gm.group_id = grp.group_id
          and gm.user_id <> uid
          and gm.role = 'admin'
      ) then
        update public.group_members
        set role = 'admin'
        where group_id = grp.group_id
          and user_id = successor_id;
      end if;

      update public.family_groups
      set created_by = successor_id
      where id = grp.group_id
        and created_by = uid;
    end if;
  end loop;

  delete from public.group_invites where created_by = uid;
  delete from public.device_debug_logs where user_id = uid;
  delete from auth.users where id = uid;
end;
$$;

revoke all on function public.delete_my_account() from public, anon;
grant execute on function public.delete_my_account() to authenticated;
