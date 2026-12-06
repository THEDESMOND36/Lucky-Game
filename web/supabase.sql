-- Run this once in Supabase: SQL Editor -> New query -> paste -> Run
create table public.players (
  id uuid primary key default auth.uid() references auth.users (id) on delete cascade,
  name text not null check (name ~ '^[A-Za-z0-9 _]{3,16}$'),
  avatar int not null default 0 check (avatar between 0 and 7),
  points int not null default 0 check (points between 0 and 1000000),
  snake_best int not null default 0 check (snake_best between 0 and 397),
  guess_best int check (guess_best between 1 and 1000),
  memory_best int check (memory_best between 8 and 1000),
  achievements int not null default 0 check (achievements between 0 and 8)
);

alter table public.players enable row level security;

-- Everyone can read the leaderboard; players can only change their own row
create policy "read leaderboard" on public.players
  for select using (true);
create policy "add own row" on public.players
  for insert to authenticated with check (auth.uid() = id);
create policy "update own row" on public.players
  for update to authenticated using (auth.uid() = id) with check (auth.uid() = id);
create policy "delete own row" on public.players
  for delete to authenticated using (auth.uid() = id);

revoke all on public.players from anon, authenticated;
grant select on public.players to anon, authenticated;
grant insert, update, delete on public.players to authenticated;
