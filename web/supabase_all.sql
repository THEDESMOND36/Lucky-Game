-- LUCKY NUMBER ARCADE: complete database setup.
-- For a NEW Supabase project: SQL Editor -> New query -> paste this whole file -> Run.
-- Safe to run again on an existing project: it only adds what is missing.
-- Also turn on Authentication -> Sign In / Providers -> "Allow anonymous sign-ins".

-- ===== 1. Main leaderboard (players) =====
create table if not exists public.players (
  id uuid primary key default auth.uid() references auth.users (id) on delete cascade,
  name text not null check (name ~ '^[A-Za-z0-9 _]{3,16}$'),
  avatar int not null default 0,
  points int not null default 0,
  snake_best int not null default 0,
  guess_best int,
  memory_best int,
  achievements int not null default 0
);
alter table public.players
  add column if not exists brick_best int not null default 0,
  add column if not exists mole_best int not null default 0,
  add column if not exists reaction_best int,
  add column if not exists g2048_best int not null default 0,
  add column if not exists g2048h_best int not null default 0;

-- one named rule for all the limits (older projects may have these under other names)
alter table public.players drop constraint if exists players_avatar_check;
alter table public.players drop constraint if exists players_achievements_check;
alter table public.players drop constraint if exists players_points_check;
alter table public.players drop constraint if exists players_limits;
alter table public.players add constraint players_limits check (
  avatar between 0 and 15 and points between 0 and 1000000 and snake_best between 0 and 1000
  and (guess_best is null or guess_best between 1 and 1000) and (memory_best is null or memory_best between 8 and 1000)
  and brick_best between 0 and 100000 and mole_best between 0 and 1000
  and (reaction_best is null or reaction_best between 1 and 10000)
  and g2048_best between 0 and 1000000 and g2048h_best between 0 and 1000000
  and achievements between 0 and 50);

alter table public.players enable row level security;
drop policy if exists "read leaderboard" on public.players;
drop policy if exists "add own row" on public.players;
drop policy if exists "update own row" on public.players;
drop policy if exists "delete own row" on public.players;
create policy "read leaderboard" on public.players for select using (true);
create policy "add own row" on public.players for insert to authenticated with check (auth.uid() = id);
create policy "update own row" on public.players for update to authenticated using (auth.uid() = id) with check (auth.uid() = id);
create policy "delete own row" on public.players for delete to authenticated using (auth.uid() = id);
revoke all on public.players from anon, authenticated;
grant select on public.players to anon, authenticated;
grant insert, update, delete on public.players to authenticated;


-- ===== 2. Online Tic-Tac-Toe (separate rating) =====
-- ONLINE TIC-TAC-TOE. Run once in Supabase: SQL Editor -> New query -> paste -> Run.
-- Separate from the main leaderboard. The database itself checks every move and records every result,
-- so players cannot send fake wins.

create table if not exists public.ttt_stats (
  id uuid primary key references auth.users (id) on delete cascade,
  name text not null check (name ~ '^[A-Za-z0-9 _]{3,16}$'),
  avatar int not null default 0 check (avatar between 0 and 15),
  rating int not null default 1000 check (rating >= 0),
  wins int not null default 0,
  losses int not null default 0,
  draws int not null default 0,
  updated_at timestamptz not null default now()
);

create table if not exists public.ttt_games (
  id uuid primary key default gen_random_uuid(),
  x_id uuid not null references auth.users (id) on delete cascade,
  o_id uuid references auth.users (id) on delete cascade,
  x_name text not null, x_avatar int not null default 0,
  o_name text, o_avatar int,
  x_moves int[] not null default '{}',
  o_moves int[] not null default '{}',
  turn text not null default 'X' check (turn in ('X', 'O')),
  status text not null default 'waiting' check (status in ('waiting', 'playing', 'finished', 'abandoned')),
  winner text check (winner in ('X', 'O', 'draw')),
  reason text,
  rated boolean not null default true,
  move_count int not null default 0,
  created_at timestamptz not null default now(),
  last_move_at timestamptz not null default now(),
  check (x_id <> o_id)
);
create index if not exists ttt_games_lookup on public.ttt_games (status, created_at);

alter table public.ttt_stats enable row level security;
alter table public.ttt_games enable row level security;

