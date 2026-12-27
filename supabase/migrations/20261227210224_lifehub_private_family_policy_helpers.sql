-- Keep RLS helpers in a non-exposed schema; only invite RPCs are public.
create schema if not exists private;
revoke all on schema private from public, anon;
grant usage on schema private to authenticated;

create or replace function private.lifehub_is_family_member(p_family_id uuid)
returns boolean language sql stable security definer
set search_path = public, pg_temp
as $$
  select (select auth.uid()) is not null
    and exists (select 1 from public.lifehub_family_members m
      where m.family_id=p_family_id and m.user_id=(select auth.uid()));
$$;

create or replace function private.lifehub_can_view_family_profile(p_profile_id uuid)
returns boolean language sql stable security definer
set search_path = public, pg_temp
as $$
  select (select auth.uid()) is not null and (
    p_profile_id=(select auth.uid()) or exists (
      select 1 from public.lifehub_family_members mine
      join public.lifehub_family_members theirs on theirs.family_id=mine.family_id
      where mine.user_id=(select auth.uid()) and theirs.user_id=p_profile_id
    )
  );
$$;

create or replace function private.lifehub_can_send_family_message(p_recipient_id uuid,p_kind text)
returns boolean language sql stable security definer
set search_path = public, pg_temp
as $$
  select (select auth.uid()) is not null and exists (
    select 1 from public.lifehub_family_members sender
    join public.lifehub_family_members recipient on recipient.family_id=sender.family_id
    where sender.user_id=(select auth.uid()) and recipient.user_id=p_recipient_id
      and ((sender.role in ('owner','parent') and p_kind in ('request','announcement'))
        or (sender.role='member' and p_kind='request' and recipient.role in ('owner','parent')))
  );
$$;

revoke all on function private.lifehub_is_family_member(uuid) from public, anon;
revoke all on function private.lifehub_can_view_family_profile(uuid) from public, anon;
revoke all on function private.lifehub_can_send_family_message(uuid,text) from public, anon;
grant execute on function private.lifehub_is_family_member(uuid) to authenticated;
grant execute on function private.lifehub_can_view_family_profile(uuid) to authenticated;
grant execute on function private.lifehub_can_send_family_message(uuid,text) to authenticated;

drop policy if exists lifehub_families_read_members on public.lifehub_families;
create policy lifehub_families_read_members on public.lifehub_families for select to authenticated
  using (private.lifehub_is_family_member(id));
drop policy if exists lifehub_family_members_read_same_family on public.lifehub_family_members;
create policy lifehub_family_members_read_same_family on public.lifehub_family_members for select to authenticated
  using (private.lifehub_is_family_member(family_id));

drop policy if exists lifehub_profiles_read_family_members on public.lifehub_profiles;
drop policy if exists lifehub_profiles_read on public.lifehub_profiles;
create policy lifehub_profiles_read on public.lifehub_profiles for select to authenticated
  using (id=(select auth.uid()) or (select public.lifehub_is_admin()) or private.lifehub_can_view_family_profile(id));

drop policy if exists lifehub_messages_insert_family_members on public.lifehub_messages;
create policy lifehub_messages_insert_family_members on public.lifehub_messages for insert to authenticated
  with check (sender_id=(select auth.uid()) and private.lifehub_can_send_family_message(recipient_id,kind));

drop function if exists public.lifehub_is_family_member(uuid);
drop function if exists public.lifehub_can_view_family_profile(uuid);
drop function if exists public.lifehub_can_send_family_message(uuid,text);
