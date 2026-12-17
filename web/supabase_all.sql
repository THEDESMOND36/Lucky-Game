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
  check (game in ('guess', 'snake', 'ttt', 'memory', 'breaker', 'whack', 'reaction', '2048', 'quest', 'shadow', 'box', 'words', 'hop', 'runner', 'shooter', 'neon', 'penalty', 'derp', 'fight', 'clash'));

create or replace function public.count_play(p_game text) returns void
language plpgsql security definer set search_path = public as $$
begin
  if p_game not in ('guess', 'snake', 'ttt', 'memory', 'breaker', 'whack', 'reaction', '2048', 'quest', 'shadow', 'box', 'words', 'hop', 'runner', 'shooter', 'neon', 'penalty', 'derp', 'fight', 'clash') then return; end if;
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
--   * Memory Match: the database holds the card layout and judges every flip.
--   * 2048: the database replays your moves and works out the real score itself.
--   * Box Pusher: the database holds the levels and replays your moves to check the level really is solved.
--   * Snake, Breaker, Whack-a-Mole, Tic-Tac-Toe vs computer, Quest, Shadow Walk: the database times each game, works out the
--     reward from the result and refuses results faster than a person could play. Refused results are logged in reject_log.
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
alter table public.balances add column if not exists memory_best int check (memory_best between 8 and 1000);
alter table public.balances add column if not exists g2048_best int not null default 0 check (g2048_best between 0 and 1000000);
alter table public.balances add column if not exists g2048h_best int not null default 0 check (g2048h_best between 0 and 1000000);
alter table public.balances add column if not exists box_best int not null default 0 check (box_best between 0 and 100);
alter table public.balances add column if not exists hop_best int not null default 0 check (hop_best between 0 and 1000000);
alter table public.balances add column if not exists runner_best int not null default 0 check (runner_best between 0 and 1000000);
alter table public.balances add column if not exists shooter_best int not null default 0 check (shooter_best between 0 and 1000000);
alter table public.balances add column if not exists neon_best int not null default 0 check (neon_best between 0 and 1000000);
alter table public.balances add column if not exists penalty_best int not null default 0 check (penalty_best between 0 and 1000000);
alter table public.balances add column if not exists derp_best int not null default 0 check (derp_best between 0 and 1000000);
alter table public.balances add column if not exists fight_best int not null default 0 check (fight_best between 0 and 1000000);
alter table public.balances add column if not exists clash_best int not null default 0 check (clash_best between 0 and 1000000);
alter table public.players add column if not exists hop_best int not null default 0 check (hop_best between 0 and 1000000);
alter table public.players add column if not exists runner_best int not null default 0 check (runner_best between 0 and 1000000);
alter table public.players add column if not exists shooter_best int not null default 0 check (shooter_best between 0 and 1000000);
alter table public.players add column if not exists neon_best int not null default 0 check (neon_best between 0 and 1000000);
alter table public.players add column if not exists penalty_best int not null default 0 check (penalty_best between 0 and 1000000);
alter table public.players add column if not exists derp_best int not null default 0 check (derp_best between 0 and 1000000);
alter table public.players add column if not exists fight_best int not null default 0 check (fight_best between 0 and 1000000);
alter table public.players add column if not exists clash_best int not null default 0 check (clash_best between 0 and 1000000);
alter table public.players add column if not exists box_best int not null default 0 check (box_best between 0 and 100);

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
alter table public.game_sessions add column if not exists seed bigint;
alter table public.game_sessions add column if not exists deck int[];
alter table public.game_sessions add column if not exists open_card int;
alter table public.game_sessions add column if not exists matched int[] not null default '{}';
alter table public.game_sessions add column if not exists moves int not null default 0;
alter table public.game_sessions add column if not exists peeked boolean not null default false;
alter table public.game_sessions add column if not exists last_at timestamptz;
alter table public.game_sessions add column if not exists score int;
alter table public.game_sessions add column if not exists top int;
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
insert into public.balances (user_id, points, guess_best, reaction_best, memory_best, g2048_best, g2048h_best)
  select id, least(points, 100000), guess_best, reaction_best, memory_best, coalesce(g2048_best, 0), coalesce(g2048h_best, 0) from public.players
  on conflict (user_id) do nothing;
update public.balances b set memory_best = p.memory_best, g2048_best = coalesce(p.g2048_best, 0), g2048h_best = coalesce(p.g2048h_best, 0)
  from public.players p where p.id = b.user_id and b.memory_best is null and b.g2048_best = 0 and b.g2048h_best = 0;