drop policy if exists "read ttt ranking" on public.ttt_stats;
create policy "read ttt ranking" on public.ttt_stats for select using (true);
drop policy if exists "read own ttt games" on public.ttt_games;
create policy "read own ttt games" on public.ttt_games for select to authenticated
  using (auth.uid() = x_id or auth.uid() = o_id);

-- Players can only READ. All writing happens inside the functions below.
revoke all on public.ttt_stats from anon, authenticated;
revoke all on public.ttt_games from anon, authenticated;
grant select on public.ttt_stats to anon, authenticated;
grant select on public.ttt_games to authenticated;

-- ---------- helpers (not callable from the website) ----------
create or replace function public._ttt_win(p_marks int[]) returns boolean
language sql immutable as $$
  select exists (
    select 1 from (values (array[0,1,2]), (array[3,4,5]), (array[6,7,8]), (array[0,3,6]),
                          (array[1,4,7]), (array[2,5,8]), (array[0,4,8]), (array[2,4,6])) l(a)
    where l.a <@ p_marks);
$$;

create or replace function public._ttt_finish(p_id uuid, p_winner text, p_reason text) returns void
language plpgsql security definer set search_path = public as $$
declare g public.ttt_games; recent int; win_id uuid; lose_id uuid;
begin
  update public.ttt_games set status = 'finished', winner = p_winner, reason = p_reason, last_move_at = now()
    where id = p_id and status = 'playing' returning * into g;
  if not found then return; end if;

  -- At most 10 rated games per pair of players per day, so two accounts cannot farm points
  select count(*) into recent from public.ttt_games
    where status = 'finished' and rated and id <> g.id and created_at > now() - interval '24 hours'
      and least(x_id, o_id) = least(g.x_id, g.o_id) and greatest(x_id, o_id) = greatest(g.x_id, g.o_id);
  if recent >= 10 then
    update public.ttt_games set rated = false where id = g.id;
    return;
  end if;

  insert into public.ttt_stats (id, name, avatar) values (g.x_id, g.x_name, g.x_avatar)
    on conflict (id) do update set name = excluded.name, avatar = excluded.avatar;
  insert into public.ttt_stats (id, name, avatar) values (g.o_id, g.o_name, g.o_avatar)
    on conflict (id) do update set name = excluded.name, avatar = excluded.avatar;

  if p_winner = 'draw' then
    update public.ttt_stats set draws = draws + 1, updated_at = now() where id in (g.x_id, g.o_id);
  else
    win_id := case when p_winner = 'X' then g.x_id else g.o_id end;
    lose_id := case when p_winner = 'X' then g.o_id else g.x_id end;
    update public.ttt_stats set wins = wins + 1, rating = rating + 20, updated_at = now() where id = win_id;
    update public.ttt_stats set losses = losses + 1, rating = greatest(0, rating - 10), updated_at = now() where id = lose_id;
  end if;
end $$;

-- ---------- functions the website calls ----------
create or replace function public.ttt_find_game(p_name text, p_avatar int) returns public.ttt_games
language plpgsql security definer set search_path = public as $$
declare uid uuid := auth.uid(); g public.ttt_games; other public.ttt_games; stale record;
begin
  if uid is null then raise exception 'not signed in'; end if;
  if p_name !~ '^[A-Za-z0-9 _]{3,16}$' or p_avatar not between 0 and 15 then raise exception 'invalid profile'; end if;

  -- close my forgotten games: an idle waiting room, or a match where it was my turn too long
  for stale in select id, status, turn from public.ttt_games
      where status in ('waiting', 'playing') and (x_id = uid or o_id = uid)
        and ((status = 'waiting' and created_at < now() - interval '90 seconds')
          or (status = 'playing' and last_move_at < now() - interval '45 seconds')) loop
    if stale.status = 'waiting' then
      update public.ttt_games set status = 'abandoned' where id = stale.id;
    else
      perform public._ttt_finish(stale.id, case when stale.turn = 'X' then 'O' else 'X' end, 'timeout');
    end if;
  end loop;

  select * into g from public.ttt_games
    where status in ('waiting', 'playing') and (x_id = uid or o_id = uid) order by created_at desc limit 1;
  if found then
    if g.status = 'waiting' then
      -- two players may have opened rooms at the same moment: the newer room joins the older one
      select * into other from public.ttt_games
        where status = 'waiting' and o_id is null and x_id <> uid and last_move_at > now() - interval '60 seconds'
          and (created_at, id) < (g.created_at, g.id)
        order by created_at limit 1 for update skip locked;
      if found then
        update public.ttt_games set status = 'abandoned' where id = g.id;
        update public.ttt_games set o_id = uid, o_name = p_name, o_avatar = p_avatar, status = 'playing', last_move_at = now()
          where id = other.id returning * into g;
      end if;
    end if;
    return g;
  end if;

  select * into g from public.ttt_games
    where status = 'waiting' and o_id is null and x_id <> uid and last_move_at > now() - interval '60 seconds'
    order by created_at limit 1 for update skip locked;
  if found then
    update public.ttt_games set o_id = uid, o_name = p_name, o_avatar = p_avatar, status = 'playing', last_move_at = now()
      where id = g.id returning * into g;
    return g;
  end if;

  insert into public.ttt_games (x_id, x_name, x_avatar) values (uid, p_name, p_avatar) returning * into g;
  return g;
