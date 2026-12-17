-- Migración 005: ampliar iconos de vehículos y añadir tabla privada de logs
-- de diagnóstico (device_debug_logs) para la fase alfa de pinCoche 0.3.0.
-- Ejecutar en el SQL Editor de Supabase.

alter table public.vehicles
  drop constraint if exists vehicles_icon_key_check;

alter table public.vehicles
  add constraint vehicles_icon_key_check
  check (
    icon_key in (
      'car',
      'suv',
      'minivan',
      'van',
      'truck',
      'moto',
      'scooter',
      'kickscooter',
      'bike',
      'electric'
    )
  );

create table if not exists public.device_debug_logs (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  device_label text not null check (char_length(trim(device_label)) between 1 and 80),
  app_version text not null default '0.3.0' check (char_length(app_version) <= 32),
  logs_text text not null default '' check (char_length(logs_text) <= 120000),
  updated_at timestamptz not null default now(),
  unique (user_id, device_label)
);

alter table public.device_debug_logs enable row level security;
revoke all on table public.device_debug_logs from anon;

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
