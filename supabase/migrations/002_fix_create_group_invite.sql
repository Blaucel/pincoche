-- Corrige el error 400 (PL/pgSQL 42702: columna "expires_at" ambigua en create_group_invite)
-- Ejecutar una vez en Supabase SQL Editor.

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

revoke all on function public.create_group_invite(uuid, int, int) from public, anon;
grant execute on function public.create_group_invite(uuid, int, int) to authenticated;

revoke all on function public.redeem_group_invite(text) from public, anon;
grant execute on function public.redeem_group_invite(text) to authenticated;
