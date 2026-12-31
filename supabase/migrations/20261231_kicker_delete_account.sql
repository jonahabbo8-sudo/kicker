-- Suppression du compte par le joueur. Déjà appliquée en base le 31/12/2026.
CREATE OR REPLACE FUNCTION public.kicker_delete_account(p_uid uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  me text := p_uid::text;
  g record;
  heir text;
  pseudo text;
  gids text[];
  n_transferred int := 0;
  n_deleted int := 0;
begin
  select data ->> 'name' into pseudo from public.players where id = me;
  select coalesce(array_agg(id), '{}') into gids from public.groups
   where data ->> 'createdBy' = me or coalesce(data -> 'members', '{}'::jsonb) ? me;

  -- Groupes qu'il organise : confiés au plus ancien membre restant, sinon supprimés avec leurs soirées.
  for g in select id, data from public.groups where data ->> 'createdBy' = me for update loop
    select m.key into heir
      from jsonb_each(coalesce(g.data -> 'members', '{}'::jsonb)) m
      join auth.users u on u.id::text = m.key
     where m.key <> me
     order by coalesce((m.value ->> 'joinedAt')::numeric, 0), m.key limit 1;
    if heir is null then
      delete from public.poker_tables where group_id = g.id;
      delete from public.groups where id = g.id;
      n_deleted := n_deleted + 1;
    else
      update public.groups set data = jsonb_set(data, '{createdBy}', to_jsonb(heir)), updated_at = now() where id = g.id;
      n_transferred := n_transferred + 1;
    end if;
    heir := null;
  end loop;

  -- Sorti de tous les groupes.
  update public.groups set data = jsonb_set(data, '{members}', (data -> 'members') - me), updated_at = now()
   where coalesce(data -> 'members', '{}'::jsonb) ? me;

  -- Tables de poker en ligne : cartes, journal et pseudo.
  delete from public.poker_holes where uid = p_uid;
  update public.poker_tables set state = jsonb_set(state, '{log}', '[]'::jsonb), updated_at = now()
   where group_id = any(gids) and state ->> 'status' is distinct from 'playing' and state ? 'log';
  if pseudo is not null then
    update public.poker_tables
       set state = replace(state::text, '"name": ' || to_jsonb(pseudo)::text, '"name": "Ancien joueur"')::jsonb
     where group_id = any(gids) and state ->> 'status' is distinct from 'playing' and state::text like '%' || me || '%';
  end if;

  -- Fiche joueur : anonymisée s'il a joué des soirées qui restent (les comptes des autres restent justes), sinon effacée.
  if exists (select 1 from public.games where coalesce(data -> 'seats', '{}'::jsonb) ? me) then
    update public.players set data = jsonb_build_object('name', 'Ancien joueur', 'userId', null, 'joinedAt', data -> 'joinedAt'), updated_at = now() where id = me;
  else
    delete from public.players where id = me;
  end if;

  update public.feedback set user_id = null, email = null where user_id = p_uid;
  delete from public.push_log where user_id = p_uid;
  delete from public.push_subs where user_id = p_uid;
  delete from public.pay_methods where user_id = p_uid;
  return jsonb_build_object('transferred', n_transferred, 'deleted', n_deleted);
end $function$;
revoke all on function public.kicker_delete_account(uuid) from public, anon, authenticated;
grant execute on function public.kicker_delete_account(uuid) to service_role;
