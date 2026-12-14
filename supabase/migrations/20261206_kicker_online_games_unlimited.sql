-- =====================================================================
-- Kicker+ : les parties de poker en ligne (soirées « en ligne uniquement »)
-- ne comptent pas dans la limite de 4 soirées par mois de la version gratuite.
-- (déjà appliquée sur la base le 6 décembre 2026)
-- =====================================================================
create or replace function public.kicker_game_limit()
returns trigger language plpgsql security definer set search_path = public as $$
declare me text := (auth.uid())::text; m text; n int;
begin
  if me is null or new.group_id is null or public.group_is_plus(new.group_id) then return new; end if;
  -- Les parties de poker en ligne (soirées « en ligne uniquement ») sont illimitées
  if coalesce(new.data ->> 'onlineOnly', '') = 'true' then return new; end if;
  m := left(coalesce(nullif(new.data ->> 'date', ''), to_char(now() at time zone 'Europe/Paris', 'YYYY-MM-DD')), 7);
  select count(*) into n from public.games x
   where x.group_id = new.group_id
     and coalesce(x.data ->> 'onlineOnly', '') <> 'true'
     and left(coalesce(nullif(x.data ->> 'date', ''), to_char(x.updated_at at time zone 'Europe/Paris', 'YYYY-MM-DD')), 7) = m;
  if n >= 4 then
    raise exception 'KICKER_PLUS_GAMES: limite de 4 soirées ce mois-ci';
  end if;
  return new;
end $$;
