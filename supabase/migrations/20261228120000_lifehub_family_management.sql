-- LifeHub family management: additive, compatibility-preserving migration.
-- Legacy role "member" remains the Child role; existing "owner" remains Family Admin.

create table if not exists public.lifehub_family_events (
  id uuid primary key default gen_random_uuid(),
  family_id uuid not null references public.lifehub_families(id) on delete cascade,
  actor_user_id uuid not null references auth.users(id),
  target_user_id uuid references auth.users(id),
  event_type text not null check (event_type in (
    'family_created','member_joined','member_role_changed','member_removed',
    'invite_created','invite_accepted','invite_revoked'
  )),
  details jsonb not null default '{}'::jsonb check (jsonb_typeof(details) = 'object'),
  created_at timestamptz not null default now()
);

create index if not exists lifehub_family_events_family_created_idx
  on public.lifehub_family_events(family_id, created_at desc);

alter table public.lifehub_family_events enable row level security;

create or replace function private.lifehub_is_family_manager(p_family_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $function$
  select auth.uid() is not null and exists (
    select 1
    from public.lifehub_family_members m
    where m.family_id = p_family_id
      and m.user_id = auth.uid()
      and m.role in ('owner','parent')
  );
$function$;

create or replace function private.lifehub_is_family_owner(p_family_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $function$
  select auth.uid() is not null and exists (
    select 1
    from public.lifehub_family_members m
    where m.family_id = p_family_id
      and m.user_id = auth.uid()
      and m.role = 'owner'
  );
$function$;

drop policy if exists lifehub_family_events_manager_read on public.lifehub_family_events;
create policy lifehub_family_events_manager_read
  on public.lifehub_family_events
  for select to authenticated
  using (private.lifehub_is_family_manager(family_id));

grant usage on schema private to authenticated;
revoke all on function private.lifehub_is_family_manager(uuid) from public, anon;
revoke all on function private.lifehub_is_family_owner(uuid) from public, anon;
grant execute on function private.lifehub_is_family_manager(uuid) to authenticated;
grant execute on function private.lifehub_is_family_owner(uuid) to authenticated;

-- Harden existing row-policy helpers against search_path injection.
alter function private.lifehub_can_send_family_message(uuid, text) set search_path = '';
alter function private.lifehub_can_view_family_profile(uuid) set search_path = '';
alter function private.lifehub_is_family_member(uuid) set search_path = '';
alter function public.lifehub_is_admin() set search_path = '';
alter function public.lifehub_guard_message_update() set search_path = '';

create or replace function public.lifehub_create_family(p_name text default 'My Family')
returns jsonb
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_user_id uuid := auth.uid();
  v_name text := nullif(pg_catalog.btrim(coalesce(p_name, '')), '');
  v_family_id uuid;
begin
  if v_user_id is null then raise exception 'Sign in before creating a family'; end if;
  if v_name is null or pg_catalog.char_length(v_name) < 2 or pg_catalog.char_length(v_name) > 60 then
    raise exception 'Family name must be between 2 and 60 characters';
  end if;
  if exists (select 1 from public.lifehub_family_members m where m.user_id = v_user_id) then
    raise exception 'This account already belongs to a family';
  end if;
  if not exists (select 1 from public.lifehub_profiles p where p.id = v_user_id) then
    raise exception 'Finish setting up your LifeHub profile first';
  end if;

  insert into public.lifehub_families(name, created_by)
  values (v_name, v_user_id)
  returning id into v_family_id;

  insert into public.lifehub_family_members(family_id, user_id, role)
  values (v_family_id, v_user_id, 'owner');

  insert into public.lifehub_family_events(family_id, actor_user_id, event_type, details)
  values (v_family_id, v_user_id, 'family_created', pg_catalog.jsonb_build_object('family_name', v_name));

  return pg_catalog.jsonb_build_object('family_id', v_family_id, 'family_name', v_name, 'role', 'owner');
end;
$function$;

create or replace function public.lifehub_change_member_role(
  p_target_user_id uuid,
  p_role text
)
returns boolean
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_user_id uuid := auth.uid();
  v_family_id uuid;
  v_old_role text;
begin
  if v_user_id is null then raise exception 'Sign in first'; end if;
  if p_role not in ('parent','member') then raise exception 'Choose Parent or Child'; end if;

  select m.family_id into v_family_id
  from public.lifehub_family_members m
  where m.user_id = v_user_id and m.role = 'owner'
  limit 1;
  if v_family_id is null then raise exception 'Only the Family Admin can change member roles'; end if;
  if p_target_user_id is null or p_target_user_id = v_user_id then
    raise exception 'The Family Admin role cannot be changed here';
  end if;

  select m.role into v_old_role
  from public.lifehub_family_members m
  where m.family_id = v_family_id and m.user_id = p_target_user_id
  for update;
  if not found then raise exception 'That user is not in your family'; end if;
  if v_old_role = 'owner' then raise exception 'The Family Admin cannot be changed or removed'; end if;
  if v_old_role = p_role then return true; end if;

  update public.lifehub_family_members
  set role = p_role
  where family_id = v_family_id and user_id = p_target_user_id;

  insert into public.lifehub_family_events(family_id, actor_user_id, target_user_id, event_type, details)
  values (
    v_family_id, v_user_id, p_target_user_id, 'member_role_changed',
    pg_catalog.jsonb_build_object('old_role', v_old_role, 'new_role', p_role)
  );
  return true;
end;
$function$;

create or replace function public.lifehub_remove_member(p_target_user_id uuid)
returns boolean
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_user_id uuid := auth.uid();
  v_family_id uuid;
  v_old_role text;
begin
  if v_user_id is null then raise exception 'Sign in first'; end if;

  select m.family_id into v_family_id
  from public.lifehub_family_members m
  where m.user_id = v_user_id and m.role = 'owner'
  limit 1;
  if v_family_id is null then raise exception 'Only the Family Admin can remove members'; end if;
  if p_target_user_id is null or p_target_user_id = v_user_id then
    raise exception 'The Family Admin cannot remove themselves';
  end if;

  select m.role into v_old_role
  from public.lifehub_family_members m
  where m.family_id = v_family_id and m.user_id = p_target_user_id
  for update;
  if not found then raise exception 'That user is not in your family'; end if;
  if v_old_role = 'owner' then raise exception 'The Family Admin cannot be removed'; end if;

  delete from public.lifehub_family_members
  where family_id = v_family_id and user_id = p_target_user_id;

  insert into public.lifehub_family_events(family_id, actor_user_id, target_user_id, event_type, details)
  values (
    v_family_id, v_user_id, p_target_user_id, 'member_removed',
    pg_catalog.jsonb_build_object('previous_role', v_old_role)
  );
  return true;
end;
$function$;

create or replace function public.lifehub_create_invite(
  p_email text default null,
  p_role text default 'member'
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_user_id uuid := auth.uid();
  v_family_id uuid;
  v_actor_role text;
  v_code text;
  v_invite_id uuid;
  v_expires_at timestamptz;
  v_email text := nullif(pg_catalog.lower(pg_catalog.btrim(coalesce(p_email,''))), '');
  v_family_name text;
begin
  if v_user_id is null then raise exception 'Sign in before creating an invite'; end if;
  if p_role not in ('parent','member') then raise exception 'Choose Parent or Child'; end if;
  if v_email is not null and (
    pg_catalog.char_length(v_email) > 320 or
    v_email !~ '^[^[:space:]@]+@[^[:space:]@]+[.][^[:space:]@]+$'
  ) then raise exception 'Enter a valid email address'; end if;

  select m.family_id, m.role into v_family_id, v_actor_role
  from public.lifehub_family_members m
  where m.user_id = v_user_id and m.role in ('owner','parent')
  limit 1;
  if v_family_id is null then raise exception 'Family Admin or Parent access required'; end if;
  if p_role = 'parent' and v_actor_role <> 'owner' then
    raise exception 'Only the Family Admin can invite another Parent';
  end if;

  -- 24 hexadecimal characters = 96 bits of entropy. Existing 16-character
  -- invite codes remain accepted by lifehub_accept_invite for compatibility.
  v_code := pg_catalog.upper(pg_catalog.substr(pg_catalog.encode(extensions.gen_random_bytes(12), 'hex'), 1, 24));
  v_expires_at := pg_catalog.now() + interval '7 days';

  insert into public.lifehub_family_invites(
    family_id, created_by, invite_code_hash, invited_email, role, expires_at
  ) values (
    v_family_id, v_user_id,
    pg_catalog.encode(pg_catalog.sha256(pg_catalog.convert_to(v_code, 'UTF8')), 'hex'),
    v_email, p_role, v_expires_at
  ) returning id into v_invite_id;

  select f.name into v_family_name
  from public.lifehub_families f where f.id = v_family_id;

  insert into public.lifehub_family_events(family_id, actor_user_id, event_type, details)
  values (
    v_family_id, v_user_id, 'invite_created',
    pg_catalog.jsonb_build_object('role', p_role, 'email_bound', v_email is not null)
  );

  return pg_catalog.jsonb_build_object(
    'invite_id', v_invite_id,
    'invite_code', v_code,
    'role', p_role,
    'family_name', v_family_name,
    'expires_at', v_expires_at
  );
end;
$function$;

create or replace function public.lifehub_accept_invite(p_code text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_user_id uuid := auth.uid();
  v_code text := pg_catalog.upper(pg_catalog.regexp_replace(coalesce(p_code,''), '[^A-Za-z0-9]', '', 'g'));
  v_hash text;
  v_invite public.lifehub_family_invites%rowtype;
  v_email text := pg_catalog.lower(coalesce(auth.jwt()->>'email',''));
  v_profile_name text;
  v_family_name text;
begin
  if v_user_id is null then raise exception 'Sign in before joining a family'; end if;
  if pg_catalog.char_length(v_code) not in (16,24) then raise exception 'Enter a valid invite code'; end if;
  if exists (select 1 from public.lifehub_family_members m where m.user_id = v_user_id) then
    raise exception 'This account already belongs to a family';
  end if;

  v_hash := pg_catalog.encode(pg_catalog.sha256(pg_catalog.convert_to(v_code, 'UTF8')), 'hex');
  select * into v_invite
  from public.lifehub_family_invites i
  where i.invite_code_hash = v_hash
  for update;

  if not found then raise exception 'Invite code not found'; end if;
  if v_invite.accepted_at is not null then raise exception 'This invite has already been used'; end if;
  if v_invite.revoked_at is not null then raise exception 'This invite was cancelled'; end if;
  if v_invite.expires_at <= pg_catalog.now() then raise exception 'This invite has expired'; end if;
  if v_invite.invited_email is not null and pg_catalog.lower(v_invite.invited_email) <> v_email then
    raise exception 'This invite was created for a different email address';
  end if;

  select p.display_name into v_profile_name
  from public.lifehub_profiles p where p.id = v_user_id;
  if v_profile_name is null then raise exception 'Finish setting up your LifeHub profile first'; end if;

  insert into public.lifehub_family_members(family_id, user_id, role)
  values (v_invite.family_id, v_user_id, v_invite.role);

  update public.lifehub_family_invites
  set accepted_by = v_user_id, accepted_at = pg_catalog.now()
  where id = v_invite.id;

  select f.name into v_family_name
  from public.lifehub_families f where f.id = v_invite.family_id;

  insert into public.lifehub_family_events(family_id, actor_user_id, target_user_id, event_type, details)
  values (
    v_invite.family_id, v_user_id, v_user_id, 'invite_accepted',
    pg_catalog.jsonb_build_object('role', v_invite.role)
  );

  return pg_catalog.jsonb_build_object(
    'family_id', v_invite.family_id,
    'family_name', v_family_name,
    'role', v_invite.role
  );
end;
$function$;

create or replace function public.lifehub_revoke_invite(p_invite_id uuid)
returns boolean
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_user_id uuid := auth.uid();
  v_invite public.lifehub_family_invites%rowtype;
  v_actor_role text;
begin
  if v_user_id is null then raise exception 'Sign in first'; end if;

  select * into v_invite
  from public.lifehub_family_invites i
  where i.id = p_invite_id and i.accepted_at is null and i.revoked_at is null
  for update;
  if not found then raise exception 'Active invite not found'; end if;

  select m.role into v_actor_role
  from public.lifehub_family_members m
  where m.family_id = v_invite.family_id and m.user_id = v_user_id;

  if v_actor_role = 'owner' then
    null;
  elsif v_actor_role = 'parent'
        and v_invite.created_by = v_user_id
        and v_invite.role = 'member' then
    null;
  else
    raise exception 'You cannot revoke this invite';
  end if;

  update public.lifehub_family_invites
  set revoked_by = v_user_id, revoked_at = pg_catalog.now()
  where id = p_invite_id;

  insert into public.lifehub_family_events(family_id, actor_user_id, event_type, details)
  values (
    v_invite.family_id, v_user_id, 'invite_revoked',
    pg_catalog.jsonb_build_object('role', v_invite.role)
  );
  return true;
end;
$function$;

-- Keep RPC execution authenticated-only; no direct table writes are exposed.
revoke all on function public.lifehub_create_family(text) from public, anon;
revoke all on function public.lifehub_change_member_role(uuid,text) from public, anon;
revoke all on function public.lifehub_remove_member(uuid) from public, anon;
revoke all on function public.lifehub_create_invite(text,text) from public, anon;
revoke all on function public.lifehub_accept_invite(text) from public, anon;
revoke all on function public.lifehub_revoke_invite(uuid) from public, anon;
grant execute on function public.lifehub_create_family(text) to authenticated;
grant execute on function public.lifehub_change_member_role(uuid,text) to authenticated;
grant execute on function public.lifehub_remove_member(uuid) to authenticated;
grant execute on function public.lifehub_create_invite(text,text) to authenticated;
grant execute on function public.lifehub_accept_invite(text) to authenticated;
grant execute on function public.lifehub_revoke_invite(uuid) to authenticated;
