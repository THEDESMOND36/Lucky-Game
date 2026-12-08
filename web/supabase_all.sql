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

-- ===================== 6. SERVER-HELD POINTS =====================
-- SERVER-HELD POINTS. Run in Supabase: SQL Editor -> New query -> paste -> Run. Safe to run again.
-- (Run supabase_all.sql first, or run this as part of it - supabase_all.sql already includes it.)
--
-- After this, the browser can no longer set its own points. Points only come from functions in the database:
--   * Sneaky Number and Number Boss: the database holds the secret number and judges every guess.
--   * Reaction Rush: the database times the tap.
--   * Ranked Tic-Tac-Toe: the database pays a win only if the game really finished with your win.
--   * Other games: the browser reports a result, and the database limits how much can be earned.
--   * Daily / weekly challenges and streaks: the database checks there is matching proof in the points log.
-- Everyone also has a daily cap (800) and a weekly cap (3000).

-- ---------- tables (nobody can read or write them from the website directly) ----------
create table if not exists public.balances (
  user_id uuid primary key references auth.users (id) on delete cascade,
  points int not null default 0 check (points >= 0),
  guess_best int check (guess_best between 1 and 1000),
  reaction_best int check (reaction_best between 1 and 10000),
  updated_at timestamptz not null default now()
);

create table if not exists public.point_log (
  id bigserial primary key,
  user_id uuid not null references auth.users (id) on delete cascade,
  amount int not null check (amount > 0),
  kind text not null,
  ref text,
  score int,
  at timestamptz not null default now()
);
create unique index if not exists point_log_once on public.point_log (user_id, kind, ref) where ref is not null;
create index if not exists point_log_user_at on public.point_log (user_id, at);

create table if not exists public.game_sessions (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  game text not null,
  started_at timestamptz not null default clock_timestamp(),
  secret int,
  tries int not null default 0,
  hinted boolean not null default false,
  lo int, hi int,
  go_at timestamptz,
  ready_at timestamptz,
  status text not null default 'open'
);
create index if not exists game_sessions_user on public.game_sessions (user_id, game, started_at);

create table if not exists public.game_buckets (
  user_id uuid not null references auth.users (id) on delete cascade,
  game text not null,
  tokens numeric not null,
  at timestamptz not null default clock_timestamp(),
  primary key (user_id, game)
);

alter table public.balances enable row level security;
alter table public.point_log enable row level security;
alter table public.game_sessions enable row level security;
alter table public.game_buckets enable row level security;
revoke all on public.balances, public.point_log, public.game_sessions, public.game_buckets from anon, authenticated;
revoke all on sequence public.point_log_id_seq from anon, authenticated;

-- players that already exist keep the points they have now
insert into public.balances (user_id, points, guess_best, reaction_best)
  select id, least(points, 100000), guess_best, reaction_best from public.players
  on conflict (user_id) do nothing;

-- ---------- the leaderboard row always shows the server's numbers, whatever the browser sends ----------
create or replace function public._players_server_fields() returns trigger
language plpgsql security definer set search_path = public as $$
declare b public.balances;
begin
  select * into b from public.balances where user_id = new.id;
  new.points := coalesce(b.points, 0);
  new.guess_best := b.guess_best;
  new.reaction_best := b.reaction_best;
  return new;
end $$;
drop trigger if exists players_server_fields on public.players;
create trigger players_server_fields before insert or update on public.players
  for each row execute function public._players_server_fields();

-- ---------- helpers (not callable from the website) ----------
create or replace function public._uid() returns uuid language plpgsql stable as $$
declare u uuid := auth.uid();
begin
  if u is null then raise exception 'not signed in'; end if;
  return u;
end $$;

create or replace function public._state(p_uid uuid) returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object(
    'balance', coalesce((select points from public.balances where user_id = p_uid), 0),
    'week', coalesce((select sum(amount) from public.point_log where user_id = p_uid
                      and at >= date_trunc('week', now() at time zone 'utc') at time zone 'utc'), 0)::int,
    'day', coalesce((select sum(amount) from public.point_log where user_id = p_uid
                     and at >= date_trunc('day', now() at time zone 'utc') at time zone 'utc'), 0)::int);
$$;

