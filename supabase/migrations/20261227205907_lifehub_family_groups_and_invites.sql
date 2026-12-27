-- Secure family groups, invitations and family message membership.
create table if not exists public.lifehub_families (
  id uuid primary key default gen_random_uuid(),
  name text not null default 'My Family' check (char_length(btrim(name)) between 2 and 60),
  created_by uuid not null references auth.users(id) on delete restrict,
  created_at timestamptz not null default now()
);

create table if not exists public.lifehub_family_members (
  family_id uuid not null references public.lifehub_families(id) on delete cascade,
  user_id uuid not null references public.lifehub_profiles(id) on delete cascade,
  role text not null default 'member' check (role in ('owner','parent','member')),
  joined_at timestamptz not null default now(),
  primary key (family_id, user_id),
  unique (user_id)
);

create table if not exists public.lifehub_family_invites (
  id uuid primary key default gen_random_uuid(),
  family_id uuid not null references public.lifehub_families(id) on delete cascade,
  created_by uuid not null references auth.users(id) on delete restrict,
  invite_code_hash text not null unique,
  invited_email text,
  role text not null default 'member' check (role in ('parent','member')),
  created_at timestamptz not null default now(),
  expires_at timestamptz not null default (now() + interval '7 days'),
  accepted_by uuid references auth.users(id) on delete set null,
  accepted_at timestamptz,
  revoked_by uuid references auth.users(id) on delete set null,
  revoked_at timestamptz,
  check (invited_email is null or char_length(invited_email) <= 320)
);

create index if not exists lifehub_family_members_family_idx
  on public.lifehub_family_members(family_id);
create index if not exists lifehub_family_invites_pending_idx
  on public.lifehub_family_invites(family_id, expires_at)
  where accepted_at is null and revoked_at is null;

alter table public.lifehub_families enable row level security;
alter table public.lifehub_family_members enable row level security;
alter table public.lifehub_family_invites enable row level security;

revoke all on public.lifehub_families from anon, authenticated;
revoke all on public.lifehub_family_members from anon, authenticated;
revoke all on public.lifehub_family_invites from anon, authenticated;
grant select on public.lifehub_families, public.lifehub_family_members to authenticated;

create or replace function public.lifehub_is_family_member(p_family_id uuid)
returns boolean language sql stable security definer
set search_path = public, pg_temp
as $$
  select (select auth.uid()) is not null
    and exists (
      select 1 from public.lifehub_family_members m
      where m.family_id = p_family_id and m.user_id = (select auth.uid())
    );
$$;

create or replace function public.lifehub_can_view_family_profile(p_profile_id uuid)
returns boolean language sql stable security definer
set search_path = public, pg_temp
as $$
  select (select auth.uid()) is not null
    and (
      p_profile_id = (select auth.uid())
      or exists (
        select 1
        from public.lifehub_family_members mine
        join public.lifehub_family_members theirs on theirs.family_id = mine.family_id
        where mine.user_id = (select auth.uid())
          and theirs.user_id = p_profile_id
      )
    );
$$;

create or replace function public.lifehub_can_send_family_message(p_recipient_id uuid, p_kind text)
returns boolean language sql stable security definer
set search_path = public, pg_temp
as $$
  select (select auth.uid()) is not null
    and exists (
      select 1
      from public.lifehub_family_members sender
      join public.lifehub_family_members recipient on recipient.family_id = sender.family_id
      where sender.user_id = (select auth.uid())
        and recipient.user_id = p_recipient_id
        and (
          (sender.role in ('owner','parent') and p_kind in ('request','announcement'))
          or (sender.role = 'member' and p_kind = 'request' and recipient.role in ('owner','parent'))
        )
    );
$$;

create policy lifehub_families_read_members
  on public.lifehub_families for select to authenticated
  using (public.lifehub_is_family_member(id));