-- ---------- the leaderboard row always shows the server's numbers, whatever the browser sends ----------
create or replace function public._players_server_fields() returns trigger
language plpgsql security definer set search_path = public as $$
declare b public.balances;
begin
  select * into b from public.balances where user_id = new.id;
  new.points := coalesce(b.points, 0);
  new.guess_best := b.guess_best;
  new.reaction_best := b.reaction_best;
  new.memory_best := b.memory_best;
  new.g2048_best := coalesce(b.g2048_best, 0);
  new.g2048h_best := coalesce(b.g2048h_best, 0);
  new.box_best := coalesce(b.box_best, 0);
  new.hop_best := coalesce(b.hop_best, 0);
  new.runner_best := coalesce(b.runner_best, 0);
  new.shooter_best := coalesce(b.shooter_best, 0);
  new.neon_best := coalesce(b.neon_best, 0);
  new.penalty_best := coalesce(b.penalty_best, 0);
  new.derp_best := coalesce(b.derp_best, 0);
  new.fight_best := coalesce(b.fight_best, 0);
  new.clash_best := coalesce(b.clash_best, 0);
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

-- same, with a separate daily limit for one game (and an optional once-only reference)
drop function if exists public._grant_game(uuid, text, int, int, int);
create or replace function public._grant_game(p_uid uuid, p_kind text, p_amount int, p_day_cap int, p_score int default null, p_ref text default null) returns int
language plpgsql security definer set search_path = public as $$
declare used int;
begin
  select coalesce(sum(amount), 0) into used from public.point_log
    where user_id = p_uid and kind = p_kind and at >= date_trunc('day', now() at time zone 'utc') at time zone 'utc';
  return public._grant(p_uid, p_kind, p_ref, least(p_amount, p_day_cap - used), p_score);
end $$;

-- records a personal best the server has verified (lower is better for guess, reaction, memory)
create or replace function public._set_best(p_uid uuid, p_col text, p_value int) returns void
language plpgsql security definer set search_path = public as $$
begin
  insert into public.balances (user_id) values (p_uid) on conflict (user_id) do nothing;
  if p_col = 'guess' then update public.balances set guess_best = least(coalesce(guess_best, p_value), p_value) where user_id = p_uid;
  elsif p_col = 'reaction' then update public.balances set reaction_best = least(coalesce(reaction_best, p_value), p_value) where user_id = p_uid;
  elsif p_col = 'memory' then update public.balances set memory_best = least(coalesce(memory_best, p_value), p_value) where user_id = p_uid;
  elsif p_col = 'g2048' then update public.balances set g2048_best = greatest(g2048_best, least(p_value, 1000000)) where user_id = p_uid;
  elsif p_col = 'g2048h' then update public.balances set g2048h_best = greatest(g2048h_best, least(p_value, 1000000)) where user_id = p_uid;
  elsif p_col in ('hop', 'runner', 'shooter', 'neon', 'penalty', 'derp', 'fight', 'clash') then
    execute format('update public.balances set %I = greatest(%I, least($1, 1000000)) where user_id = $2', p_col || '_best', p_col || '_best') using p_value, p_uid;
  end if;
  update public.players set name = name where id = p_uid;
end $$;

-- ---------- what the website calls ----------
create or replace function public.my_points() returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin return public._state(public._uid()); end $$;

-- Action games the browser plays by itself (Snake, Breaker, Whack-a-Mole, Tic-Tac-Toe vs computer, Quest, Shadow Walk).
-- You start a game with game_start, play, and send the result with play_finish. The database times the game itself,
-- works out the reward from the result, and refuses results that are faster than a person could play.
-- One reward per game. Refused results are written to reject_log so you can review them.
drop function if exists public.game_award(text, int, int);

create table if not exists public.reject_log (
  id bigserial primary key,
  user_id uuid not null references auth.users (id) on delete cascade,
  game text not null, reason text not null,
  score int, seconds numeric,
  at timestamptz not null default now()
);
alter table public.reject_log enable row level security;
revoke all on public.reject_log from anon, authenticated;
revoke all on sequence public.reject_log_id_seq from anon, authenticated;

create or replace function public.play_finish(p_session uuid, p_score int default null, p_extra int default null) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  uid uuid := public._uid(); s public.game_sessions;
  el numeric; since numeric; got int := 0; why text; d int; utc_day int; g int;
