-- Clicker Legends expansion schema.
-- This migration has already been applied to the connected Supabase project.

alter table public.player_game_state
  add column if not exists gems numeric not null default 0 check (gems >= 0),
  add column if not exists power_level integer not null default 1 check (power_level >= 1),
  add column if not exists speed_level integer not null default 0 check (speed_level >= 0),
  add column if not exists world_index integer not null default 0 check (world_index between 0 and 3),
  add column if not exists skin_index integer not null default 0 check (skin_index between 0 and 255),
  add column if not exists egg_count integer not null default 0 check (egg_count >= 0),
  add column if not exists quest_state jsonb not null default '{}'::jsonb,
  add column if not exists daily_reward_at timestamptz,
  add column if not exists daily_streak integer not null default 0 check (daily_streak >= 0),
  add column if not exists save_revision bigint not null default 0 check (save_revision >= 0);

create table if not exists public.player_pets (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  pet_key text not null check (char_length(pet_key) between 2 and 64),
  display_name text not null check (char_length(display_name) between 2 and 64),
  rarity text not null check (rarity in ('common','rare','epic','legendary','mythic')),
  coin_multiplier numeric not null default 1 check (coin_multiplier between 1 and 10),
  equipped boolean not null default false,
  obtained_at timestamptz not null default now(),
  metadata jsonb not null default '{}'::jsonb
);
create index if not exists player_pets_user_idx on public.player_pets(user_id, obtained_at desc);

create table if not exists public.player_inventory (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  item_key text not null check (char_length(item_key) between 2 and 80),
  quantity integer not null default 1 check (quantity between 0 and 1000000),
  metadata jsonb not null default '{}'::jsonb,
  updated_at timestamptz not null default now(),
  unique(user_id, item_key)
);
create index if not exists player_inventory_user_idx on public.player_inventory(user_id);

create table if not exists public.trade_offers (
  id uuid primary key default gen_random_uuid(),
  sender_user_id uuid not null references auth.users(id) on delete cascade,
  recipient_user_id uuid not null references auth.users(id) on delete cascade,
  status text not null default 'pending' check (status in ('pending','accepted','declined','cancelled','expired')),
  offered_items jsonb not null default '[]'::jsonb,
  requested_items jsonb not null default '[]'::jsonb,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  expires_at timestamptz not null default (now() + interval '24 hours'),
  check (sender_user_id <> recipient_user_id),
  check (jsonb_typeof(offered_items) = 'array'),
  check (jsonb_typeof(requested_items) = 'array')
);
create index if not exists trade_offers_sender_idx on public.trade_offers(sender_user_id, created_at desc);
create index if not exists trade_offers_recipient_idx on public.trade_offers(recipient_user_id, status, created_at desc);

create table if not exists public.player_reports (
  id uuid primary key default gen_random_uuid(),
  reporter_user_id uuid not null references auth.users(id) on delete cascade,
  target_user_id uuid not null references auth.users(id) on delete cascade,
  category text not null check (category in ('cheating','harassment','inappropriate_name','spam','exploiting','other')),
  description text not null check (char_length(description) between 5 and 1500),
  status text not null default 'open' check (status in ('open','reviewing','resolved','dismissed')),
  reviewer_user_id uuid references auth.users(id) on delete set null,
  resolution_note text not null default '' check (char_length(resolution_note) <= 1000),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (reporter_user_id <> target_user_id)
);
create index if not exists player_reports_status_idx on public.player_reports(status, created_at desc);
create index if not exists player_reports_target_idx on public.player_reports(target_user_id, created_at desc);

create table if not exists public.player_sanctions (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  action text not null check (action in ('warn','mute','unmute','kick','temp_ban','perma_ban','unban')),
  reason text not null default '' check (char_length(reason) <= 500),
  issued_by uuid not null references auth.users(id),
  issued_at timestamptz not null default now(),
  expires_at timestamptz,
  active boolean not null default true,
  revoked_by uuid references auth.users(id),
  revoked_at timestamptz,
  metadata jsonb not null default '{}'::jsonb,
  check (action <> 'temp_ban' or expires_at is not null)
);
create index if not exists player_sanctions_user_active_idx on public.player_sanctions(user_id, active, issued_at desc);