create policy lifehub_family_members_read_same_family
  on public.lifehub_family_members for select to authenticated
  using (public.lifehub_is_family_member(family_id));

drop policy if exists lifehub_profiles_read_family_members on public.lifehub_profiles;
create policy lifehub_profiles_read_family_members
  on public.lifehub_profiles for select to authenticated
  using (public.lifehub_can_view_family_profile(id));

drop policy if exists lifehub_messages_insert_admin on public.lifehub_messages;
create policy lifehub_messages_insert_family_members
  on public.lifehub_messages for insert to authenticated
  with check (
    sender_id = (select auth.uid())
    and public.lifehub_can_send_family_message(recipient_id, kind)
  );

revoke all on function public.lifehub_is_family_member(uuid) from public, anon;
revoke all on function public.lifehub_can_view_family_profile(uuid) from public, anon;
revoke all on function public.lifehub_can_send_family_message(uuid, text) from public, anon;
grant execute on function public.lifehub_is_family_member(uuid) to authenticated;
grant execute on function public.lifehub_can_view_family_profile(uuid) to authenticated;
grant execute on function public.lifehub_can_send_family_message(uuid, text) to authenticated;

create or replace function public.lifehub_create_invite(p_email text default null, p_role text default 'member')
returns jsonb language plpgsql security definer
set search_path = public, pg_temp
as $$
declare
  v_user_id uuid := auth.uid();
  v_family_id uuid;
  v_role text;
  v_code text;
  v_invite_id uuid;
  v_expires_at timestamptz;
  v_email text := nullif(lower(btrim(coalesce(p_email,''))), '');
  v_family_name text;
begin
  if v_user_id is null then raise exception 'Sign in before creating an invite'; end if;
  if p_role not in ('parent','member') then raise exception 'Choose Parent or Member'; end if;
  if v_email is not null and (char_length(v_email) > 320 or position('@' in v_email) < 2) then
    raise exception 'Enter a valid email address';
  end if;
  select m.family_id, m.role into v_family_id, v_role
  from public.lifehub_family_members m
  where m.user_id = v_user_id and m.role in ('owner','parent')
  limit 1;
  if v_family_id is null then raise exception 'Only a family owner or parent can invite members'; end if;
  v_code := upper(substr(encode(extensions.gen_random_bytes(12), 'hex'), 1, 16));
  v_expires_at := now() + interval '7 days';
  insert into public.lifehub_family_invites(family_id, created_by, invite_code_hash, invited_email, role, expires_at)
  values (
    v_family_id, v_user_id,
    encode(pg_catalog.sha256(convert_to(v_code, 'UTF8')), 'hex'),
    v_email, p_role, v_expires_at
  ) returning id into v_invite_id;
  select f.name into v_family_name from public.lifehub_families f where f.id = v_family_id;
  return jsonb_build_object('invite_id',v_invite_id,'invite_code',v_code,'role',p_role,'family_name',v_family_name,'expires_at',v_expires_at);
end;
$$;

create or replace function public.lifehub_accept_invite(p_code text)
returns jsonb language plpgsql security definer
set search_path = public, pg_temp
as $$
declare
  v_user_id uuid := auth.uid();
  v_code text := upper(regexp_replace(coalesce(p_code,''), '[^A-Za-z0-9]', '', 'g'));
  v_hash text;
  v_invite public.lifehub_family_invites%rowtype;
  v_email text := lower(coalesce(auth.jwt()->>'email',''));
  v_family_name text;