begin
  select * into s from public.game_sessions where id = p_session and user_id = uid for update;
  if not found or s.status <> 'open' or s.game not in ('snake', 'ttt', 'breaker', 'whack', 'quest', 'shadow', 'words', 'hop', 'runner', 'shooter', 'neon', 'penalty', 'derp', 'fight', 'clash') then
    raise exception 'no such game';
  end if;
  el := extract(epoch from clock_timestamp() - s.started_at);
  since := extract(epoch from clock_timestamp() - coalesce(s.last_at, s.started_at));

  if s.game = 'snake' then
    -- p_score = numbers eaten. p_extra = the player's calendar day (for the daily lucky number)
    if p_score is null or p_score < 0 or p_score > 400 then why := 'bad score';
    elsif el < 1 + 0.3 * p_score then why := 'too fast';
    else
      got := public._grant_game(uid, 'snake', 2 * p_score + case when p_score >= 5 then 10 else 0 end, 300, p_score);
      d := p_extra; utc_day := floor(extract(epoch from now()) / 86400)::int;
      if d is not null and abs(d - utc_day) <= 1 and p_score = 3 + (d * 7) % 10 then
        got := got + public._grant(uid, 'snake', 'lucky@' || d, 30, p_score);
      end if;
    end if;
  elsif s.game = 'ttt' then
    -- p_score = total moves in the game
    if p_score is null or p_score < 5 or p_score > 120 then why := 'bad score';
    elsif el < 2 + 0.4 * p_score then why := 'too fast';
    else got := public._grant_game(uid, 'ttt', 20, 200, p_score); end if;
  elsif s.game = 'breaker' then
    if el < 25 then why := 'too fast'; else got := public._grant_game(uid, 'breaker', 50, 200, p_score); end if;
  elsif s.game = 'whack' then
    -- p_score = moles hit in a 20 second game
    if p_score is null or p_score < 10 or p_score > 90 then why := 'bad score';
    elsif el < 18 then why := 'too fast';
    else got := public._grant_game(uid, 'whack', 35, 200, p_score); end if;
  elsif s.game = 'words' then
    -- Word Hunt: p_score = words found (6), p_extra = the player's calendar day for the daily puzzle (0 for practice)
    if p_score is null or p_score < 4 or p_score > 12 then why := 'bad score';
    elsif el < 15 then why := 'too fast';
    else
      d := coalesce(p_extra, 0); utc_day := floor(extract(epoch from now()) / 86400)::int;
      if d <> 0 and abs(d - utc_day) <= 1 then got := public._grant(uid, 'words', 'D' || d, 30); end if;
      if got = 0 then got := public._grant_game(uid, 'words', 12, 120, p_score); end if;
    end if;
  elsif s.game in ('hop', 'runner', 'shooter', 'neon', 'penalty', 'derp', 'fight', 'clash') then
    -- Sky Hop: p_score = gates passed. Moon Runner: metres run. Star Defender: enemies destroyed.
    g := case s.game when 'hop' then 600 when 'runner' then 25000 when 'neon' then 40000 when 'penalty' then 1000 when 'derp' then 100000 when 'fight' then 60000 when 'clash' then 1000 else 3000 end;
    if p_score is null or p_score < 0 or p_score > g then why := 'bad score';
    elsif s.game = 'hop' and el < 1 + 1.0 * p_score then why := 'too fast';
    elsif s.game = 'runner' and p_score > 16 * el + 5 then why := 'too fast';
    elsif s.game = 'shooter' and p_score > 2.5 * el + 3 then why := 'too fast';
    elsif s.game = 'neon' and p_score > 40 * el + 5 then why := 'too fast';
    elsif s.game = 'penalty' and p_score > 1.2 * el + 3 then why := 'too fast';
    elsif s.game = 'derp' and (el < 20 or p_score > 800 * el + 5000) then why := 'too fast';
    elsif s.game = 'fight' and (el < 8 or p_score > 60 * el + 400) then why := 'too fast';
    elsif s.game = 'clash' and (el < 12 or p_score > 1000) then why := 'too fast';
    elsif p_score > 0 then
      d := case s.game when 'hop' then least(2 * p_score, 40) + (case when p_score >= 10 then 10 else 0 end)
                       when 'runner' then least(p_score / 15, 40) + (case when p_score >= 500 then 10 else 0 end)
                       when 'neon' then least(p_score / 25, 40) + (case when p_score >= 1000 then 10 else 0 end)
                       when 'penalty' then least(p_score, 40) + (case when p_score >= 10 then 10 else 0 end)
                       when 'derp' then least(p_score / 2000, 40) + (case when p_score >= 20000 then 10 else 0 end)
                       when 'fight' then least(p_score / 100, 40) + (case when p_score >= 1000 then 10 else 0 end)
                       when 'clash' then least(p_score / 50, 18) + (case when p_score >= 700 then 10 else 0 end)
                       else least(p_score, 40) + (case when p_score >= 30 then 10 else 0 end) end;
      got := public._grant_game(uid, s.game, d, 200, p_score);
      perform public._set_best(uid, s.game, p_score);
    end if;
  elsif s.game = 'quest' then
    if el < 20 then why := 'too fast';
    else
      got := public._grant(uid, 'quest', 'chapter1', 150);
      if got = 0 then got := public._grant_game(uid, 'quest', 20, 170); end if;
    end if;
  else
    -- shadow walk: p_extra = level 0-4 cleared; p_score = 1 when it was the last level.
    -- First clear of each level pays once per account. The session stays open for the next level.
    if p_extra is null or p_extra not between 0 and 4 then why := 'bad level';
    elsif since < 12 then why := 'too fast';
    else
      got := public._grant(uid, 'shadow', 'L' || p_extra, 10);
      if p_extra = 4 and coalesce(p_score, 0) = 1 then
        g := public._grant(uid, 'shadow', 'done', 120);
        if g = 0 then g := public._grant_game(uid, 'shadow', 15, 300); end if;
        got := got + g;
      end if;
      update public.game_sessions set last_at = clock_timestamp() where id = s.id;
      return jsonb_build_object('ok', true, 'granted', got, 'state', public._state(uid));
    end if;
  end if;

  if why is not null then
    insert into public.reject_log (user_id, game, reason, score, seconds) values (uid, s.game, why, p_score, round(el, 1));
    update public.game_sessions set status = 'invalid' where id = s.id;
    return jsonb_build_object('ok', false, 'reason', why);
  end if;
  update public.game_sessions set status = 'done', score = p_score where id = s.id;
  return jsonb_build_object('ok', true, 'granted', got, 'state', public._state(uid));