end $$;

create or replace function public.ttt_move(p_game uuid, p_cell int) returns public.ttt_games
language plpgsql security definer set search_path = public as $$
declare uid uuid := auth.uid(); g public.ttt_games; mark text; mine int[];
begin
  select * into g from public.ttt_games where id = p_game for update;
  if not found or uid is null or (uid <> g.x_id and uid is distinct from g.o_id) then raise exception 'not your game'; end if;
  if g.status <> 'playing' then return g; end if;
  mark := case when uid = g.x_id then 'X' else 'O' end;
  if g.turn <> mark then raise exception 'not your turn'; end if;
  if p_cell is null or p_cell not between 0 and 8 then raise exception 'bad cell'; end if;
  if p_cell = any (g.x_moves) or p_cell = any (g.o_moves) then raise exception 'cell taken'; end if;

  mine := (case when mark = 'X' then g.x_moves else g.o_moves end) || p_cell;
  if array_length(mine, 1) > 3 then mine := mine[2:4]; end if;   -- the oldest mark vanishes

  update public.ttt_games set
      x_moves = case when mark = 'X' then mine else x_moves end,
      o_moves = case when mark = 'O' then mine else o_moves end,
      turn = case when mark = 'X' then 'O' else 'X' end,
      move_count = move_count + 1, last_move_at = now()
    where id = g.id returning * into g;

  if public._ttt_win(mine) then perform public._ttt_finish(g.id, mark, 'win');
  elsif g.move_count >= 60 then perform public._ttt_finish(g.id, 'draw', 'move limit');
  end if;
  select * into g from public.ttt_games where id = g.id;
  return g;
end $$;

-- the player who is waiting can end a match when the other player has been idle for 45 seconds
create or replace function public.ttt_claim_timeout(p_game uuid) returns public.ttt_games
language plpgsql security definer set search_path = public as $$
declare uid uuid := auth.uid(); g public.ttt_games; mark text;
begin
  select * into g from public.ttt_games where id = p_game for update;
  if not found or uid is null or (uid <> g.x_id and uid is distinct from g.o_id) then raise exception 'not your game'; end if;
  mark := case when uid = g.x_id then 'X' else 'O' end;
  if g.status = 'waiting' and uid = g.x_id and g.created_at < now() - interval '60 seconds' then
    update public.ttt_games set status = 'abandoned' where id = g.id;
  elsif g.status = 'playing' and g.turn <> mark and g.last_move_at < now() - interval '45 seconds' then
    perform public._ttt_finish(g.id, mark, 'timeout');
  end if;
  select * into g from public.ttt_games where id = g.id;
  return g;
end $$;

create or replace function public.ttt_leave(p_game uuid) returns public.ttt_games
language plpgsql security definer set search_path = public as $$
declare uid uuid := auth.uid(); g public.ttt_games;
begin
  select * into g from public.ttt_games where id = p_game for update;
  if not found or uid is null or (uid <> g.x_id and uid is distinct from g.o_id) then raise exception 'not your game'; end if;
  if g.status = 'waiting' then
    update public.ttt_games set status = 'abandoned' where id = g.id;
  elsif g.status = 'playing' then
    perform public._ttt_finish(g.id, case when uid = g.x_id then 'O' else 'X' end, 'left');
  end if;
  select * into g from public.ttt_games where id = g.id;
  return g;
end $$;