begin
  if v_user_id is null then raise exception 'Sign in before joining a family'; end if;
  if char_length(v_code) <> 16 then raise exception 'Enter the 16-character invite code'; end if;
  if exists (select 1 from public.lifehub_family_members m where m.user_id = v_user_id) then
    raise exception 'This account already belongs to a family';
  end if;
  v_hash := encode(pg_catalog.sha256(convert_to(v_code, 'UTF8')), 'hex');
  select * into v_invite from public.lifehub_family_invites i where i.invite_code_hash = v_hash for update;
  if not found then raise exception 'Invite code not found'; end if;
  if v_invite.accepted_at is not null then raise exception 'This invite has already been used'; end if;
  if v_invite.revoked_at is not null then raise exception 'This invite was cancelled'; end if;
  if v_invite.expires_at <= now() then raise exception 'This invite has expired'; end if;
  if v_invite.invited_email is not null and v_invite.invited_email <> v_email then
    raise exception 'This invite was created for a different email address';
  end if;
  if not exists (select 1 from public.lifehub_profiles p where p.id = v_user_id) then
    raise exception 'Finish setting up your LifeHub profile first';
  end if;
  insert into public.lifehub_family_members(family_id, user_id, role)
  values (v_invite.family_id, v_user_id, v_invite.role);
  update public.lifehub_family_invites set accepted_by=v_user_id, accepted_at=now() where id=v_invite.id;
  select f.name into v_family_name from public.lifehub_families f where f.id=v_invite.family_id;
  return jsonb_build_object('family_id',v_invite.family_id,'family_name',v_family_name,'role',v_invite.role);
end;
$$;

create or replace function public.lifehub_list_invites()
returns table(invite_id uuid, invited_email text, role text, created_at timestamptz, expires_at timestamptz)
language plpgsql security definer
set search_path = public, pg_temp
as $$
declare v_user_id uuid := auth.uid(); v_family_id uuid;
begin
  if v_user_id is null then raise exception 'Sign in first'; end if;
  select m.family_id into v_family_id from public.lifehub_family_members m
  where m.user_id=v_user_id and m.role in ('owner','parent') limit 1;
  if v_family_id is null then raise exception 'Family owner or parent access required'; end if;
  return query select i.id,i.invited_email,i.role,i.created_at,i.expires_at
    from public.lifehub_family_invites i
    where i.family_id=v_family_id and i.accepted_at is null and i.revoked_at is null and i.expires_at>now()
    order by i.created_at desc limit 20;
end;
$$;

create or replace function public.lifehub_revoke_invite(p_invite_id uuid)
returns boolean language plpgsql security definer
set search_path = public, pg_temp
as $$
declare v_user_id uuid := auth.uid(); v_family_id uuid;
begin
  if v_user_id is null then raise exception 'Sign in first'; end if;
  select i.family_id into v_family_id from public.lifehub_family_invites i
  where i.id=p_invite_id and i.accepted_at is null and i.revoked_at is null for update;
  if v_family_id is null then raise exception 'Active invite not found'; end if;
  if not exists (select 1 from public.lifehub_family_members m
    where m.family_id=v_family_id and m.user_id=v_user_id and m.role in ('owner','parent')) then
    raise exception 'Family owner or parent access required';
  end if;
  update public.lifehub_family_invites set revoked_by=v_user_id,revoked_at=now() where id=p_invite_id;
  return true;
end;
$$;

revoke all on function public.lifehub_create_invite(text,text) from public, anon;
revoke all on function public.lifehub_accept_invite(text) from public, anon;
revoke all on function public.lifehub_list_invites() from public, anon;
revoke all on function public.lifehub_revoke_invite(uuid) from public, anon;
grant execute on function public.lifehub_create_invite(text,text) to authenticated;
grant execute on function public.lifehub_accept_invite(text) to authenticated;
grant execute on function public.lifehub_list_invites() to authenticated;
grant execute on function public.lifehub_revoke_invite(uuid) to authenticated;

with eligible as (
  select a.user_id from public.lifehub_admins a
  where not exists (select 1 from public.lifehub_family_members m where m.user_id=a.user_id)
),
created as (
  insert into public.lifehub_families(name,created_by)
  select 'My Family',e.user_id from eligible e
  returning id,created_by
)
insert into public.lifehub_family_members(family_id,user_id,role)
select c.id,c.created_by,'owner' from created c;
