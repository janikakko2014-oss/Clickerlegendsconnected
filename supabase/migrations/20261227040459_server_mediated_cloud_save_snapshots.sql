create or replace function public.upsert_player_cloud_save(
  p_user_id uuid,
  p_payload jsonb,
  p_client_build text default 'unknown'
)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public
as $function$
declare v_row public.player_cloud_saves%rowtype;
begin
  if p_user_id is null or p_payload is null or jsonb_typeof(p_payload) <> 'object' then
    raise exception 'Invalid cloud save';
  end if;
  if octet_length(p_payload::text) > 100000 then
    raise exception 'Cloud save is too large';
  end if;
  insert into public.player_cloud_saves(user_id, payload, client_build, revision, is_unverified_offline_snapshot, updated_at)
  values (p_user_id, p_payload, left(coalesce(p_client_build,'unknown'),80), 1, true, now())
  on conflict (user_id) do update
    set payload = excluded.payload,
        client_build = excluded.client_build,
        revision = public.player_cloud_saves.revision + 1,
        is_unverified_offline_snapshot = true,
        updated_at = now()
  returning * into v_row;
  return jsonb_build_object(
    'revision', v_row.revision,
    'updated_at', v_row.updated_at,
    'client_build', v_row.client_build,
    'is_unverified_offline_snapshot', v_row.is_unverified_offline_snapshot
  );
end;
$function$;
revoke all on function public.upsert_player_cloud_save(uuid, jsonb, text) from public, anon, authenticated;
grant execute on function public.upsert_player_cloud_save(uuid, jsonb, text) to service_role;