end $$;

-- ---------- server-judged games ----------
create or replace function public.game_start(p_game text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare uid uuid := public._uid(); s public.game_sessions; delay int;
begin
  if p_game not in ('guess', 'boss', 'reaction', 'memory', 'g2048', 'g2048h', 'snake', 'ttt', 'breaker', 'whack', 'quest', 'shadow', 'words', 'hop', 'runner', 'shooter', 'neon', 'penalty', 'derp', 'fight', 'clash') then raise exception 'unknown game'; end if;
  if (select count(*) from public.game_sessions where user_id = uid and started_at > now() - interval '1 minute') > 40 then
    raise exception 'slow down';
  end if;
  if random() < 0.05 then delete from public.game_sessions where started_at < now() - interval '2 days'; end if;
  update public.game_sessions set status = 'abandoned' where user_id = uid and game = p_game and status = 'open';
  if p_game = 'guess' then
    insert into public.game_sessions (user_id, game, secret, lo, hi) values (uid, p_game, 1 + floor(random() * 50)::int, 1, 50) returning * into s;
  elsif p_game = 'boss' then
    insert into public.game_sessions (user_id, game, secret, lo, hi) values (uid, p_game, 1 + floor(random() * 100)::int, 1, 100) returning * into s;
  elsif p_game = 'memory' then
    insert into public.game_sessions (user_id, game, deck, last_at)
      values (uid, p_game, (select array_agg(v order by random()) from (select generate_series(1, 8) v union all select generate_series(1, 8)) q), clock_timestamp())
      returning * into s;
  elsif p_game in ('g2048', 'g2048h') then
    insert into public.game_sessions (user_id, game, seed) values (uid, p_game, 1 + floor(random() * 2147483646)::bigint) returning * into s;
  elsif p_game = 'reaction' then
    delay := 1500 + floor(random() * 2500)::int;
    insert into public.game_sessions (user_id, game, go_at) values (uid, p_game, clock_timestamp() + delay * interval '1 millisecond') returning * into s;
  else
    insert into public.game_sessions (user_id, game) values (uid, p_game) returning * into s;
  end if;
  return jsonb_build_object('id', s.id, 'delay_ms', delay, 'lo', s.lo, 'hi', s.hi, 'seed', s.seed);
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


-- ---------- Memory Match: the database holds the card layout and judges every flip ----------
create or replace function public.mem_flip(p_session uuid, p_i int) returns jsonb
language plpgsql security definer set search_path = public as $$
declare uid uuid := public._uid(); s public.game_sessions; v int; first int; mv int; reward int; got int := 0; m int[];
begin
  select * into s from public.game_sessions where id = p_session and user_id = uid for update;
  if not found or s.status <> 'open' or s.game <> 'memory' then raise exception 'no such game'; end if;
  if p_i is null or p_i not between 0 and 15 or p_i = any(s.matched) or p_i = s.open_card then raise exception 'bad card'; end if;
  if clock_timestamp() - coalesce(s.last_at, s.started_at) < interval '250 milliseconds' then raise exception 'too fast'; end if;
  v := s.deck[p_i + 1];
  if s.open_card is null then
    update public.game_sessions set open_card = p_i, last_at = clock_timestamp() where id = s.id;
    return jsonb_build_object('event', 'open', 'v', v);
  end if;
  first := s.open_card; mv := s.moves + 1;
  if s.deck[first + 1] = v then
    m := s.matched || array[first, p_i];
    if array_length(m, 1) = 16 then
      reward := greatest(10, 40 - mv);
      update public.game_sessions set status = 'won', open_card = null, matched = m, moves = mv, last_at = clock_timestamp() where id = s.id;
      got := public._grant_game(uid, 'memory', reward, 200, mv);
      perform public._set_best(uid, 'memory', mv);
      return jsonb_build_object('event', 'match', 'v', v, 'first', first, 'moves', mv, 'done', true, 'reward', reward,
                                'granted', got, 'peeked', s.peeked, 'state', public._state(uid));
    end if;
    update public.game_sessions set open_card = null, matched = m, moves = mv, last_at = clock_timestamp() where id = s.id;
    return jsonb_build_object('event', 'match', 'v', v, 'first', first, 'moves', mv, 'done', false);
  end if;
  update public.game_sessions set open_card = null, moves = mv, last_at = clock_timestamp() where id = s.id;
  return jsonb_build_object('event', 'miss', 'v', v, 'first', first, 'moves', mv);
end $$;

-- the one-time peek shows every card
create or replace function public.mem_peek(p_session uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare uid uuid := public._uid(); s public.game_sessions;
begin
  select * into s from public.game_sessions where id = p_session and user_id = uid for update;
  if not found or s.status <> 'open' or s.game <> 'memory' or s.peeked then raise exception 'no peek'; end if;
  update public.game_sessions set peeked = true where id = s.id;
  return jsonb_build_object('deck', to_jsonb(s.deck));
end $$;

-- ---------- 2048: the database replays your moves ----------
-- Tile spawns come from a shared random sequence that starts from a seed the database gives you,
-- so the browser and the database build the identical game. The database replays every move and
-- works out the real score and biggest tile itself.
create or replace function public._g_slide(in_line int[], out out_line int[], out gained int)
language plpgsql immutable as $$
declare len int := array_length(in_line, 1); i int := 1; j int; k int; seg int[]; res int[];
begin
  out_line := in_line; gained := 0;
  while i <= len loop
    if out_line[i] = -1 then i := i + 1; continue; end if;
    j := i; while j <= len and out_line[j] <> -1 loop j := j + 1; end loop;
    seg := '{}'::int[];
    for k in i..j - 1 loop if out_line[k] > 0 then seg := seg || out_line[k]; end if; end loop;
    res := '{}'::int[]; k := 1;
    while k <= coalesce(array_length(seg, 1), 0) loop
      if k < array_length(seg, 1) and seg[k] = seg[k + 1] then res := res || (seg[k] * 2); gained := gained + seg[k] * 2; k := k + 2;
      else res := res || seg[k]; k := k + 1; end if;
    end loop;
    while coalesce(array_length(res, 1), 0) < j - i loop res := res || 0; end loop;
    for k in i..j - 1 loop out_line[k] := res[k - i + 1]; end loop;
    i := j;
  end loop;
end $$;

create or replace function public._g_move(p_board int[], p_n int, p_dir int, out new_board int[], out gained int, out changed boolean)
language plpgsql immutable as $$
declare i int; k int; line int[]; rev int[]; r record; idx int;
begin
  new_board := p_board; gained := 0; changed := false;
  for i in 0..p_n - 1 loop
    line := '{}'::int[];
    for k in 0..p_n - 1 loop
      idx := case when p_dir < 2 then i * p_n + k else k * p_n + i end;
      line := line || new_board[idx + 1];
    end loop;
    if p_dir % 2 = 1 then
      rev := '{}'::int[]; for k in reverse p_n..1 loop rev := rev || line[k]; end loop; line := rev;
    end if;
    select * into r from public._g_slide(line);
    gained := gained + r.gained; line := r.out_line;
    if p_dir % 2 = 1 then
      rev := '{}'::int[]; for k in reverse p_n..1 loop rev := rev || line[k]; end loop; line := rev;
    end if;
    for k in 0..p_n - 1 loop
      idx := case when p_dir < 2 then i * p_n + k else k * p_n + i end;
      if new_board[idx + 1] <> line[k + 1] then changed := true; end if;
      new_board[idx + 1] := line[k + 1];
    end loop;
  end loop;
end $$;

create or replace function public._g_spawn(p_board int[], p_x bigint, p_hard boolean, out new_board int[], out new_x bigint)
language plpgsql immutable as $$
declare e int[] := '{}'::int[]; i int;
begin
  new_board := p_board; new_x := p_x;
  for i in 1..array_length(p_board, 1) loop if p_board[i] = 0 then e := e || i; end if; end loop;
  if coalesce(array_length(e, 1), 0) = 0 then return; end if;
  new_x := (new_x * 48271) % 2147483647;
  i := e[1 + (new_x % array_length(e, 1))::int];
  new_x := (new_x * 48271) % 2147483647;
  new_board[i] := case when (new_x % 100) < (case when p_hard then 25 else 10 end) then 4 else 2 end;
end $$;

create or replace function public._g2048_replay(p_seed bigint, p_hard boolean, p_moves text, out score int, out top int, out valid boolean)
language plpgsql immutable as $$
declare n int := case when p_hard then 5 else 4 end; b int[]; x bigint := p_seed; e int[]; i int; k int; r record; d int;
begin
  b := array_fill(0, array[n * n]); score := 0; valid := true;
  if p_hard then
    for k in 1..2 loop
      e := '{}'::int[]; for i in 1..n * n loop if b[i] = 0 then e := e || i; end if; end loop;
      x := (x * 48271) % 2147483647;
      b[e[1 + (x % array_length(e, 1))::int]] := -1;
    end loop;
  end if;
  for k in 1..2 loop select * into r from public._g_spawn(b, x, p_hard); b := r.new_board; x := r.new_x; end loop;
  for i in 1..length(p_moves) loop
    d := substr(p_moves, i, 1)::int;
    select * into r from public._g_move(b, n, d);
    if not r.changed then valid := false; exit; end if;
    b := r.new_board; score := score + r.gained;
    select * into r from public._g_spawn(b, x, p_hard); b := r.new_board; x := r.new_x;
  end loop;
  select max(v) into top from unnest(b) v;
end $$;

-- Send the moves so far (the database can check a game while it is still running; send again as you go).
-- Tile bonuses (512 / 1024 / 2048) are paid once per game. p_final closes the game.
create or replace function public.g2048_submit(p_session uuid, p_moves text, p_final boolean default false) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  uid uuid := public._uid(); s public.game_sessions; r record; mult int; got int := 0; t record; hard boolean;
begin
  select * into s from public.game_sessions where id = p_session and user_id = uid for update;
  if not found or s.status <> 'open' or s.game not in ('g2048', 'g2048h') then raise exception 'no such game'; end if;
  hard := s.game = 'g2048h';
  if p_moves is null or length(p_moves) > 8000 or p_moves !~ '^[0-3]*$' then raise exception 'bad moves'; end if;
  if clock_timestamp() - s.started_at < length(p_moves) * interval '40 milliseconds' then raise exception 'too fast'; end if;
  select * into r from public._g2048_replay(s.seed, hard, p_moves);
  if not r.valid then
    update public.game_sessions set status = 'invalid' where id = s.id;
    return jsonb_build_object('invalid', true);
  end if;
  mult := case when hard then 2 else 1 end;
  for t in select * from (values (512, 15), (1024, 25), (2048, 60)) v(tile, coins) loop
    if r.top >= t.tile then got := got + public._grant_game(uid, '2048', t.coins * mult, 300, r.score, s.id::text || ':' || t.tile); end if;
  end loop;
  perform public._set_best(uid, s.game, r.score);
  update public.game_sessions set moves = length(p_moves), score = r.score, top = r.top, status = case when p_final then 'done' else 'open' end where id = s.id;
  return jsonb_build_object('score', r.score, 'top', r.top, 'granted', got, 'state', public._state(uid));
end $$;

-- ---------- Box Pusher: the database holds the levels and replays your moves ----------
create table if not exists public.box_levels (id int primary key, grid text not null, par int not null);
create table if not exists public.box_clears (
  user_id uuid not null references auth.users (id) on delete cascade,
  level int not null references public.box_levels (id) on delete cascade,
  moves int not null,
  at timestamptz not null default now(),
  primary key (user_id, level)
);
alter table public.box_levels enable row level security;
alter table public.box_clears enable row level security;
revoke all on public.box_levels, public.box_clears from anon, authenticated;

insert into public.box_levels (id, grid, par) values
  (1, '######|#   .#|#   @#|# $  #|#    #|######', 10),
  (2, '#######|#   . #|#     #|#@  $ #|#   # #|#######', 16),
  (3, '#######|#     #|#   $ #|# #####|#.   @#|#######', 19),
  (4, '#######|# @   #|#   . #|#    .#|# $$  #|#     #|#######', 20),
  (5, '#######|#@#   #|# $ $##|#.    #|#     #|#.    #|#######', 31),
  (6, '#######|#@    #|#.  $##|#    ##|#     #|#.  $ #|#######', 32),
  (7, '########|#      #|# $ #  #|# $    #|# ##..@#|########', 42),
  (8, '########|#  ##.@#|# $$  .#|# $    #|#      #|#    . #|########', 36),
  (9, '#########|#       #|#  $$ . #|# ##.   #|#  $ #. #|# @  #  #|#########', 52),
  (10, '########|# .    #|# # $  #|# #$  @#|#   #. #|#.$##  #|#      #|########', 55),
  (11, '########|#@# .  #|# $$# $#|#   #  #|#      #|#     .#|#    . #|########', 56),
  (12, '#########|#     . #|# $  #  #|# $    @#|# $##. .#|#     # #|#########', 56),
  (13, '########|#  .   #|#      #|# .    #|#  $ $ #|#####$ #|#@ .   #|########', 61),
  (14, '#########|#       #|# .  $$ #|#   #   #|#.   #$ #|#      ##|#  .   @#|#########', 65),
  (15, '#######|#  .  #|#$.   #|#   $ #|# @ $ #|#.$  .#|#######', 31),
  (16, '########|#     .#|#  $.  #|# $$  .#|##$@##.#|##     #|########', 59),
  (17, '#######|#  .  #|#$ . .#|#+$## #|# $ $ #|#     #|#######', 63),
  (18, '########|#      #|#  $ $ #|# .$#$ #|#.  #@##|##. . ##|########', 67),
  (19, '########|#      #|#  $$ .#|#@ #   #|#$##$. #|#.   . #|########', 70),
  (20, '########|#   .. #|# .    #|# $## $#|# $ $ .#|#   @###|########', 85)
on conflict (id) do update set grid = excluded.grid, par = excluded.par;

create or replace function public._box_replay(p_level int, p_moves text, out valid boolean, out solved boolean)
language plpgsql stable security definer set search_path = public as $$
declare
  g text; rows text[]; w int := 0; h int; x int; y int; i int; idx int; nidx int; bidx int; pl int; px int; py int; nx int; ny int; bxx int; byy int;
  dx int; dy int; m text; c text; r text; wall boolean[]; goal boolean[]; box boolean[];
begin
  valid := false; solved := false;
  select grid into g from public.box_levels where id = p_level;
  if g is null then return; end if;
  rows := string_to_array(g, '|'); h := array_length(rows, 1);
  for y in 1..h loop w := greatest(w, length(rows[y])); end loop;
  wall := array_fill(false, array[w * h]); goal := wall; box := wall;
  for y in 0..h - 1 loop
    r := rpad(rows[y + 1], w, ' ');
    for x in 0..w - 1 loop
      c := substr(r, x + 1, 1); idx := y * w + x + 1;
      if c = '#' then wall[idx] := true; end if;
      if c in ('.', '*', '+') then goal[idx] := true; end if;
      if c in ('$', '*') then box[idx] := true; end if;
      if c in ('@', '+') then pl := idx; end if;
    end loop;
  end loop;
  valid := true;
  for i in 1..length(p_moves) loop
    m := substr(p_moves, i, 1);
    dx := case m when 'l' then -1 when 'r' then 1 else 0 end;
    dy := case m when 'u' then -1 when 'd' then 1 else 0 end;
    px := (pl - 1) % w; py := (pl - 1) / w; nx := px + dx; ny := py + dy;
    if nx < 0 or nx >= w or ny < 0 or ny >= h then valid := false; exit; end if;
    nidx := ny * w + nx + 1;
    if wall[nidx] then valid := false; exit; end if;
    if box[nidx] then
      bxx := nx + dx; byy := ny + dy;
      if bxx < 0 or bxx >= w or byy < 0 or byy >= h then valid := false; exit; end if;
      bidx := byy * w + bxx + 1;
      if wall[bidx] or box[bidx] then valid := false; exit; end if;
      box[nidx] := false; box[bidx] := true;
    end if;
    pl := nidx;
  end loop;
  solved := valid and box = goal;
end $$;

create or replace function public.box_start(p_level int) returns jsonb
language plpgsql security definer set search_path = public as $$
declare uid uuid := public._uid(); s public.game_sessions;
begin
  if not exists (select 1 from public.box_levels where id = p_level) then raise exception 'unknown level'; end if;
  if (select count(*) from public.game_sessions where user_id = uid and started_at > now() - interval '1 minute') > 40 then
    raise exception 'slow down';
  end if;
  update public.game_sessions set status = 'abandoned' where user_id = uid and game = 'box' and status = 'open';
  insert into public.game_sessions (user_id, game, tries) values (uid, 'box', p_level) returning * into s;
  return jsonb_build_object('id', s.id, 'level', p_level);
end $$;

-- Send the moves (u d l r) that solved the level. The database walks through them itself.
create or replace function public.box_submit(p_session uuid, p_moves text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  uid uuid := public._uid(); s public.game_sessions; r record; lv public.box_levels; n int; got int := 0; was boolean;
begin
  select * into s from public.game_sessions where id = p_session and user_id = uid for update;
  if not found or s.status <> 'open' or s.game <> 'box' then raise exception 'no such game'; end if;
  if p_moves is null or length(p_moves) > 3000 or p_moves !~ '^[udlr]+$' then raise exception 'bad moves'; end if;
  if clock_timestamp() - s.started_at < length(p_moves) * interval '60 milliseconds' then raise exception 'too fast'; end if;
  select * into r from public._box_replay(s.tries, p_moves);
  if not r.solved then return jsonb_build_object('solved', false); end if;
  select * into lv from public.box_levels where id = s.tries;
  select exists (select 1 from public.box_clears where user_id = uid and level = s.tries) into was;
  insert into public.box_clears (user_id, level, moves) values (uid, s.tries, length(p_moves))
    on conflict (user_id, level) do update set moves = least(public.box_clears.moves, excluded.moves), at = now();
  select count(*) into n from public.box_clears where user_id = uid;
  insert into public.balances (user_id, box_best) values (uid, n)
    on conflict (user_id) do update set box_best = n, updated_at = now();
  update public.game_sessions set status = 'done', moves = length(p_moves) where id = s.id;
  got := public._grant(uid, 'box', 'L' || s.tries, 10 + 2 * s.tries);
  if n >= (select count(*) from public.box_levels) then got := got + public._grant(uid, 'box', 'done', 100); end if;
  update public.players set name = name where id = uid;
  return jsonb_build_object('solved', true, 'first', not was, 'moves', length(p_moves), 'par', lv.par, 'cleared', n,
                            'granted', got, 'state', public._state(uid));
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
  elsif gm = 'memory' then
    select exists (select 1 from public.game_sessions where user_id = uid and game = 'memory' and status = 'won'
      and started_at > now() - interval '24 hours' and (p_id <> 'mem16' or moves <= 16) and (p_id <> 'nopeek' or not peeked)) into ok;
  else
    select exists (select 1 from public.point_log where user_id = uid and kind = gm and at > now() - interval '24 hours'
      and (p_id <> 'snake5' or score >= 5) and (p_id <> 'snake8' or score >= 8) and (p_id <> 'ttt4' or score <= 7)) into ok;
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
  public._grant_game(uuid, text, int, int, int, text), public._set_best(uuid, text, int), public._players_server_fields(),
  public._g_slide(int[]), public._g_move(int[], int, int), public._g_spawn(int[], bigint, boolean), public._g2048_replay(bigint, boolean, text),
  public._box_replay(int, text) from public, anon, authenticated;
revoke all on function public.my_points(), public.play_finish(uuid, int, int), public.game_start(text), public.guess_try(uuid, int),
  public.guess_hint(uuid), public.react_ready(uuid), public.react_tap(uuid), public.claim_online(uuid), public.claim_daily(text),
  public.claim_streak(int), public.claim_weekly(text), public.weekly_submit(text, int, int), public.daily_submit(text, int, int),
  public.mem_flip(uuid, int), public.mem_peek(uuid), public.g2048_submit(uuid, text, boolean),
  public.box_start(int), public.box_submit(uuid, text) from public, anon;
grant execute on function public.my_points(), public.play_finish(uuid, int, int), public.game_start(text), public.guess_try(uuid, int),
  public.guess_hint(uuid), public.react_ready(uuid), public.react_tap(uuid), public.claim_online(uuid), public.claim_daily(text),
  public.claim_streak(int), public.claim_weekly(text), public.weekly_submit(text, int, int), public.daily_submit(text, int, int),
  public.mem_flip(uuid, int), public.mem_peek(uuid), public.g2048_submit(uuid, text, boolean),
  public.box_start(int), public.box_submit(uuid, text) to authenticated;

notify pgrst, 'reload schema';