revoke all on function public._ttt_win(int[]) from public, anon, authenticated;
revoke all on function public._ttt_finish(uuid, text, text) from public, anon, authenticated;
revoke all on function public.ttt_find_game(text, int) from public, anon;
revoke all on function public.ttt_move(uuid, int) from public, anon;
revoke all on function public.ttt_claim_timeout(uuid) from public, anon;
revoke all on function public.ttt_leave(uuid) from public, anon;
grant execute on function public.ttt_find_game(text, int) to authenticated;
grant execute on function public.ttt_move(uuid, int) to authenticated;
grant execute on function public.ttt_claim_timeout(uuid) to authenticated;
grant execute on function public.ttt_leave(uuid) to authenticated;


-- ===== 3. Weekly tournament =====
-- WEEKLY TOURNAMENT. Run once in Supabase: SQL Editor -> New query -> paste -> Run.
-- A week runs from Monday 00:00 UTC (05:30 in India) to the next Monday.

create table if not exists public.weekly_scores (
  week_start date not null,
  id uuid not null references auth.users (id) on delete cascade,
  name text not null check (name ~ '^[A-Za-z0-9 _]{3,16}$'),
  avatar int not null default 0 check (avatar between 0 and 15),
  points int not null default 0 check (points between 0 and 3000),
  updated_at timestamptz not null default now(),
  primary key (week_start, id)
);
create index if not exists weekly_scores_rank on public.weekly_scores (week_start, points desc);

alter table public.weekly_scores enable row level security;
drop policy if exists "read weekly scores" on public.weekly_scores;
create policy "read weekly scores" on public.weekly_scores for select using (true);
revoke all on public.weekly_scores from anon, authenticated;
grant select on public.weekly_scores to anon, authenticated;

-- Players send their points for the CURRENT week. The week is decided here, not by the browser,
-- and points can only go up and never above 3000.
create or replace function public.weekly_submit(p_name text, p_avatar int, p_points int) returns void
language plpgsql security definer set search_path = public as $$
declare uid uuid := auth.uid();
begin
  if uid is null then raise exception 'not signed in'; end if;
  if p_name !~ '^[A-Za-z0-9 _]{3,16}$' or p_avatar not between 0 and 15 then raise exception 'invalid profile'; end if;
  insert into public.weekly_scores (week_start, id, name, avatar, points)
    values ((now() at time zone 'utc')::date - ((extract(isodow from now() at time zone 'utc')::int) - 1),
            uid, p_name, p_avatar, least(greatest(coalesce(p_points, 0), 0), 3000))
    on conflict (week_start, id) do update set
      name = excluded.name, avatar = excluded.avatar, updated_at = now(),
      points = greatest(public.weekly_scores.points, excluded.points);
end $$;

-- My place in a finished (or current) week
create or replace function public.weekly_rank(p_week date)
returns table (rank bigint, points int, total bigint)
language sql stable security definer set search_path = public as $$
  select (select count(*) + 1 from public.weekly_scores o where o.week_start = p_week and o.points > m.points),
         m.points,
         (select count(*) from public.weekly_scores o where o.week_start = p_week and o.points > 0)
  from public.weekly_scores m where m.week_start = p_week and m.id = auth.uid() and m.points > 0;
$$;

-- Winners of the last 8 finished weeks
create or replace function public.weekly_champions()
returns table (week_start date, name text, avatar int, points int)
language sql stable set search_path = public as $$
  select * from (
    select distinct on (w.week_start) w.week_start, w.name, w.avatar, w.points
    from public.weekly_scores w
    where w.points > 0
      and w.week_start < (now() at time zone 'utc')::date - ((extract(isodow from now() at time zone 'utc')::int) - 1)
    order by w.week_start, w.points desc, w.updated_at
  ) t order by t.week_start desc limit 8;
$$;

revoke all on function public.weekly_submit(text, int, int) from public, anon;
revoke all on function public.weekly_rank(date) from public, anon;
revoke all on function public.weekly_champions() from public;
grant execute on function public.weekly_submit(text, int, int) to authenticated;
grant execute on function public.weekly_rank(date) to authenticated;
grant execute on function public.weekly_champions() to anon, authenticated;