create table if not exists public.game_announcements (
  id uuid primary key default gen_random_uuid(),
  title text not null check (char_length(title) between 3 and 100),
  body text not null check (char_length(body) between 1 and 3000),
  audience text not null default 'all' check (audience in ('all','online')),
  published boolean not null default false,
  starts_at timestamptz not null default now(),
  ends_at timestamptz,
  created_by uuid not null references auth.users(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index if not exists game_announcements_active_idx on public.game_announcements(published, starts_at, ends_at);

create table if not exists public.admin_audit_log (
  id uuid primary key default gen_random_uuid(),
  actor_user_id uuid not null references auth.users(id),
  action text not null check (char_length(action) between 2 and 100),
  target_user_id uuid references auth.users(id) on delete set null,
  details jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);
create index if not exists admin_audit_log_created_idx on public.admin_audit_log(created_at desc);
create index if not exists admin_audit_log_actor_idx on public.admin_audit_log(actor_user_id, created_at desc);

create table if not exists public.server_settings (
  setting_key text primary key check (char_length(setting_key) between 2 and 80),
  setting_value jsonb not null default '{}'::jsonb,
  updated_by uuid references auth.users(id),
  updated_at timestamptz not null default now()
);

create table if not exists public.server_heartbeats (
  server_id text primary key check (char_length(server_id) between 2 and 80),
  status text not null default 'online' check (status in ('online','degraded','offline','maintenance')),
  players_online integer not null default 0 check (players_online >= 0),
  rooms_active integer not null default 0 check (rooms_active >= 0),
  cpu_percent numeric check (cpu_percent is null or cpu_percent between 0 and 100),
  memory_bytes bigint check (memory_bytes is null or memory_bytes >= 0),
  latency_ms integer check (latency_ms is null or latency_ms >= 0),
  updated_at timestamptz not null default now()
);

alter table public.player_pets enable row level security;
alter table public.player_inventory enable row level security;
alter table public.trade_offers enable row level security;
alter table public.player_reports enable row level security;
alter table public.player_sanctions enable row level security;
alter table public.game_announcements enable row level security;
alter table public.admin_audit_log enable row level security;
alter table public.server_settings enable row level security;
alter table public.server_heartbeats enable row level security;

drop policy if exists player_pets_read_own on public.player_pets;
create policy player_pets_read_own on public.player_pets for select to authenticated
using ((select auth.uid()) = user_id);

drop policy if exists player_inventory_read_own on public.player_inventory;
create policy player_inventory_read_own on public.player_inventory for select to authenticated
using ((select auth.uid()) = user_id);

drop policy if exists trade_offers_read_participant on public.trade_offers;
create policy trade_offers_read_participant on public.trade_offers for select to authenticated
using ((select auth.uid()) = sender_user_id or (select auth.uid()) = recipient_user_id);

drop policy if exists player_reports_create_own on public.player_reports;
create policy player_reports_create_own on public.player_reports for insert to authenticated
with check ((select auth.uid()) = reporter_user_id and reporter_user_id <> target_user_id);
drop policy if exists player_reports_read_own on public.player_reports;
create policy player_reports_read_own on public.player_reports for select to authenticated
using ((select auth.uid()) = reporter_user_id);

drop policy if exists player_sanctions_read_own on public.player_sanctions;
create policy player_sanctions_read_own on public.player_sanctions for select to authenticated
using ((select auth.uid()) = user_id);

drop policy if exists game_announcements_read_published on public.game_announcements;
create policy game_announcements_read_published on public.game_announcements for select to authenticated
using (published = true and starts_at <= now() and (ends_at is null or ends_at > now()));

revoke all on public.player_pets, public.player_inventory, public.trade_offers,
  public.player_reports, public.player_sanctions, public.game_announcements,
  public.admin_audit_log, public.server_settings, public.server_heartbeats from anon, authenticated;
grant select on public.player_pets, public.player_inventory, public.trade_offers,
  public.player_reports, public.player_sanctions, public.game_announcements to authenticated;
grant insert (reporter_user_id, target_user_id, category, description) on public.player_reports to authenticated;
grant all on public.player_pets, public.player_inventory, public.trade_offers,
  public.player_reports, public.player_sanctions, public.game_announcements,
  public.admin_audit_log, public.server_settings, public.server_heartbeats to service_role;

-- The existing online API still owns account progression and matchmaking writes.
revoke all on public.player_profiles, public.player_game_state, public.multiplayer_rooms,
  public.room_players, public.leaderboard_entries, public.admin_roles, public.moderation_actions from anon;
revoke insert, delete on public.player_profiles from authenticated;
revoke insert, update, delete on public.player_game_state from authenticated;
revoke insert, update, delete on public.multiplayer_rooms from authenticated;
revoke insert, update, delete on public.room_players from authenticated;
revoke insert, update, delete on public.leaderboard_entries from authenticated;
grant select on public.player_profiles, public.player_game_state, public.multiplayer_rooms,
  public.room_players, public.leaderboard_entries to authenticated;
grant update (username) on public.player_profiles to authenticated;
revoke all on public.admin_roles, public.moderation_actions from authenticated;
