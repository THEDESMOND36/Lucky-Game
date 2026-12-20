-- HIGHWAY RUSH. Run in Supabase: SQL Editor -> New query -> paste -> Run. Safe to run again.
-- Run this AFTER supabase_secure.sql (or supabase_all.sql) has been run at least once.
-- Adds the new game's best-score column and teaches the server about it, the same way
-- Neon Rush / Sky Hop / Moon Runner / Star Defender etc. were added.

alter table public.balances add column if not exists traffic_best int not null default 0 check (traffic_best between 0 and 1000000);
alter table public.players add column if not exists traffic_best int not null default 0 check (traffic_best between 0 and 1000000);

-- players that already exist get a column default of 0 (nothing else to backfill)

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
  new.traffic_best := coalesce(b.traffic_best, 0);
  return new;
end $$;
drop trigger if exists players_server_fields on public.players;
create trigger players_server_fields before insert or update on public.players
  for each row execute function public._players_server_fields();

create or replace function public._set_best(p_uid uuid, p_col text, p_value int) returns void
language plpgsql security definer set search_path = public as $$
begin
  insert into public.balances (user_id) values (p_uid) on conflict (user_id) do nothing;
  if p_col = 'guess' then update public.balances set guess_best = least(coalesce(guess_best, p_value), p_value) where user_id = p_uid;
  elsif p_col = 'reaction' then update public.balances set reaction_best = least(coalesce(reaction_best, p_value), p_value) where user_id = p_uid;
  elsif p_col = 'memory' then update public.balances set memory_best = least(coalesce(memory_best, p_value), p_value) where user_id = p_uid;
  elsif p_col = 'g2048' then update public.balances set g2048_best = greatest(g2048_best, least(p_value, 1000000)) where user_id = p_uid;
  elsif p_col = 'g2048h' then update public.balances set g2048h_best = greatest(g2048h_best, least(p_value, 1000000)) where user_id = p_uid;
  elsif p_col in ('hop', 'runner', 'shooter', 'neon', 'penalty', 'derp', 'fight', 'clash', 'traffic') then
    execute format('update public.balances set %I = greatest(%I, least($1, 1000000)) where user_id = $2', p_col || '_best', p_col || '_best') using p_value, p_uid;
  end if;
  update public.players set name = name where id = p_uid;
end $$;

create or replace function public.game_start(p_game text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare uid uuid := public._uid(); s public.game_sessions; delay int;
begin
  if p_game not in ('guess', 'boss', 'reaction', 'memory', 'g2048', 'g2048h', 'snake', 'ttt', 'breaker', 'whack', 'quest', 'shadow', 'words', 'hop', 'runner', 'shooter', 'neon', 'penalty', 'derp', 'fight', 'clash', 'traffic') then raise exception 'unknown game'; end if;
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

create or replace function public.play_finish(p_session uuid, p_score int default null, p_extra int default null) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  uid uuid := public._uid(); s public.game_sessions;
  el numeric; since numeric; got int := 0; why text; d int; utc_day int; g int;
begin
  select * into s from public.game_sessions where id = p_session and user_id = uid for update;
  if not found or s.status <> 'open' or s.game not in ('snake', 'ttt', 'breaker', 'whack', 'quest', 'shadow', 'words', 'hop', 'runner', 'shooter', 'neon', 'penalty', 'derp', 'fight', 'clash', 'traffic') then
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
  elsif s.game in ('hop', 'runner', 'shooter', 'neon', 'penalty', 'derp', 'fight', 'clash', 'traffic') then
    -- Sky Hop: p_score = gates passed. Moon Runner / Neon Rush / Highway Rush: metres run. Star Defender: enemies destroyed.
    g := case s.game when 'hop' then 600 when 'runner' then 25000 when 'neon' then 40000 when 'penalty' then 1000 when 'derp' then 100000 when 'fight' then 60000 when 'clash' then 1000 when 'traffic' then 40000 else 3000 end;
    if p_score is null or p_score < 0 or p_score > g then why := 'bad score';
    elsif s.game = 'hop' and el < 1 + 1.0 * p_score then why := 'too fast';
    elsif s.game = 'runner' and p_score > 16 * el + 5 then why := 'too fast';
    elsif s.game = 'shooter' and p_score > 2.5 * el + 3 then why := 'too fast';
    elsif s.game = 'neon' and p_score > 40 * el + 5 then why := 'too fast';
    elsif s.game = 'traffic' and p_score > 36 * el + 5 then why := 'too fast';
    elsif s.game = 'penalty' and p_score > 1.2 * el + 3 then why := 'too fast';
    elsif s.game = 'derp' and (el < 20 or p_score > 800 * el + 5000) then why := 'too fast';
    elsif s.game = 'fight' and (el < 8 or p_score > 60 * el + 400) then why := 'too fast';
    elsif s.game = 'clash' and (el < 12 or p_score > 1000) then why := 'too fast';
    elsif p_score > 0 then
      d := case s.game when 'hop' then least(2 * p_score, 40) + (case when p_score >= 10 then 10 else 0 end)
                       when 'runner' then least(p_score / 15, 40) + (case when p_score >= 500 then 10 else 0 end)
                       when 'neon' then least(p_score / 25, 40) + (case when p_score >= 1000 then 10 else 0 end)
                       when 'traffic' then least(p_score / 20, 40) + (case when p_score >= 2000 then 10 else 0 end)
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
