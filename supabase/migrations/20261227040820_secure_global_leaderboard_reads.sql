do $$
declare is_base_table boolean;
begin
  select table_type = 'BASE TABLE' into is_base_table
  from information_schema.tables
  where table_schema='public' and table_name='global_leaderboard';

  if coalesce(is_base_table,false) then
    execute 'alter table public.global_leaderboard enable row level security';
    execute 'drop policy if exists global_leaderboard_public_read on public.global_leaderboard';
    execute 'create policy global_leaderboard_public_read on public.global_leaderboard for select to anon, authenticated using (true)';
  end if;
end $$;

revoke all on public.global_leaderboard from anon, authenticated;
grant select on public.global_leaderboard to anon, authenticated;