-- Adds points (the only place points are ever added). Applies the daily and weekly caps.
-- A non-null p_ref can only be used once per player and kind. Returns how many points were really given.
create or replace function public._grant(p_uid uuid, p_kind text, p_ref text, p_amount int, p_score int default null) returns int
language plpgsql security definer set search_path = public as $$
declare
  d int; w int; g int;
  day_start timestamptz := date_trunc('day', now() at time zone 'utc') at time zone 'utc';
  wk_start timestamptz := date_trunc('week', now() at time zone 'utc') at time zone 'utc';
begin
  if p_amount is null or p_amount <= 0 then return 0; end if;
  perform pg_advisory_xact_lock(hashtext(p_uid::text));
  select coalesce(sum(amount), 0) into d from public.point_log where user_id = p_uid and at >= day_start;
  select coalesce(sum(amount), 0) into w from public.point_log where user_id = p_uid and at >= wk_start;
  g := least(p_amount, 800 - d, 3000 - w);
  if g <= 0 then return 0; end if;
  insert into public.point_log (user_id, amount, kind, ref, score) values (p_uid, g, p_kind, p_ref, p_score)
    on conflict do nothing;
  if not found then return 0; end if;
  insert into public.balances (user_id, points) values (p_uid, g)
    on conflict (user_id) do update set points = public.balances.points + g, updated_at = now();
  update public.players set name = name where id = p_uid;      -- the trigger copies the new balance
  return g;
end $$;

-- same, with a separate daily limit for one game
create or replace function public._grant_game(p_uid uuid, p_kind text, p_amount int, p_day_cap int, p_score int default null) returns int
language plpgsql security definer set search_path = public as $$
declare used int;
begin
  select coalesce(sum(amount), 0) into used from public.point_log
    where user_id = p_uid and kind = p_kind and at >= date_trunc('day', now() at time zone 'utc') at time zone 'utc';
  return public._grant(p_uid, p_kind, null, least(p_amount, p_day_cap - used), p_score);
end $$;

create or replace function public._set_best(p_uid uuid, p_col text, p_value int) returns void
language plpgsql security definer set search_path = public as $$
begin
  insert into public.balances (user_id) values (p_uid) on conflict (user_id) do nothing;
  if p_col = 'guess' then
    update public.balances set guess_best = least(coalesce(guess_best, p_value), p_value) where user_id = p_uid;
  else
    update public.balances set reaction_best = least(coalesce(reaction_best, p_value), p_value) where user_id = p_uid;
  end if;
  update public.players set name = name where id = p_uid;
end $$;

-- ---------- what the website calls ----------
create or replace function public.my_points() returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin return public._state(public._uid()); end $$;

-- Games the browser plays by itself (snake, memory, 2048 ...): the browser reports, the database limits.
-- Each game has a biggest single reward, a refill speed (points per second) and a daily limit.
create or replace function public.game_award(p_game text, p_amount int, p_score int default null) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  uid uuid := public._uid();
  max_award int; refill numeric; day_cap int;
  b public.game_buckets; tokens numeric; amt int; got int;
begin
  select m, r, c into max_award, refill, day_cap from (values
    ('ttt', 20, 1.0, 200), ('memory', 40, 1.0, 200), ('breaker', 50, 1.0, 200), ('whack', 35, 1.0, 200),
    ('snake', 150, 2.0, 300), ('2048', 120, 1.0, 300), ('quest', 150, 0.5, 170), ('shadow', 130, 0.3, 300)
  ) v(g, m, r, c) where g = p_game;
  if max_award is null then raise exception 'unknown game'; end if;
  perform pg_advisory_xact_lock(hashtext(uid::text || p_game));
  amt := least(greatest(coalesce(p_amount, 0), 0), max_award);
  select * into b from public.game_buckets where user_id = uid and game = p_game;
  tokens := case when b.user_id is null then max_award
                 else least(max_award, b.tokens + refill * extract(epoch from clock_timestamp() - b.at)) end;
  amt := least(amt, floor(tokens)::int);
  got := public._grant_game(uid, p_game, amt, day_cap, p_score);
  insert into public.game_buckets (user_id, game, tokens, at) values (uid, p_game, tokens - got, clock_timestamp())
    on conflict (user_id, game) do update set tokens = excluded.tokens, at = excluded.at;
  return public._state(uid) || jsonb_build_object('granted', got);
end $$;

