create or replace function public.admin_apply_moderation(
  p_actor_user_id uuid,
  p_target_user_id uuid,
  p_action text,
  p_reason text default '',
  p_duration_seconds integer default null
)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public
as $function$
declare
  v_role text;
  v_action_id uuid;
  v_sanction_id uuid;
  v_expires_at timestamptz;
  v_reason text := left(coalesce(p_reason, ''), 500);
begin
  if p_actor_user_id is null or p_target_user_id is null then
    raise exception 'Actor and target are required';
  end if;
  if p_actor_user_id = p_target_user_id then
    raise exception 'You cannot moderate your own account';
  end if;
  if p_action not in ('warn','mute','unmute','kick','temp_ban','perma_ban','unban') then
    raise exception 'Unsupported moderation action';
  end if;

  select role into v_role
  from public.admin_roles
  where user_id = p_actor_user_id
  for share;

  if v_role is null then
    raise exception 'Admin permission required';
  end if;
  if v_role = 'moderator' and p_action in ('perma_ban','unban') then
    raise exception 'This action requires an admin';
  end if;

  if p_action = 'temp_ban' and (p_duration_seconds is null or p_duration_seconds < 60 or p_duration_seconds > 2592000) then
    raise exception 'Temporary ban duration must be between 60 and 2592000 seconds';
  end if;
  if p_action = 'mute' and p_duration_seconds is not null and (p_duration_seconds < 60 or p_duration_seconds > 2592000) then
    raise exception 'Mute duration must be between 60 and 2592000 seconds';
  end if;

  if p_action = 'unban' then
    update public.player_sanctions
      set active = false, revoked_by = p_actor_user_id, revoked_at = now()
      where user_id = p_target_user_id and active = true and action in ('temp_ban','perma_ban');
  elsif p_action = 'unmute' then
    update public.player_sanctions
      set active = false, revoked_by = p_actor_user_id, revoked_at = now()
      where user_id = p_target_user_id and active = true and action = 'mute';
  else
    if p_action = 'temp_ban' then
      v_expires_at := now() + make_interval(secs => p_duration_seconds);
    elsif p_action = 'mute' and p_duration_seconds is not null then
      v_expires_at := now() + make_interval(secs => p_duration_seconds);
    elsif p_action = 'kick' then
      v_expires_at := now() + interval '2 minutes';
    else
      v_expires_at := null;
    end if;

    if p_action in ('mute','kick','temp_ban','perma_ban') then
      insert into public.player_sanctions(user_id, action, reason, issued_by, expires_at, active, metadata)
      values (
        p_target_user_id, p_action, v_reason, p_actor_user_id, v_expires_at, true,
        jsonb_build_object('source','puppe-admin')
      )
      returning id into v_sanction_id;
    end if;
  end if;

  insert into public.moderation_actions(actor_user_id, target_user_id, action, reason, duration_seconds, metadata)
  values (
    p_actor_user_id, p_target_user_id, p_action, v_reason, p_duration_seconds,
    jsonb_build_object('source','puppe-admin','sanction_id',v_sanction_id)
  )
  returning id into v_action_id;

  insert into public.admin_audit_log(actor_user_id, action, target_user_id, details)
  values (
    p_actor_user_id, 'moderation.' || p_action, p_target_user_id,
    jsonb_build_object('reason',v_reason,'duration_seconds',p_duration_seconds,'moderation_action_id',v_action_id,'sanction_id',v_sanction_id)
  );

  return jsonb_build_object('ok',true,'action_id',v_action_id,'sanction_id',v_sanction_id,'action',p_action,'enforcement','server_session_check_required');
end;
$function$;

revoke all on function public.admin_apply_moderation(uuid, uuid, text, text, integer) from public, anon, authenticated;
grant execute on function public.admin_apply_moderation(uuid, uuid, text, text, integer) to service_role;
