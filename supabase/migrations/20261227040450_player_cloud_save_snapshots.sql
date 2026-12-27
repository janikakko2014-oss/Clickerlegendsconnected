create table if not exists public.player_cloud_saves (
  user_id uuid primary key references auth.users(id) on delete cascade,
  payload jsonb not null default '{}'::jsonb,
  client_build text not null default 'unknown' check (char_length(client_build) <= 80),
  revision bigint not null default 1 check (revision >= 1),
  is_unverified_offline_snapshot boolean not null default true,
  updated_at timestamptz not null default now(),
  check (jsonb_typeof(payload) = 'object')
);
alter table public.player_cloud_saves enable row level security;
drop policy if exists player_cloud_saves_read_own on public.player_cloud_saves;
create policy player_cloud_saves_read_own on public.player_cloud_saves for select to authenticated
using ((select auth.uid()) = user_id);
revoke all on public.player_cloud_saves from anon, authenticated;
grant select on public.player_cloud_saves to authenticated;
grant all on public.player_cloud_saves to service_role;
