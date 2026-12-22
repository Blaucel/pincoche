-- Migración 007: borrado seguro de cuenta propia (delete_my_account)
-- y transferencia atómica del rol de administrador (transfer_group_admin).
-- Ejecutar en el SQL Editor de Supabase.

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

  -- Gestionar los grupos a los que pertenece el usuario sin borrar grupos compartidos
  -- ni bloquear el trigger prevent_last_admin_removal.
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
      -- Último miembro del grupo: eliminar el grupo y sus vehículos/aparcamientos.
      delete from public.family_groups where id = grp.group_id;
    else
      -- Promover al sucesor si era el único admin y reasignar created_by si procede
      -- para evitar que el borrado en cascada destruya el grupo compartido.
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