-- ===== 4. Player of the Day and Trending =====
-- HOME PAGE EXTRAS: Player of the Day and Trending Games.
-- Run once in Supabase: SQL Editor -> New query -> paste -> Run. (Run supabase_weekly.sql first if you haven't.)

-- ---------- Player of the Day ----------
create table if not exists public.daily_scores (
  day date not null,
  id uuid not null references auth.users (id) on delete cascade,
  name text not null check (name ~ '^[A-Za-z0-9 _]{3,16}$'),
  avatar int not null default 0 check (avatar between 0 and 15),
  points int not null default 0 check (points between 0 and 1000),
  updated_at timestamptz not null default now(),
  primary key (day, id)
);
create index if not exists daily_scores_rank on public.daily_scores (day, points desc);
alter table public.daily_scores enable row level security;
drop policy if exists "read daily scores" on public.daily_scores;
create policy "read daily scores" on public.daily_scores for select using (true);
revoke all on public.daily_scores from anon, authenticated;
grant select on public.daily_scores to anon, authenticated;

create or replace function public.daily_submit(p_name text, p_avatar int, p_points int) returns void
language plpgsql security definer set search_path = public as $$
declare uid uuid := auth.uid();
begin
  if uid is null then raise exception 'not signed in'; end if;
  if p_name !~ '^[A-Za-z0-9 _]{3,16}$' or p_avatar not between 0 and 15 then raise exception 'invalid profile'; end if;
  insert into public.daily_scores (day, id, name, avatar, points)
    values ((now() at time zone 'utc')::date, uid, p_name, p_avatar, least(greatest(coalesce(p_points, 0), 0), 1000))
    on conflict (day, id) do update set
      name = excluded.name, avatar = excluded.avatar, updated_at = now(),
      points = greatest(public.daily_scores.points, excluded.points);
end $$;

-- top 3 for today and for yesterday
create or replace function public.daily_top()
returns table (day date, name text, avatar int, points int, place bigint)
language sql stable set search_path = public as $$
  select t.day, t.name, t.avatar, t.points, t.rn from (
    select d.day, d.name, d.avatar, d.points,
           row_number() over (partition by d.day order by d.points desc, d.updated_at) rn
    from public.daily_scores d
    where d.points > 0 and d.day >= (now() at time zone 'utc')::date - 1
  ) t where t.rn <= 3 order by t.day desc, t.rn;
$$;

-- ---------- Trending games ----------
create table if not exists public.game_plays (
  day date not null,
  game text not null check (game in ('guess', 'snake', 'ttt', 'memory', 'breaker', 'whack', 'reaction')),
  plays int not null default 0,
  primary key (day, game)
);
alter table public.game_plays enable row level security;
revoke all on public.game_plays from anon, authenticated;

create or replace function public.count_play(p_game text) returns void
language plpgsql security definer set search_path = public as $$
begin
  if p_game not in ('guess', 'snake', 'ttt', 'memory', 'breaker', 'whack', 'reaction') then return; end if;
  insert into public.game_plays (day, game, plays) values ((now() at time zone 'utc')::date, p_game, 1)
    on conflict (day, game) do update set plays = public.game_plays.plays + 1;
end $$;

create or replace function public.trending()
returns table (game text, plays bigint)
language sql stable security definer set search_path = public as $$
  select g.game, sum(g.plays)::bigint from public.game_plays g
  where g.day > (now() at time zone 'utc')::date - 7
  group by g.game order by 2 desc limit 7;
$$;

revoke all on function public.daily_submit(text, int, int) from public, anon;
revoke all on function public.daily_top() from public;
revoke all on function public.count_play(text) from public;
revoke all on function public.trending() from public;
grant execute on function public.daily_submit(text, int, int) to authenticated;
grant execute on function public.daily_top() to anon, authenticated;
grant execute on function public.count_play(text) to anon, authenticated;
grant execute on function public.trending() to anon, authenticated;


-- ===== 5. Game list for Trending (re-run when you add a game) =====
-- Lets the Trending list count the new games. Run once in Supabase SQL Editor. Re-run it whenever a new game is added.
alter table public.game_plays drop constraint if exists game_plays_game_check;
alter table public.game_plays add constraint game_plays_game_check
  check (game in ('guess', 'snake', 'ttt', 'memory', 'breaker', 'whack', 'reaction', '2048', 'quest', 'shadow'));

create or replace function public.count_play(p_game text) returns void
language plpgsql security definer set search_path = public as $$
begin
  if p_game not in ('guess', 'snake', 'ttt', 'memory', 'breaker', 'whack', 'reaction', '2048', 'quest', 'shadow') then return; end if;
  insert into public.game_plays (day, game, plays) values ((now() at time zone 'utc')::date, p_game, 1)
    on conflict (day, game) do update set plays = public.game_plays.plays + 1;
end $$;


notify pgrst, 'reload schema';