-- ---------- server-judged games ----------
create or replace function public.game_start(p_game text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare uid uuid := public._uid(); s public.game_sessions; delay int;
begin
  if p_game not in ('guess', 'boss', 'reaction') then raise exception 'unknown game'; end if;
  if (select count(*) from public.game_sessions where user_id = uid and started_at > now() - interval '1 minute') > 40 then
    raise exception 'slow down';
  end if;
  if random() < 0.05 then delete from public.game_sessions where started_at < now() - interval '2 days'; end if;
  update public.game_sessions set status = 'abandoned' where user_id = uid and game = p_game and status = 'open';
  if p_game = 'guess' then
    insert into public.game_sessions (user_id, game, secret, lo, hi) values (uid, p_game, 1 + floor(random() * 50)::int, 1, 50) returning * into s;
  elsif p_game = 'boss' then
    insert into public.game_sessions (user_id, game, secret, lo, hi) values (uid, p_game, 1 + floor(random() * 100)::int, 1, 100) returning * into s;
  else
    delay := 1500 + floor(random() * 2500)::int;
    insert into public.game_sessions (user_id, game, go_at) values (uid, p_game, clock_timestamp() + delay * interval '1 millisecond') returning * into s;
  end if;
  return jsonb_build_object('id', s.id, 'delay_ms', delay, 'lo', s.lo, 'hi', s.hi);
end $$;

-- One guess in Sneaky Number (1-50, the number moves after every 3 wrong guesses) or the Number Boss (1-100, 7 tries).
create or replace function public.guess_try(p_session uuid, p_n int) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  uid uuid := public._uid(); s public.game_sessions;
  top int; t int; reward int := 0; got int := 0; moved boolean := false; res text; pick int[];
begin
  select * into s from public.game_sessions where id = p_session and user_id = uid for update;
  if not found or s.status <> 'open' or s.game not in ('guess', 'boss') then raise exception 'no such game'; end if;
  top := case s.game when 'guess' then 50 else 100 end;
  if p_n is null or p_n < 1 or p_n > top then raise exception 'bad number'; end if;
  t := s.tries + 1;
  if clock_timestamp() - s.started_at < t * interval '400 milliseconds' then raise exception 'too fast'; end if;
  if p_n = s.secret then
    reward := case s.game when 'guess' then greatest(5, 30 - 3 * t) else 100 end;
    update public.game_sessions set status = 'won', tries = t where id = s.id;
    got := public._grant_game(uid, s.game, reward, 200);
    if s.game = 'guess' then perform public._set_best(uid, 'guess', t); end if;
    return jsonb_build_object('res', 'correct', 'tries', t, 'hinted', s.hinted, 'reward', reward, 'granted', got, 'state', public._state(uid));
  end if;
  res := case when p_n < s.secret then 'low' else 'high' end;
  if p_n < s.secret then s.lo := greatest(s.lo, p_n + 1); else s.hi := least(s.hi, p_n - 1); end if;
  if s.game = 'guess' and t % 3 = 0 then
    select array_agg(x) into pick from (select s.secret + d as x from unnest(array[-2, -1, 1, 2]) d) q where x between 1 and 50;
    s.secret := pick[1 + floor(random() * array_length(pick, 1))::int];
    s.lo := greatest(1, s.lo - 2); s.hi := least(50, s.hi + 2);
    moved := true;
  end if;
  if (s.game = 'boss' and t >= 7) or t >= 100 then
    update public.game_sessions set status = 'lost', tries = t where id = s.id;
    return jsonb_build_object('res', 'lost', 'tries', t, 'secret', s.secret, 'lo', s.lo, 'hi', s.hi);
  end if;
  update public.game_sessions set tries = t, secret = s.secret, lo = s.lo, hi = s.hi where id = s.id;
  return jsonb_build_object('res', res, 'tries', t, 'lo', s.lo, 'hi', s.hi, 'moved', moved);
end $$;

-- Hint: narrows the range around the real number
create or replace function public.guess_hint(p_session uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare uid uuid := public._uid(); s public.game_sessions; q int;
begin
  select * into s from public.game_sessions where id = p_session and user_id = uid for update;
  if not found or s.status <> 'open' or s.game <> 'guess' then raise exception 'no such game'; end if;
  if s.hi - s.lo <= 4 then return jsonb_build_object('ok', false, 'lo', s.lo, 'hi', s.hi); end if;
  q := (s.hi - s.lo) / 4;
  update public.game_sessions set hinted = true, lo = greatest(s.lo, s.secret - q), hi = least(s.hi, s.secret + q) where id = s.id
    returning lo, hi into s.lo, s.hi;
  return jsonb_build_object('ok', true, 'lo', s.lo, 'hi', s.hi);
end $$;

-- Reaction Rush. The database picked when green appears. The browser says "green is showing" (react_ready)
-- and then "tapped" (react_tap). Time between those two messages is the reaction time, so internet lag cancels out.
create or replace function public.react_ready(p_session uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare uid uuid := public._uid(); s public.game_sessions;
begin
  select * into s from public.game_sessions where id = p_session and user_id = uid for update;
  if not found or s.status <> 'open' or s.game <> 'reaction' then raise exception 'no such game'; end if;
  if clock_timestamp() < s.go_at then
    update public.game_sessions set status = 'early' where id = s.id;
    return jsonb_build_object('early', true);
  end if;
  update public.game_sessions set ready_at = coalesce(ready_at, clock_timestamp()) where id = s.id;
  return jsonb_build_object('ok', true);
end $$;

create or replace function public.react_tap(p_session uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare uid uuid := public._uid(); s public.game_sessions; ms int; got int := 0;
begin
  select * into s from public.game_sessions where id = p_session and user_id = uid for update;
  if not found or s.status <> 'open' or s.game <> 'reaction' then raise exception 'no such game'; end if;
  if clock_timestamp() < s.go_at then
    update public.game_sessions set status = 'early' where id = s.id;
    return jsonb_build_object('early', true);
  end if;
  ms := round(extract(epoch from clock_timestamp() - coalesce(s.ready_at, s.go_at)) * 1000)::int;
  update public.game_sessions set status = 'done' where id = s.id;
  if ms < 100 then return jsonb_build_object('invalid', true); end if;
  ms := least(ms, 10000);
  if ms < 350 then got := public._grant_game(uid, 'reaction', 25, 100); end if;
  perform public._set_best(uid, 'reaction', ms);
  return jsonb_build_object('ms', ms, 'granted', got, 'state', public._state(uid));
end $$;

-- ---------- ranked Tic-Tac-Toe wins, paid only for real finished games (max 5 a day) ----------
create or replace function public.claim_online(p_game uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare uid uuid := public._uid(); g public.ttt_games; mine boolean; got int := 0; n int;
begin
  select * into g from public.ttt_games where id = p_game;
  if not found or g.status <> 'finished' or not g.rated or g.move_count < 6 then return public._state(uid) || '{"granted":0}'; end if;
  mine := (g.winner = 'X' and g.x_id = uid) or (g.winner = 'O' and g.o_id = uid);
  if not mine then return public._state(uid) || '{"granted":0}'; end if;
  select count(*) into n from public.point_log where user_id = uid and kind = 'tttonline'
    and at >= date_trunc('day', now() at time zone 'utc') at time zone 'utc';
  if n < 5 then got := public._grant(uid, 'tttonline', p_game::text, 15); end if;
  return public._state(uid) || jsonb_build_object('granted', got);
end $$;

-- ---------- daily challenges, streak bonus, weekly challenges: paid only when the points log backs them up ----------
create or replace function public.claim_daily(p_id text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare uid uuid := public._uid(); gm text; ok boolean := false; got int := 0;
begin
  gm := case p_id when 'guess6' then 'guess' when 'nohint' then 'guess' when 'snake5' then 'snake' when 'snake8' then 'snake'
                  when 'ttt1' then 'ttt' when 'ttt4' then 'ttt' when 'mem16' then 'memory' when 'nopeek' then 'memory' end;
  if gm is null then raise exception 'unknown challenge'; end if;
  if gm = 'guess' then
    select exists (select 1 from public.game_sessions where user_id = uid and game = 'guess' and status = 'won'
      and started_at > now() - interval '24 hours' and (p_id <> 'guess6' or tries <= 6) and (p_id <> 'nohint' or not hinted)) into ok;
  else
    select exists (select 1 from public.point_log where user_id = uid and kind = gm and at > now() - interval '24 hours'
      and (p_id <> 'snake5' or score >= 5) and (p_id <> 'snake8' or score >= 8) and (p_id <> 'mem16' or score <= 16)) into ok;
  end if;
  if ok then got := public._grant(uid, 'daily', p_id || '@' || (now() at time zone 'utc')::date, 20); end if;
  return public._state(uid) || jsonb_build_object('granted', got);
end $$;

create or replace function public.claim_streak(p_count int) returns jsonb
language plpgsql security definer set search_path = public as $$
declare uid uuid := public._uid(); got int;
begin
  got := public._grant(uid, 'streak', ((now() at time zone 'utc')::date)::text, least(greatest(coalesce(p_count, 1), 1), 10) * 2);
  return public._state(uid) || jsonb_build_object('granted', got);
end $$;

create or replace function public.claim_weekly(p_id text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  uid uuid := public._uid(); ok boolean := false; got int := 0;
  wk timestamptz := date_trunc('week', now() at time zone 'utc') at time zone 'utc';
  n int;
begin
  if p_id not in ('w_wins', 'w_ttt', 'w_daily', 'w_snake', 'w_ranked', 'w_play') then raise exception 'unknown challenge'; end if;
  if p_id = 'w_snake' then
    select exists (select 1 from public.point_log where user_id = uid and kind = 'snake' and at >= wk and score >= 12) into ok;
  else
    select count(*) into n from public.point_log where user_id = uid and at >= wk and case p_id
      when 'w_wins' then kind not in ('daily', 'weekly', 'streak')
      when 'w_ttt' then kind = 'ttt'
      when 'w_daily' then kind = 'daily'
      when 'w_ranked' then kind = 'tttonline'
      else kind not in ('daily', 'weekly', 'streak') end;
    ok := n >= case p_id when 'w_wins' then 10 when 'w_ttt' then 3 when 'w_daily' then 10 when 'w_ranked' then 2 else 5 end;
  end if;
  if ok then got := public._grant(uid, 'weekly', p_id || '@' || (wk at time zone 'utc')::date, 100); end if;
  return public._state(uid) || jsonb_build_object('granted', got);
end $$;

-- ---------- weekly and daily boards now come from the points log, not from the browser ----------
create or replace function public.weekly_submit(p_name text, p_avatar int, p_points int) returns void
language plpgsql security definer set search_path = public as $$
declare uid uuid := auth.uid(); wk date := (now() at time zone 'utc')::date - ((extract(isodow from now() at time zone 'utc')::int) - 1);
begin
  if uid is null then raise exception 'not signed in'; end if;
  if p_name !~ '^[A-Za-z0-9 _]{3,16}$' or p_avatar not between 0 and 15 then raise exception 'invalid profile'; end if;
  insert into public.weekly_scores (week_start, id, name, avatar, points)
    values (wk, uid, p_name, p_avatar, least((public._state(uid)->>'week')::int, 3000))
    on conflict (week_start, id) do update set
      name = excluded.name, avatar = excluded.avatar, updated_at = now(), points = excluded.points;
end $$;

create or replace function public.daily_submit(p_name text, p_avatar int, p_points int) returns void
language plpgsql security definer set search_path = public as $$
declare uid uuid := auth.uid();
begin
  if uid is null then raise exception 'not signed in'; end if;
  if p_name !~ '^[A-Za-z0-9 _]{3,16}$' or p_avatar not between 0 and 15 then raise exception 'invalid profile'; end if;
  insert into public.daily_scores (day, id, name, avatar, points)
    values ((now() at time zone 'utc')::date, uid, p_name, p_avatar, least((public._state(uid)->>'day')::int, 1000))
    on conflict (day, id) do update set
      name = excluded.name, avatar = excluded.avatar, updated_at = now(), points = excluded.points;
end $$;

-- ---------- permissions ----------
revoke all on function public._uid(), public._state(uuid), public._grant(uuid, text, text, int, int),
  public._grant_game(uuid, text, int, int, int), public._set_best(uuid, text, int), public._players_server_fields() from public, anon, authenticated;
revoke all on function public.my_points(), public.game_award(text, int, int), public.game_start(text), public.guess_try(uuid, int),
  public.guess_hint(uuid), public.react_ready(uuid), public.react_tap(uuid), public.claim_online(uuid), public.claim_daily(text),
  public.claim_streak(int), public.claim_weekly(text), public.weekly_submit(text, int, int), public.daily_submit(text, int, int) from public, anon;
grant execute on function public.my_points(), public.game_award(text, int, int), public.game_start(text), public.guess_try(uuid, int),
  public.guess_hint(uuid), public.react_ready(uuid), public.react_tap(uuid), public.claim_online(uuid), public.claim_daily(text),
  public.claim_streak(int), public.claim_weekly(text), public.weekly_submit(text, int, int), public.daily_submit(text, int, int) to authenticated;

notify pgrst, 'reload schema';
