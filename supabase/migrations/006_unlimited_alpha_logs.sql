-- Migración 006: permitir acumulación indefinida de logs alfa en
-- public.device_debug_logs hasta que el usuario los borre manualmente.
-- Ejecutar en el SQL Editor de Supabase.

alter table public.device_debug_logs
  drop constraint if exists device_debug_logs_logs_text_check;
