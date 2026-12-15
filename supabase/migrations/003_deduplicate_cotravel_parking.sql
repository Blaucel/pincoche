-- Migración 003: deduplicación automática en servidor para acompañantes que
-- viajan en el mismo vehículo y confirman el aparcamiento casi a la vez.
-- Ejecutar en el SQL Editor de Supabase sobre proyectos ya creados.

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
      and abs(extract(epoch from (parked_at - new.parked_at))) <= 180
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
